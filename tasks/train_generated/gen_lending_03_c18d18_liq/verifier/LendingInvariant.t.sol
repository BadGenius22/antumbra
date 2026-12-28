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

contract LendingInvariantHandler {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 internal constant C_UNIT = 1000000000000000000;
    uint256 internal constant D_UNIT = 1000000000000000000;

    MockERC20 public coll;
    MockERC20 public debt;
    MockOracle public primaryOracle;
    MockOracle public backupOracle;
    IsolatedLendingMarket public market;
    address[] public actors;

    constructor(
        MockERC20 coll_,
        MockERC20 debt_,
        MockOracle primary_,
        MockOracle backup_,
        IsolatedLendingMarket market_
    ) {
        coll = coll_;
        debt = debt_;
        primaryOracle = primary_;
        backupOracle = backup_;
        market = market_;
        actors.push(address(0x1111));
        actors.push(address(0x2222));
        actors.push(address(0x3333));
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }

    function actSupplyLiq(uint256 actorSeed, uint256 rawAmt, bool ib) external {
        address user = _actor(actorSeed);
        uint256 amt = (rawAmt % (20_000 * D_UNIT)) + (100 * D_UNIT);
        if (debt.balanceOf(user) < amt) return;
        vm.startPrank(user);
        debt.approve(address(market), amt);
        try market.supplyLiquidity(amt, ib) {} catch {}
        vm.stopPrank();
    }

    function actSupplyColl(uint256 actorSeed, uint256 rawAmt) external {
        address user = _actor(actorSeed);
        uint256 amt = (rawAmt % (15 * C_UNIT)) + C_UNIT;
        if (coll.balanceOf(user) < amt) return;
        vm.startPrank(user);
        coll.approve(address(market), amt);
        try market.supplyCollateral(user, amt) {} catch {}
        vm.stopPrank();
    }

    function actBorrow(uint256 actorSeed, uint256 rawAmt) external {
        address user = _actor(actorSeed);
        uint256 amt = (rawAmt % (5_000 * D_UNIT)) + (10 * D_UNIT);
        vm.prank(user);
        try market.borrow(amt, user) {} catch {}
    }

    function actRepay(uint256 actorSeed, uint256 pct) external {
        address user = _actor(actorSeed);
        uint256 owed = market.debtOf(user);
        if (owed == 0) return;
        uint256 amt = (owed * ((pct % 100) + 1)) / 100;
        if (amt == 0 || debt.balanceOf(user) < amt) return;
        vm.startPrank(user);
        debt.approve(address(market), amt);
        try market.repay(user, amt) {} catch {}
        vm.stopPrank();
    }

    function actWarpAndRefresh(uint256 rawDays) external {
        uint256 dt = ((rawDays % 30) + 1) * 1 days;
        vm.warp(block.timestamp + dt);
        primaryOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        backupOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        try market.accrueInterest() {} catch {}
    }

    function actWithdrawLiq(uint256 actorSeed, uint256 pct, bool ib) external {
        address user = _actor(actorSeed);
        uint256 avail = ib ? market.ibAssetsOf(user) : market.interestFreeSupply(user);
        if (avail == 0) return;
        uint256 amt = (avail * ((pct % 60) + 10)) / 100;
        if (amt == 0) return;
        vm.prank(user);
        try market.withdrawLiquidity(amt, user, ib) {} catch {}
    }
}

contract LendingInvariantTest is TestBase {
    uint256 internal constant C_UNIT = 1000000000000000000;
    uint256 internal constant D_UNIT = 1000000000000000000;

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
    LendingInvariantHandler internal handler;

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
        rateEngine.setMarket(address(market));
        adapter.setFixedAssetPrice(address(debt), 1e18);
        primaryOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        backupOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        adapter.setAdapterHeartbeat(address(coll), 3600);

        handler = new LendingInvariantHandler(coll, debt, primaryOracle, backupOracle, market);

        address[3] memory actors = [address(0x1111), address(0x2222), address(0x3333)];
        for (uint256 i = 0; i < 3; i++) {
            coll.mint(actors[i], 200 * C_UNIT);
            debt.mint(actors[i], 300_000 * D_UNIT);
        }
        targetContract(address(handler));
    }

    function invariant_lendingAccountingAndSolvency() public view {
        uint256 sumColl = market.collateralBalance(address(0x1111))
            + market.collateralBalance(address(0x2222))
            + market.collateralBalance(address(0x3333));
        assertEq(sumColl, market.totalCollateral(), "collateral conservation");
        assertGe(coll.balanceOf(address(market)), market.totalCollateral(), "collateral custody");
        assertGe(debt.balanceOf(address(market)), market.idleDebtLiquidity(), "cash custody");
        uint256 totalBacking = market.idleDebtLiquidity() + market.totalBorrows() + market.totalBadDebtWrittenOff();
        assertLe(market.totalSupplierLiabilities(), totalBacking + 10, "supplier liabilities backed");
    }
}
