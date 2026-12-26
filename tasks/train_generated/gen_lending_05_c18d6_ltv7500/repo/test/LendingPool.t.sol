// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {MockOracle} from "../src/MockOracle.sol";
import {MarketAccessControl} from "../src/MarketAccessControl.sol";
import {CollateralVault} from "../src/CollateralVault.sol";
import {LendingMarket} from "../src/LendingMarket.sol";
import {MarketRouter} from "../src/MarketRouter.sol";

contract LendingPoolTest is TestBase {
    MockERC20 internal col;
    MockERC20 internal debt;
    MockOracle internal oracle;
    MarketAccessControl internal access;
    CollateralVault internal colVault;
    LendingMarket internal market;
    MarketRouter internal router;

    address internal lender = address(0x1001);
    address internal borrower = address(0x1002);
    address internal liquidator = address(0x1003);

    uint256 internal constant COL_UNIT = 10 ** 18;
    uint256 internal constant DEBT_UNIT = 10 ** 6;
    uint256 internal constant COL_PRICE = 1500e18;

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
            600,
            1100,
            1200
        );
        colVault.setMarket(address(market));
        router = new MarketRouter(address(market));

        debt.mint(lender, 500_000 * DEBT_UNIT);
        col.mint(borrower, 50 * COL_UNIT);
        debt.mint(borrower, 100_000 * DEBT_UNIT);
        debt.mint(liquidator, 100_000 * DEBT_UNIT);

        vm.prank(lender);
        debt.approve(address(market), type(uint256).max);
        vm.prank(lender);
        market.supplyLiquidity(200_000 * DEBT_UNIT);

        vm.startPrank(borrower);
        col.approve(address(colVault), type(uint256).max);
        col.approve(address(router), type(uint256).max);
        debt.approve(address(market), type(uint256).max);
        debt.approve(address(router), type(uint256).max);
        vm.stopPrank();

        vm.prank(liquidator);
        debt.approve(address(market), type(uint256).max);
    }

    function test_supplyBorrowRepayAndWithdraw() public {
        vm.startPrank(borrower);
        market.depositCollateral(10 * COL_UNIT);
        market.borrow(1_000 * DEBT_UNIT);
        assertEq(market.debtBalanceOf(borrower), 1_000 * DEBT_UNIT, "debt mismatch");
        market.repay(borrower, 1_000 * DEBT_UNIT);
        assertEq(market.debtBalanceOf(borrower), 0, "debt not cleared");
        market.withdrawCollateral(10 * COL_UNIT);
        assertEq(colVault.collateralOf(borrower), 0, "collateral not withdrawn");
        vm.stopPrank();
    }

    function test_routerDepositAndRepayFlow() public {
        vm.startPrank(borrower);
        router.depositCollateralViaRouter(10 * COL_UNIT);
        market.borrow(500 * DEBT_UNIT);
        uint256 repaid = router.repayViaRouter(borrower, 1_000 * DEBT_UNIT);
        assertEq(repaid, 500 * DEBT_UNIT, "router over-repaid");
        assertEq(market.debtBalanceOf(borrower), 0, "debt should be zero");
        vm.stopPrank();
    }

    function test_healthyPositionCannotBeLiquidated() public {
        vm.startPrank(borrower);
        market.depositCollateral(10 * COL_UNIT);
        market.borrow(500 * DEBT_UNIT);
        vm.stopPrank();

        vm.prank(liquidator);
        vm.expectRevert();
        market.liquidate(borrower, 100 * DEBT_UNIT);
    }
}
