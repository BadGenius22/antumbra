// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {MockOracle} from "../src/MockOracle.sol";
import {MarketAccessControl} from "../src/MarketAccessControl.sol";
import {CollateralVault} from "../src/CollateralVault.sol";
import {LendingMarket} from "../src/LendingMarket.sol";

contract LendingPoolSecurityTest is TestBase {
    MockERC20 internal col;
    MockERC20 internal debt;
    MockOracle internal oracle;
    MarketAccessControl internal access;
    CollateralVault internal colVault;
    LendingMarket internal market;

    address internal lender = address(0x2001);
    address internal borrower = address(0x2002);
    address internal attacker = address(0x2003);
    address internal liquidator = address(0x2004);
    address internal treasury = address(0x2005);

    uint256 internal constant COL_UNIT = 10 ** 18;
    uint256 internal constant DEBT_UNIT = 10 ** 6;
    uint256 internal constant COL_PRICE = 2000e18;

    function setUp() public {
        vm.warp(100 days);
        col = new MockERC20("Collateral", "COL", 18);
        debt = new MockERC20("Debt USD", "DUSD", 6);
        oracle = new MockOracle();
        oracle.setPrice(address(col), COL_PRICE, block.timestamp);
        oracle.setPrice(address(debt), 1e18, block.timestamp);

        access = new MarketAccessControl();
        colVault = new CollateralVault(address(col));
        market = new LendingMarket(
            address(col),
            address(debt),
            address(oracle),
            address(colVault),
            address(access),
            7500,
            500,
            1000,
            1000
        );
        colVault.setMarket(address(market));

        debt.mint(lender, 1_000_000 * DEBT_UNIT);
        col.mint(borrower, 100 * COL_UNIT);
        col.mint(attacker, 100 * COL_UNIT);
        debt.mint(borrower, 500_000 * DEBT_UNIT);
        debt.mint(liquidator, 500_000 * DEBT_UNIT);

        vm.prank(lender);
        debt.approve(address(market), type(uint256).max);
        vm.prank(lender);
        market.supplyLiquidity(500_000 * DEBT_UNIT);

        address[3] memory actors = [borrower, attacker, liquidator];
        for (uint256 i = 0; i < actors.length; i++) {
            vm.startPrank(actors[i]);
            col.approve(address(colVault), type(uint256).max);
            debt.approve(address(market), type(uint256).max);
            vm.stopPrank();
        }
    }

    function test_accrueInterestEnforcedBeforeWithdrawAndLiquidate() public {
        vm.startPrank(borrower);
        market.depositCollateral(10 * COL_UNIT);
        market.borrow(14600 * DEBT_UNIT);
        vm.stopPrank();

        // Advance 365 days so accrued interest pushes borrower past LTV.
        vm.warp(block.timestamp + 365 days);

        // Borrower must NOT be able to withdraw collateral before interest is accrued.
        vm.prank(borrower);
        vm.expectRevert();
        market.withdrawCollateral(COL_UNIT / 10);

        // Liquidator must be able to liquidate immediately without a separate accrueInterest() call.
        vm.prank(liquidator);
        (uint256 repaid, uint256 seized) = market.liquidate(borrower, 1_000 * DEBT_UNIT);
        assertTrue(repaid > 0 && seized > 0, "accrued underwater position must be liquidatable");
    }

    function test_decimalNormalizationPreventsUncollateralizedBorrow() public {
        // Attacker deposits 1 unit of collateral and tries to borrow 2x its real USD value.
        vm.startPrank(attacker);
        market.depositCollateral(1 * COL_UNIT);
        vm.expectRevert();
        market.borrow(4000 * DEBT_UNIT);
        vm.stopPrank();
    }

    function test_underwaterPositionLiquidatesAndRecordsBadDebt() public {
        vm.startPrank(borrower);
        market.depositCollateral(10 * COL_UNIT);
        market.borrow(14600 * DEBT_UNIT);
        vm.stopPrank();

        // Crash collateral price by 75% so borrower is deeply insolvent.
        oracle.setPrice(address(col), COL_PRICE / 4, block.timestamp);

        uint256 debtBefore = market.debtBalanceOf(borrower);
        uint256 liqColBefore = col.balanceOf(liquidator);
        vm.prank(liquidator);
        (uint256 repaid, uint256 seized) = market.liquidate(borrower, debtBefore);

        assertEq(seized, 10 * COL_UNIT, "must seize all remaining borrower collateral");
        assertEq(col.balanceOf(liquidator) - liqColBefore, 10 * COL_UNIT, "liquidator collateral mismatch");
        assertEq(colVault.collateralOf(borrower), 0, "borrower collateral not cleared");
        assertEq(market.debtBalanceOf(borrower), 0, "underwater zombie debt not cleared");
        assertTrue(repaid < debtBefore, "liquidator should not overpay for insolvent collateral");
        assertTrue(market.totalBadDebt() > 0, "bad debt must be accounted");
    }

    function test_withdrawReservesCannotDrainSupplierLiquidity() public {
        vm.startPrank(borrower);
        market.depositCollateral(10 * COL_UNIT);
        market.borrow(14600 * DEBT_UNIT);
        vm.stopPrank();

        vm.warp(block.timestamp + 365 days);
        vm.prank(borrower);
        market.repay(borrower, type(uint256).max);

        uint256 expectedReserves = market.protocolReserves();
        assertTrue(expectedReserves > 0, "expected positive protocol reserves");

        uint256 swept = market.withdrawReserves(treasury);
        assertEq(swept, expectedReserves, "reserve withdrawal must transfer only protocolReserves");
        assertEq(debt.balanceOf(treasury), expectedReserves, "treasury received wrong amount");

        // Lender must still be able to withdraw full principal.
        uint256 lenderBefore = debt.balanceOf(lender);
        vm.prank(lender);
        market.withdrawLiquidity(500_000 * DEBT_UNIT);
        assertEq(debt.balanceOf(lender) - lenderBefore, 500_000 * DEBT_UNIT, "lender principal drained");
    }
}
