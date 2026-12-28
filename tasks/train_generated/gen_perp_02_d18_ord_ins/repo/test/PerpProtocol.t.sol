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
import "../src/PerpTelemetryLens.sol";

contract PerpProtocolTest is TestBase {
    uint256 internal constant C_UNIT = 1000000000000000000;
    address internal constant INDEX_ASSET = address(0xE740);
    address internal constant TRADER = address(0xA11CE);
    address internal constant LP = address(0xB0B);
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
    PerpTelemetryLens internal lens;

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
        lens = new PerpTelemetryLens(address(ch), address(funding), address(insurance), address(lpVault));

        funding.setClearingHouse(address(ch));
        insurance.setClearingHouse(address(ch));
        lpVault.setClearingHouse(address(ch));

        oracle.setPrice(INDEX_ASSET, 2_000e18, block.timestamp);
        usdc.mint(TRADER, 100_000 * C_UNIT);
        usdc.mint(LP, 100_000 * C_UNIT);
        usdc.mint(address(this), 100_000 * C_UNIT);
        usdc.approve(address(insurance), 50_000 * C_UNIT);
        insurance.fundInsurance(50_000 * C_UNIT);
    }

    function test_smokeOpenCloseAndWithdraw() public {
        vm.startPrank(TRADER);
        usdc.approve(address(ch), 10_000 * C_UNIT);
        ch.depositMargin(10_000 * C_UNIT);
        // Open 2 ETH long ($4,000 notional on $10,000 margin).
        ch.openOrIncreasePosition(2e18);
        ch.reduceOrClosePosition(2e18);
        (int256 sz, , uint256 mrg, ) = ch.positions(TRADER);
        assertEq(sz, int256(0), "closed");
        ch.withdrawMargin(mrg, TRADER);
        vm.stopPrank();
        assertGt(usdc.balanceOf(TRADER), 99_000 * C_UNIT, "margin returned");
    }

    function test_smokeLpVaultAndLens() public {
        vm.startPrank(LP);
        usdc.approve(address(lpVault), 20_000 * C_UNIT);
        uint256 sh = lpVault.depositLp(20_000 * C_UNIT);
        vm.stopPrank();
        assertGt(sh, 0, "lp shares");
        assertEq(lens.getMarketSnapshot().lpNetAssets, 20_000 * C_UNIT, "lens lp nav");
    }
}
