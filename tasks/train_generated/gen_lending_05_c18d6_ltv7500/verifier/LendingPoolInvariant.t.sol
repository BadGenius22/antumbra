// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {MockOracle} from "../src/MockOracle.sol";
import {MarketAccessControl} from "../src/MarketAccessControl.sol";
import {CollateralVault} from "../src/CollateralVault.sol";
import {LendingMarket} from "../src/LendingMarket.sol";

interface VmLikeLend {
    function prank(address) external;
    function warp(uint256) external;
}

contract LendingPoolHandler {
    MockERC20 public immutable col;
    MockERC20 public immutable debt;
    MockOracle public immutable oracle;
    CollateralVault public immutable colVault;
    LendingMarket public immutable market;
    address public immutable admin;
    address public immutable treasury;
    address[3] public actors;

    uint256 public immutable colUnit;
    uint256 public immutable debtUnit;
    uint256 public immutable baseColPrice;

    bool public reserveSweepOverdrew;
    bool public undercollateralizedBorrowAllowed;

    constructor(
        MockERC20 _col,
        MockERC20 _debt,
        MockOracle _oracle,
        CollateralVault _colVault,
        LendingMarket _market,
        address _treasury,
        address[3] memory _actors,
        uint256 _colUnit,
        uint256 _debtUnit,
        uint256 _baseColPrice
    ) {
        col = _col;
        debt = _debt;
        oracle = _oracle;
        colVault = _colVault;
        market = _market;
        admin = msg.sender;
        treasury = _treasury;
        actors = _actors;
        colUnit = _colUnit;
        debtUnit = _debtUnit;
        baseColPrice = _baseColPrice;
    }

    function _vm() internal pure returns (VmLikeLend) {
        return VmLikeLend(address(uint160(uint256(keccak256("hevm cheat code")))));
    }

    function actDepositCollateral(uint8 idxRaw, uint8 unitsRaw) external {
        address u = actors[idxRaw % 3];
        uint256 amt = (uint256(unitsRaw % 10) + 1) * colUnit;
        if (col.balanceOf(u) < amt) return;
        _vm().prank(u);
        try market.depositCollateral(amt) {} catch {}
    }

    function actBorrow(uint8 idxRaw, uint96 amtRaw) external {
        address u = actors[idxRaw % 3];
        uint256 amt = (uint256(amtRaw) % (20_000 * debtUnit)) + debtUnit;
        _vm().prank(u);
        try market.borrow(amt) {
            uint256 colUsd = (colVault.collateralOf(u) * oracle.price18(address(col))) / colUnit;
            uint256 debtUsd = (market.debtBalanceOf(u) * oracle.price18(address(debt))) / debtUnit;
            uint256 maxUsd = (colUsd * market.ltvBps()) / 10_000;
            if (debtUsd > maxUsd + 1e12) {
                undercollateralizedBorrowAllowed = true;
            }
        } catch {}
    }

    function actRepay(uint8 idxRaw, uint96 amtRaw) external {
        address u = actors[idxRaw % 3];
        uint256 d = market.debtBalanceOf(u);
        if (d == 0) return;
        uint256 amt = (uint256(amtRaw) % d) + 1;
        if (debt.balanceOf(u) < amt) return;
        _vm().prank(u);
        try market.repay(u, amt) {} catch {}
    }

    function actWarpAndMovePrice(uint32 dtRaw, uint8 pctRaw) external {
        uint256 dt = (uint256(dtRaw) % 60 days) + 1 days;
        _vm().warp(block.timestamp + dt);
        uint256 pct = 30 + (uint256(pctRaw) % 90);
        oracle.setPrice(address(col), (baseColPrice * pct) / 100, block.timestamp);
    }

    function actLiquidate(uint8 liqRaw, uint8 borRaw) external {
        address liq = actors[liqRaw % 3];
        address bor = actors[borRaw % 3];
        uint256 d = market.debtBalanceOf(bor);
        if (d == 0) return;
        _vm().prank(liq);
        try market.liquidate(bor, d) {} catch {}
    }

    function actWithdrawReserves() external {
        market.accrueInterest();
        uint256 beforeRes = market.protocolReserves();
        if (beforeRes == 0) return;
        _vm().prank(admin);
        try market.withdrawReserves(treasury) returns (uint256 swept) {
            if (swept > beforeRes) {
                reserveSweepOverdrew = true;
            }
        } catch {}
    }
}

contract LendingPoolInvariantTest is TestBase {
    MockERC20 internal col;
    MockERC20 internal debt;
    MockOracle internal oracle;
    MarketAccessControl internal access;
    CollateralVault internal colVault;
    LendingMarket internal market;
    LendingPoolHandler internal handler;

    address[3] internal actors;
    address internal lender = address(0x3090);
    address internal treasury = address(0x3099);

    uint256 internal constant COL_UNIT = 10 ** 18;
    uint256 internal constant DEBT_UNIT = 10 ** 6;
    uint256 internal constant COL_PRICE = 1500e18;

    function setUp() public {
        vm.warp(100 days);
        actors[0] = address(0x3001);
        actors[1] = address(0x3002);
        actors[2] = address(0x3003);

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

        debt.mint(lender, 500_000 * DEBT_UNIT);
        vm.prank(lender);
        debt.approve(address(market), type(uint256).max);
        vm.prank(lender);
        market.supplyLiquidity(500_000 * DEBT_UNIT);

        for (uint256 i = 0; i < 3; i++) {
            col.mint(actors[i], 50 * COL_UNIT);
            debt.mint(actors[i], 200_000 * DEBT_UNIT);
            vm.startPrank(actors[i]);
            col.approve(address(colVault), type(uint256).max);
            debt.approve(address(market), type(uint256).max);
            vm.stopPrank();
        }

        handler = new LendingPoolHandler(
            col, debt, oracle, colVault, market, treasury, actors, COL_UNIT, DEBT_UNIT, COL_PRICE
        );
        targetContract(address(handler));
    }

    function invariant_marketSolvencyAndReserveIsolation() public view {
        assertGe(
            col.balanceOf(address(colVault)),
            colVault.totalCollateral(),
            "collateral vault balance below accounted totalCollateral"
        );
        assertGe(
            debt.balanceOf(address(market)),
            market.protocolReserves(),
            "market cash below protocolReserves"
        );
        assertFalse(handler.reserveSweepOverdrew(), "reserve sweep drained supplier liquidity");
        assertFalse(handler.undercollateralizedBorrowAllowed(), "undercollateralized borrow succeeded");
    }
}
