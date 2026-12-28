// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./TestBase.sol";
import "../src/MockERC20.sol";
import "../src/MockOracle.sol";
import "../src/LendingAccessControl.sol";
import "../src/LendingComplianceRegistry.sol";
import "../src/MarketConfigRegistry.sol";
import "../src/OracleHeartbeatAdapter.sol";
import "../src/InterestRateEngine.sol";
import "../src/LiquidationEngine.sol";
import "../src/IsolatedLendingMarket.sol";
import "../src/LendingPositionRouter.sol";
import "../src/LendingRiskLens.sol";

contract LendingProtocolTest is TestBase {
    uint256 internal constant C_UNIT = 1000000000000000000;
    uint256 internal constant D_UNIT = 1000000000000000000;
    address internal constant LENDER = address(0x1111);
    address internal constant BORROWER = address(0x2222);

    MockERC20 internal coll;
    MockERC20 internal debt;
    MockOracle internal primaryOracle;
    MockOracle internal backupOracle;
    LendingAccessControl internal ac;
    LendingComplianceRegistry internal compliance;
    MarketConfigRegistry internal configReg;
    OracleHeartbeatAdapter internal adapter;
    InterestRateEngine internal rateEngine;
    LiquidationEngine internal liqEngine;
    IsolatedLendingMarket internal market;
    LendingPositionRouter internal router;
    LendingRiskLens internal lens;

    function setUp() public {
        vm.warp(1_700_000_000);
        coll = new MockERC20("Collateral", "COL", 18);
        debt = new MockERC20("Debt USD", "DUSD", 18);
        primaryOracle = new MockOracle();
        backupOracle = new MockOracle();
        ac = new LendingAccessControl(address(this));
        compliance = new LendingComplianceRegistry(address(ac));
        configReg = new MarketConfigRegistry(address(ac));
        adapter = new OracleHeartbeatAdapter(address(ac), address(primaryOracle), address(backupOracle));
        rateEngine = new InterestRateEngine(address(ac));
        liqEngine = new LiquidationEngine();
        market = new IsolatedLendingMarket(
            address(coll),
            address(debt),
            address(ac),
            address(compliance),
            address(configReg),
            address(adapter),
            address(rateEngine),
            address(liqEngine)
        );
        router = new LendingPositionRouter(address(coll), address(debt), address(market));
        lens = new LendingRiskLens(address(market), address(configReg), address(adapter), address(rateEngine));

        rateEngine.setMarket(address(market));
        adapter.setFixedAssetPrice(address(debt), 1e18);
        primaryOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        backupOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        adapter.setAdapterHeartbeat(address(coll), 3600);

        debt.mint(LENDER, 500_000 * D_UNIT);
        coll.mint(BORROWER, 100 * C_UNIT);
        debt.mint(BORROWER, 50_000 * D_UNIT);
    }

    function test_smokeSupplyBorrowAndRepay() public {
        vm.startPrank(LENDER);
        debt.approve(address(market), 100_000 * D_UNIT);
        market.supplyLiquidity(100_000 * D_UNIT, true);
        vm.stopPrank();

        vm.startPrank(BORROWER);
        coll.approve(address(router), 10 * C_UNIT);
        router.supplyCollateralFor(BORROWER, 10 * C_UNIT);
        market.borrow(10_000 * D_UNIT, BORROWER);
        vm.warp(block.timestamp + 15 days);
        primaryOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        backupOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        uint256 owed = market.debtOf(BORROWER);
        debt.approve(address(market), owed + 100 * D_UNIT);
        market.repay(BORROWER, owed + 100 * D_UNIT);
        market.withdrawCollateral(10 * C_UNIT, BORROWER);
        vm.stopPrank();

        assertEq(market.debtOf(BORROWER), 0, "debt cleared");
        assertEq(market.collateralBalance(BORROWER), 0, "coll withdrawn");
    }

    function test_smokeTelemetryAndDualSupply() public {
        vm.startPrank(LENDER);
        debt.approve(address(market), 50_000 * D_UNIT);
        market.supplyLiquidity(30_000 * D_UNIT, true);
        market.supplyLiquidity(20_000 * D_UNIT, false);
        vm.stopPrank();

        LendingRiskLens.MarketTelemetry memory t = lens.getTelemetry();
        assertEq(t.idleDebtLiquidity, 50_000 * D_UNIT, "idle cash");
    }
}
