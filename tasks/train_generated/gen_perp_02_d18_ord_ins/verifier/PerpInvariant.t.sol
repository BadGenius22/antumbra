// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./TestBase.sol";
import "../src/MockERC20.sol";
import "../src/MockOracle.sol";
import "../src/PerpAccessControl.sol";
import "../src/PerpComplianceRegistry.sol";
import "../src/MarkPriceOracleGuard.sol";
import "../src/FundingRateTracker.sol";
import "../src/InsuranceFundBackstop.sol";
import "../src/BackstopLiquidityVault.sol";
import "../src/MarginRiskValidator.sol";
import "../src/PerpClearingHouse.sol";

contract PerpInvariantHandler {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 internal constant C_UNIT = 1000000000000000000;
    address internal constant INDEX_ASSET = address(0xE740);

    MockERC20 public usdc;
    MockOracle public oracle;
    PerpClearingHouse public ch;
    BackstopLiquidityVault public lpVault;
    address[] public actors;

    constructor(MockERC20 usdc_, MockOracle oracle_, PerpClearingHouse ch_, BackstopLiquidityVault lpVault_) {
        usdc = usdc_;
        oracle = oracle_;
        ch = ch_;
        lpVault = lpVault_;
        actors.push(address(0xA11CE));
        actors.push(address(0xB0B));
        actors.push(address(0xCA11));
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }

    function actDepositMargin(uint256 actorSeed, uint256 rawAmt) external {
        address user = _actor(actorSeed);
        uint256 amt = (rawAmt % (5_000 * C_UNIT)) + (100 * C_UNIT);
        if (usdc.balanceOf(user) < amt) return;
        vm.startPrank(user);
        usdc.approve(address(ch), amt);
        try ch.depositMargin(amt) {} catch {}
        vm.stopPrank();
    }

    function actOpenPosition(uint256 actorSeed, uint256 rawSize, bool isLong) external {
        address user = _actor(actorSeed);
        uint256 absSz = ((rawSize % 5) + 1) * 1e18;
        int256 delta = isLong ? int256(absSz) : -int256(absSz);
        vm.prank(user);
        try ch.openOrIncreasePosition(delta) {} catch {}
    }

    function actReducePosition(uint256 actorSeed, uint256 rawSize) external {
        address user = _actor(actorSeed);
        uint256 absSz = ((rawSize % 5) + 1) * 1e18;
        vm.prank(user);
        try ch.reduceOrClosePosition(absSz) {} catch {}
    }

    function actMovePriceAndLiquidate(uint256 actorSeed, uint256 priceSeed) external {
        uint256 newPrice = (1_400 + (priceSeed % 1_200)) * 1e18;
        vm.warp(block.timestamp + 15 minutes);
        oracle.setPrice(INDEX_ASSET, newPrice, block.timestamp);
        address target = _actor(actorSeed);
        try ch.liquidatePosition(target) {} catch {}
    }

    function actLpDeposit(uint256 actorSeed, uint256 rawAmt) external {
        address user = _actor(actorSeed);
        uint256 amt = (rawAmt % (2_000 * C_UNIT)) + (100 * C_UNIT);
        if (usdc.balanceOf(user) < amt) return;
        vm.startPrank(user);
        usdc.approve(address(lpVault), amt);
        try lpVault.depositLp(amt) {} catch {}
        vm.stopPrank();
    }
}

contract PerpInvariantTest is TestBase {
    uint256 internal constant C_UNIT = 1000000000000000000;
    address internal constant INDEX_ASSET = address(0xE740);
    address internal constant FEE_RECIP = address(0xFEE1);

    MockERC20 internal usdc;
    MockOracle internal oracle;
    PerpAccessControl internal ac;
    PerpComplianceRegistry internal compliance;
    MarkPriceOracleGuard internal oracleGuard;
    FundingRateTracker internal funding;
    InsuranceFundBackstop internal insurance;
    BackstopLiquidityVault internal lpVault;
    MarginRiskValidator internal validator;
    PerpClearingHouse internal ch;
    PerpInvariantHandler internal handler;

    function setUp() public {
        vm.warp(1_700_000_000);
        usdc = new MockERC20("Margin USD", "mUSD", 18);
        oracle = new MockOracle();
        ac = new PerpAccessControl(address(this));
        compliance = new PerpComplianceRegistry(address(ac));
        oracleGuard = new MarkPriceOracleGuard(address(ac), address(oracle), INDEX_ASSET);
        funding = new FundingRateTracker(address(ac));
        insurance = new InsuranceFundBackstop(address(usdc), address(ac));
        lpVault = new BackstopLiquidityVault(address(usdc), address(ac), FEE_RECIP);
        validator = new MarginRiskValidator();
        ch = new PerpClearingHouse(
            address(usdc),
            address(ac),
            address(compliance),
            address(oracleGuard),
            address(funding),
            address(insurance),
            address(lpVault),
            address(validator)
        );
        funding.setClearingHouse(address(ch));
        insurance.setClearingHouse(address(ch));
        lpVault.setClearingHouse(address(ch));

        oracle.setPrice(INDEX_ASSET, 2_000e18, block.timestamp);
        usdc.mint(address(this), 200_000 * C_UNIT);
        usdc.approve(address(insurance), 100_000 * C_UNIT);
        insurance.fundInsurance(100_000 * C_UNIT);

        address[3] memory actors = [address(0xA11CE), address(0xB0B), address(0xCA11)];
        for (uint256 i = 0; i < 3; i++) {
            usdc.mint(actors[i], 100_000 * C_UNIT);
        }

        handler = new PerpInvariantHandler(usdc, oracle, ch, lpVault);
        targetContract(address(handler));
    }

    function invariant_perpMarginAndBackstopSolvency() public view {
        (, , uint256 m1, ) = ch.positions(address(0xA11CE));
        (, , uint256 m2, ) = ch.positions(address(0xB0B));
        (, , uint256 m3, ) = ch.positions(address(0xCA11));
        assertEq(m1 + m2 + m3, ch.totalTraderMargin(), "margin sum conservation");
        assertGe(usdc.balanceOf(address(ch)), ch.totalTraderMargin(), "clearinghouse margin backed");
        assertGe(usdc.balanceOf(address(insurance)), insurance.insuranceReserve(), "insurance custody backed");
        assertGe(usdc.balanceOf(address(lpVault)), lpVault.reservedTraderPnl(), "lp reserved pnl backed");
    }
}
