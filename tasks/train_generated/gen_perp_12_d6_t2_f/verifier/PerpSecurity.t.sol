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

contract PerpSecurityTest is TestBase {
    uint256 internal constant C_UNIT = 1000000;
    address internal constant INDEX_ASSET = address(0xE740);
    address internal constant TRADER = address(0xA11CE);
    address internal constant TRADER2 = address(0xA222);
    address internal constant LP = address(0xB0B);
    address internal constant KEEPER = address(0x3333);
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

    function setUp() public {
        vm.warp(1_700_000_000);
        usdc = new MockERC20("Margin USD", "mUSD", 6);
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
        usdc.mint(TRADER, 100_000 * C_UNIT);
        usdc.mint(LP, 100_000 * C_UNIT);
        usdc.mint(address(this), 200_000 * C_UNIT);
        usdc.approve(address(insurance), 50_000 * C_UNIT);
        insurance.fundInsurance(50_000 * C_UNIT);
    }

    function test_initialMarginCheckMustUsePostTradePositionSize() public {
        // Trader deposits only $500 margin and tries to open 20 ETH ($40,000 notional = 80x leverage >> max IM leverage).
        vm.startPrank(TRADER);
        usdc.approve(address(ch), 500 * C_UNIT);
        ch.depositMargin(500 * C_UNIT);
        vm.expectRevert();
        ch.openOrIncreasePosition(20e18);
        vm.stopPrank();
    }

    function test_resizingPositionCannotEraseAccruedFundingDebt() public {
        // Set positive funding rate of 0.5% per hour (longs pay).
        funding.setFundingRatePerHour(5e15);

        vm.startPrank(TRADER);
        usdc.approve(address(ch), 10_000 * C_UNIT);
        ch.depositMargin(10_000 * C_UNIT);
        ch.openOrIncreasePosition(10e18); // 10 ETH long
        vm.stopPrank();

        // Advance 20 hours: trader owes 10 * 20 * 0.005 = 1.0 ($1 per 1e18 * 10 = $1000? wait: 10e18 * 0.1e18 / 1e18 = 1e18 = $1, let's check magnitude!).
        // Funding per 1e18 base = 5e15/hr * 20hr = 0.1e18 -> for 100e18 size? Wait: 10e18 * 0.1 = 1e18 ($1).
        // Let's warp 200 hours with fresh oracle so accrued funding is 10e18 * 1e18 = $10 (clearly > 0 in 6d/8d/18d).
        vm.warp(block.timestamp + 200 hours);
        oracle.setPrice(INDEX_ASSET, 2_000e18, block.timestamp);

        (, , uint256 marginBefore, ) = ch.positions(TRADER);
        // Attacker adds tiny 1e15 size trying to overwrite entryFundingIndex and erase accrued funding!
        vm.prank(TRADER);
        ch.openOrIncreasePosition(1e15);
        (, , uint256 marginAfter, ) = ch.positions(TRADER);

        // Margin must drop by at least $9 (accrued funding settled) plus tiny trade fee.
        assertLe(marginAfter, marginBefore - (9 * C_UNIT), "accrued funding must be deducted on resize");
    }

    function test_closingFeeUsesClampedPositionSizeNotRawInput() public {
        vm.startPrank(TRADER);
        usdc.approve(address(ch), 10_000 * C_UNIT);
        ch.depositMargin(10_000 * C_UNIT);
        ch.openOrIncreasePosition(1e18); // 1 ETH ($2,000 notional)
        (, , uint256 marginBeforeClose, ) = ch.positions(TRADER);

        // User requests closing with 100e18 (e.g. "close all" sentinel >> 1e18 actual size).
        ch.reduceOrClosePosition(100e18);
        (, , uint256 marginAfterClose, ) = ch.positions(TRADER);
        vm.stopPrank();

        // Fee on 1 ETH ($2,000 notional) at <= 1% is at most $20, NOT fee on 100 ETH ($2,000)!
        assertGe(marginAfterClose, marginBeforeClose - (25 * C_UNIT), "closing fee overcharged on unclamped size");
    }

    function test_bankruptLiquidationPullsDeficitFromInsuranceFund() public {
        // Honest Trader 2 deposits $10,000 margin and stays idle.
        usdc.mint(TRADER2, 10_000 * C_UNIT);
        vm.startPrank(TRADER2);
        usdc.approve(address(ch), 10_000 * C_UNIT);
        ch.depositMargin(10_000 * C_UNIT);
        vm.stopPrank();

        // Trader 1 deposits $3,000 margin and opens 5 ETH long ($10,000 notional).
        vm.startPrank(TRADER);
        usdc.approve(address(ch), 3_000 * C_UNIT);
        ch.depositMargin(3_000 * C_UNIT);
        ch.openOrIncreasePosition(5e18);
        vm.stopPrank();

        // Price crashes 50% from $2,000 to $1,000: Trader 1 loses $5,000 on $3,000 margin -> $2,000 bad debt!
        oracle.setPrice(INDEX_ASSET, 1_000e18, block.timestamp);
        uint256 insBefore = insurance.insuranceReserve();

        vm.prank(KEEPER);
        ch.liquidatePosition(TRADER);

        // Insurance fund must have absorbed the bad debt + keeper bounty, leaving ClearingHouse solvent for TRADER2.
        assertLt(insurance.insuranceReserve(), insBefore, "insurance fund covered deficit");
        assertGe(usdc.balanceOf(address(ch)), ch.totalTraderMargin(), "clearinghouse stays solvent");

        vm.prank(TRADER2);
        ch.withdrawMargin(10_000 * C_UNIT, TRADER2);
        assertEq(usdc.balanceOf(TRADER2), 10_000 * C_UNIT, "honest trader fully withdraws");
    }

    function test_lpVaultProtectsReservedTraderPnlAndBoundsMaintenanceFee() public {
        vm.startPrank(LP);
        usdc.approve(address(lpVault), 10_000 * C_UNIT);
        uint256 sh = lpVault.depositLp(10_000 * C_UNIT);
        vm.stopPrank();

        // 4_000 C_UNIT inside lpVault is reserved for winning traders' unrealized PnL.
        lpVault.setReservedTraderPnl(4_000 * C_UNIT);
        assertEq(lpVault.lpNetAssets(), 6_000 * C_UNIT, "lpNetAssets excludes reserved trader PnL");

        // LP withdrawing all shares must leave reservedTraderPnl untouched inside the vault.
        vm.prank(LP);
        uint256 outAmt = lpVault.withdrawLp(sh, LP);
        assertLe(outAmt, 6_000 * C_UNIT, "LP cannot withdraw trader reserved PnL");
        assertGe(usdc.balanceOf(address(lpVault)), 4_000 * C_UNIT, "reserved PnL remains in vault");

        // Maintenance fee crystallization over 10 years must cap chargeableHours at 1 year (8760h).
        vm.startPrank(LP);
        usdc.approve(address(lpVault), 10_000 * C_UNIT);
        lpVault.depositLp(10_000 * C_UNIT);
        vm.stopPrank();
        uint256 preShares = lpVault.totalLpShares();
        vm.warp(block.timestamp + 3650 days);
        uint256 feeShares = lpVault.crystallizeMaintenanceFee();
        assertLe(feeShares, (preShares * 15) / 100, "fee catch-up bounded to 1 year");
    }
}
