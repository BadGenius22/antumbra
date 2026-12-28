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

contract LendingSecurityTest is TestBase {
    uint256 internal constant C_UNIT = 1000000000000000000;
    uint256 internal constant D_UNIT = 1000000;
    address internal constant LENDER = address(0x1111);
    address internal constant BORROWER = address(0x2222);
    address internal constant LIQUIDATOR = address(0x3333);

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

    function setUp() public {
        vm.warp(1_700_000_000);
        coll = new MockERC20("Collateral", "COL", 18);
        debt = new MockERC20("Debt USD", "DUSD", 6);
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
        rateEngine.setMarket(address(market));
        adapter.setFixedAssetPrice(address(debt), 1e18);
        primaryOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        backupOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        adapter.setAdapterHeartbeat(address(coll), 3600);

        debt.mint(LENDER, 500_000 * D_UNIT);
        coll.mint(BORROWER, 200 * C_UNIT);
        debt.mint(BORROWER, 50_000 * D_UNIT);
        debt.mint(LIQUIDATOR, 200_000 * D_UNIT);
    }

    function test_adapterMustNotMaskStaleOracleTimestamp() public {
        // Configure adapter with 24h window while market enforces 1h maxOracleAge.
        adapter.setAdapterHeartbeat(address(coll), 86_400);
        uint256 oldTs = block.timestamp;
        primaryOracle.setPrice(address(coll), 2_000e18, oldTs);
        backupOracle.setPrice(address(coll), 2_000e18, oldTs);

        vm.startPrank(LENDER);
        debt.approve(address(market), 50_000 * D_UNIT);
        market.supplyLiquidity(50_000 * D_UNIT, true);
        vm.stopPrank();

        vm.startPrank(BORROWER);
        coll.approve(address(market), 10 * C_UNIT);
        market.supplyCollateral(BORROWER, 10 * C_UNIT);
        vm.stopPrank();

        // Advance 4 hours (> 1h market limit, < 24h adapter window): market must reject stale quote.
        vm.warp(oldTs + 4 hours);
        (, uint256 reportedTs) = adapter.getPriceWithTimestamp(address(coll));
        assertEq(reportedTs, oldTs, "adapter must expose true feed timestamp");

        vm.prank(BORROWER);
        vm.expectRevert();
        market.borrow(5_000 * D_UNIT, BORROWER);
    }

    function test_existingBorrowerCanTopUpCollateralWhilePausedOrAtCap() public {
        vm.startPrank(LENDER);
        debt.approve(address(market), 100_000 * D_UNIT);
        market.supplyLiquidity(100_000 * D_UNIT, true);
        vm.stopPrank();

        vm.startPrank(BORROWER);
        coll.approve(address(market), 10 * C_UNIT);
        market.supplyCollateral(BORROWER, 10 * C_UNIT);
        market.borrow(12_000 * D_UNIT, BORROWER);
        vm.stopPrank();

        // Collateral drops so borrower is above maxLtv; guardian pauses market and caps collateral.
        primaryOracle.setPrice(address(coll), 1_100e18, block.timestamp);
        backupOracle.setPrice(address(coll), 1_100e18, block.timestamp);
        configReg.pauseReserve(1);
        configReg.setCollateralCap(1, 10 * C_UNIT);

        // Existing borrower with debt must be able to add rescue collateral to restore maxLtv.
        vm.startPrank(BORROWER);
        coll.approve(address(market), 2 * C_UNIT);
        market.supplyCollateral(BORROWER, 2 * C_UNIT);
        vm.stopPrank();
        assertEq(market.collateralBalance(BORROWER), 12 * C_UNIT, "rescue collateral credited");

        // Fresh user with zero debt remains blocked while paused.
        coll.mint(LIQUIDATOR, 5 * C_UNIT);
        vm.startPrank(LIQUIDATOR);
        coll.approve(address(market), 1 * C_UNIT);
        vm.expectRevert();
        market.supplyCollateral(LIQUIDATOR, 1 * C_UNIT);
        vm.stopPrank();
    }

    function test_deepMarketCrashPositionRemainsLiquidatable() public {
        vm.startPrank(LENDER);
        debt.approve(address(market), 100_000 * D_UNIT);
        market.supplyLiquidity(100_000 * D_UNIT, true);
        vm.stopPrank();

        vm.startPrank(BORROWER);
        coll.approve(address(market), 10 * C_UNIT);
        market.supplyCollateral(BORROWER, 10 * C_UNIT);
        market.borrow(12_000 * D_UNIT, BORROWER);
        vm.stopPrank();

        // Severe 70% crash: collateral is now worth only $6,000 against $12,000 debt (debt/coll = 2.0 > 1.5).
        primaryOracle.setPrice(address(coll), 600e18, block.timestamp);
        backupOracle.setPrice(address(coll), 600e18, block.timestamp);

        vm.startPrank(LIQUIDATOR);
        debt.approve(address(market), 20_000 * D_UNIT);
        uint256 seized = market.liquidate(BORROWER, 12_000 * D_UNIT, LIQUIDATOR);
        vm.stopPrank();

        assertEq(seized, 10 * C_UNIT, "all collateral seized");
        assertEq(market.debtOf(BORROWER), 0, "underwater position cleared");
        assertGt(market.totalBadDebtWrittenOff(), 0, "bad debt recorded");
    }

    function test_coexistingSupplyTranchesMaintainPoolSolvency() public {
        // Equal interest-bearing and interest-free supply coexist.
        vm.startPrank(LENDER);
        debt.approve(address(market), 100_000 * D_UNIT);
        market.supplyLiquidity(50_000 * D_UNIT, true);
        market.supplyLiquidity(50_000 * D_UNIT, false);
        vm.stopPrank();

        vm.startPrank(BORROWER);
        coll.approve(address(market), 100 * C_UNIT);
        market.supplyCollateral(BORROWER, 100 * C_UNIT);
        market.borrow(70_000 * D_UNIT, BORROWER);
        vm.stopPrank();

        // Accrue 180 days of interest, then borrower repays in full.
        vm.warp(block.timestamp + 180 days);
        primaryOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        backupOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        market.accrueInterest();
        uint256 owed = market.debtOf(BORROWER);
        debt.mint(BORROWER, owed);
        vm.startPrank(BORROWER);
        debt.approve(address(market), owed);
        market.repay(BORROWER, owed);
        vm.stopPrank();

        // Pool cash must cover BOTH interest-bearing liabilities and interest-free supply without deficit.
        uint256 totalLiab = market.totalSupplierLiabilities();
        assertLe(totalLiab, market.idleDebtLiquidity(), "supplier liabilities exceed pool cash");

        // Both tranches must be fully withdrawable.
        uint256 ibClaim = market.ibAssetsOf(LENDER);
        vm.startPrank(LENDER);
        market.withdrawLiquidity(ibClaim, LENDER, true);
        market.withdrawLiquidity(50_000 * D_UNIT, LENDER, false);
        vm.stopPrank();
    }

    function test_utilizationCapAndDebtShareRoundingFavorProtocol() public {
        // 1. Utilization cap: exact boundary + 1 wei must revert (cannot bypass via floor division).
        uint256 supplyAmt = 10_001;
        vm.startPrank(LENDER);
        debt.approve(address(market), supplyAmt);
        market.supplyLiquidity(supplyAmt, true);
        vm.stopPrank();

        vm.startPrank(BORROWER);
        coll.approve(address(market), 10 * C_UNIT);
        market.supplyCollateral(BORROWER, 10 * C_UNIT);
        uint256 maxAllowed = (supplyAmt * 9000) / 10_000;
        vm.expectRevert();
        market.borrow(maxAllowed + 1, BORROWER);
        vm.stopPrank();

        // 2. Borrow share rounding: after interest accrues (totalBorrows > totalBorrowShares), a 1-unit borrow must NOT mint 0 shares.
        vm.startPrank(LENDER);
        debt.approve(address(market), 50_000 * D_UNIT);
        market.supplyLiquidity(50_000 * D_UNIT, true);
        vm.stopPrank();

        vm.prank(BORROWER);
        market.borrow(10_000 * D_UNIT, BORROWER);

        vm.warp(block.timestamp + 180 days);
        primaryOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        backupOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        market.accrueInterest();

        coll.mint(LIQUIDATOR, 10 * C_UNIT);
        vm.startPrank(LIQUIDATOR);
        coll.approve(address(market), 10 * C_UNIT);
        market.supplyCollateral(LIQUIDATOR, 10 * C_UNIT);
        market.borrow(1, LIQUIDATOR);
        vm.stopPrank();

        assertGt(market.borrowShares(LIQUIDATOR), 0, "micro borrow must mint non-zero debt shares");
        assertGt(market.debtOf(LIQUIDATOR), 0, "micro borrower must owe non-zero debt");
    }
}
