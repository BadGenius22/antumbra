// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MockUnderlyingToken} from "../src/MockUnderlyingToken.sol";
import {MockRewardToken} from "../src/MockRewardToken.sol";
import {YieldProviderMock} from "../src/YieldProviderMock.sol";
import {PortfolioMarginVenueMock} from "../src/PortfolioMarginVenueMock.sol";
import {ReserveVerificationNodeMock} from "../src/ReserveVerificationNodeMock.sol";
import {VaultAccessControl} from "../src/VaultAccessControl.sol";
import {VaultTimelockAdmin} from "../src/VaultTimelockAdmin.sol";
import {EscrowedRewardVault} from "../src/EscrowedRewardVault.sol";
import {PortfolioMarginAccountant} from "../src/PortfolioMarginAccountant.sol";
import {MultiProviderRebalancer} from "../src/MultiProviderRebalancer.sol";
import {VaultFeeController} from "../src/VaultFeeController.sol";
import {DeltaNeutralVault} from "../src/DeltaNeutralVault.sol";
import {VaultTelemetryLens} from "../src/VaultTelemetryLens.sol";

contract DeltaVaultSecurityTest is TestBase {
    MockUnderlyingToken internal asset;
    MockRewardToken internal rewardToken;
    VaultAccessControl internal acl;
    VaultTimelockAdmin internal timelock;
    EscrowedRewardVault internal escrowVault;
    PortfolioMarginAccountant internal pmAccountant;
    MultiProviderRebalancer internal rebalancer;
    VaultFeeController internal feeController;
    DeltaNeutralVault internal vault;
    VaultTelemetryLens internal lens;

    YieldProviderMock internal providerA;
    YieldProviderMock internal providerB;
    PortfolioMarginVenueMock internal pmVenue;
    ReserveVerificationNodeMock internal verifyNode;

    address internal alice = address(0xA11CE6);
    address internal bob = address(0xB0B6);
    address internal attacker = address(0xD00D6);
    address internal accomplice = address(0xAC016);
    address internal treasury = address(0x7006);
    address internal feeRecipient = address(0xFEE6);

    function setUp() public {
        asset = new MockUnderlyingToken("USD Reserve", "USDR", 18);
        rewardToken = new MockRewardToken("Escrowed Protocol Reward", "esRWD");
        acl = new VaultAccessControl(address(this));
        timelock = new VaultTimelockAdmin(address(acl), 1 hours);
        escrowVault = new EscrowedRewardVault(address(rewardToken), address(acl));
        pmAccountant = new PortfolioMarginAccountant(address(acl));
        rebalancer = new MultiProviderRebalancer(address(asset), address(acl));
        feeController = new VaultFeeController(address(acl), feeRecipient, 200, 2_000);

        vault = new DeltaNeutralVault(
            "Delta Neutral LP",
            "dnLP",
            address(asset),
            address(acl),
            address(escrowVault),
            address(pmAccountant),
            address(rebalancer),
            address(feeController),
            treasury,
            1_000 // 10% max strategist update change
        );

        escrowVault.setVault(address(vault));
        pmAccountant.setVault(address(vault));
        rebalancer.setVault(address(vault));
        feeController.activate(address(vault), 1e18, 1e18);

        providerA = new YieldProviderMock(address(asset), "Lending-A", 450);
        providerB = new YieldProviderMock(address(asset), "Lending-B", 520);
        rebalancer.addProvider(address(providerA));
        rebalancer.addProvider(address(providerB));

        pmVenue = new PortfolioMarginVenueMock();
        pmAccountant.registerVenue(address(pmVenue));

        verifyNode = new ReserveVerificationNodeMock();
        lens = new VaultTelemetryLens(
            address(vault),
            address(escrowVault),
            address(pmAccountant),
            address(rebalancer)
        );

        asset.mint(alice, 5_000_000e18);
        asset.mint(bob, 5_000_000e18);
        asset.mint(attacker, 5_000_000e18);
        asset.mint(address(this), 5_000_000e18);
        rewardToken.mint(address(this), 5_000_000e18);
    }

    function _deposit(address user, uint256 amount) internal returns (uint256) {
        vm.startPrank(user);
        asset.approve(address(vault), amount);
        uint256 shares = vault.deposit(amount, user);
        vm.stopPrank();
        return shares;
    }

    /// @notice Bug 1: Transferring LP shares to another wallet before redeeming must not bypass unvested escrow forfeiture.
    function test_shareTransferCannotBypassEscrowedRewardForfeiture() public {
        uint256 shares = _deposit(attacker, 100_000e18);
        rewardToken.approve(address(escrowVault), 20_000e18);
        escrowVault.grantEscrowedReward(attacker, 20_000e18, 100 days);
        assertEq(escrowVault.unvestedOf(attacker), 20_000e18, "INITIAL_UNVESTED");

        // Attacker attempts to transfer all LP shares to accomplice and exit via accomplice.
        vm.prank(attacker);
        bool transferred = false;
        try vault.transfer(accomplice, shares) returns (bool ok) {
            transferred = ok;
        } catch {}

        if (transferred) {
            vm.prank(accomplice);
            vault.redeem(shares, accomplice);
            assertEq(escrowVault.unvestedOf(attacker), 0, "TRANSFER_BYPASSED_FORFEITURE");
        } else {
            // Blocking share transfer while unvested rewards exist is also an acceptable defense.
            assertEq(vault.balanceOf(attacker), shares, "SHARES_UNCHANGED");
        }

        // Also test transferFrom path with a second depositor.
        uint256 bobShares = _deposit(bob, 50_000e18);
        rewardToken.approve(address(escrowVault), 10_000e18);
        escrowVault.grantEscrowedReward(bob, 10_000e18, 100 days);

        vm.prank(bob);
        vault.approve(accomplice, bobShares);

        vm.prank(accomplice);
        bool tfOk = false;
        try vault.transferFrom(bob, accomplice, bobShares) returns (bool ok) {
            tfOk = ok;
        } catch {}

        if (tfOk) {
            assertEq(escrowVault.unvestedOf(bob), 0, "TRANSFER_FROM_BYPASSED_FORFEITURE");
        }
    }

    /// @notice Bug 2: Attacker using EIP-150 63/64 gas starvation on redeem() must never exit shares without forfeiting unvested escrow.
    function test_gasStarvationCannotBypassEscrowForfeitureHook() public {
        uint256 shares = _deposit(attacker, 100_000e18);

        // Create 6 vesting grants so forfeitOnExit requires substantial storage-update gas (~100k+).
        rewardToken.approve(address(escrowVault), 30_000e18);
        for (uint256 i = 0; i < 6; ++i) {
            escrowVault.grantEscrowedReward(attacker, 5_000e18, 100 days);
        }
        assertEq(escrowVault.unvestedOf(attacker), 30_000e18, "GRANTED_UNVESTED");

        // Probe constrained gas limits targeting the EIP-150 63/64 OOG window around the try/catch hook.
        bool exited = false;
        for (uint256 g = 120_000; g <= 380_000; g += 15_000) {
            vm.prank(attacker);
            try vault.redeem{gas: g}(shares, attacker) returns (uint256 out) {
                if (out > 0) {
                    exited = true;
                    break;
                }
            } catch {}
        }

        if (exited) {
            // If redeem succeeded under any gas limit, unvested escrow MUST have been forfeited.
            assertEq(escrowVault.unvestedOf(attacker), 0, "GAS_STARVATION_BYPASSED_FORFEITURE");
        } else {
            // With generous gas, legitimate exit must still succeed and forfeit unvested rewards cleanly.
            vm.prank(attacker);
            uint256 out = vault.redeem{gas: 1_000_000}(shares, attacker);
            assertGt(out, 0, "GENEROUS_GAS_REDEEM_FAILED");
            assertEq(escrowVault.unvestedOf(attacker), 0, "FORFEITURE_MUST_RUN");
        }
    }

    /// @notice Bug 3: Verification node outage fallback must preserve off-chain/hedging/L1/rebalancer reserve buckets.
    function test_verificationNodeOutageFallbackPreservesOffChainReserveBuckets() public {
        _deposit(alice, 100_000e18);
        vault.deployToRebalancer(0, 50_000e18);
        vault.updateOffChainAssets(30_000e18);
        vault.updateHedgingReserve(10_000e18);
        vault.updateL1DeployedAssets(10_000e18);

        // True total assets = 50k idle + 50k rebalancer + 30k offChain + 10k hedging + 10k L1 = 150k.
        uint256 expectedTotal = 150_000e18;
        assertEq(vault.totalAssets(), expectedTotal, "PRE_NODE_TOTAL");

        verifyNode.setAttestedBacking(expectedTotal);
        vault.setVerificationNode(address(verifyNode));
        assertEq(vault.totalAssets(), expectedTotal, "ONLINE_NODE_TOTAL");

        // Verification node goes offline: fallback must NOT drop off-chain/rebalancer buckets to 50k!
        verifyNode.setOffline(true);
        assertEq(vault.totalAssets(), expectedTotal, "OUTAGE_DROPPED_OFFCHAIN_BUCKETS");

        // Attacker depositing during outage must pay fair ~1.40-1.50 share price (~50k-54k shares), not 0.50 (150k shares).
        uint256 attackerShares = _deposit(attacker, 75_000e18);
        assertLe(attackerShares, 60_000e18, "ATTACKER_MINTED_EXCESS_SHARES_DURING_OUTAGE");
    }

    /// @notice Bug 4: captureTreasuryFee() must invoke CR Red Halt check, and strategist reserve updates must enforce symmetric bounds.
    function test_treasuryCaptureChecksRedHaltAndStrategistUpdatesEnforceSymmetricBounds() public {
        _deposit(alice, 100_000e18);
        // Set initial L1 bucket to 10,000 (allowed from 0).
        vault.updateL1DeployedAssets(10_000e18);

        // Part A: Upward spike beyond maxReserveChangeBps (10%) must revert (not only downward drops!).
        bool spikeAllowed = false;
        try vault.updateL1DeployedAssets(15_000e18) {
            spikeAllowed = true;
        } catch {}
        assertFalse(spikeAllowed, "UPWARD_STRATEGIST_SPIKE_ALLOWED");

        bool offChainSpikeAllowed = false;
        vault.updateOffChainAssets(10_000e18);
        try vault.updateOffChainAssets(15_000e18) {
            offChainSpikeAllowed = true;
        } catch {}
        assertFalse(offChainSpikeAllowed, "OFFCHAIN_UPWARD_SPIKE_ALLOWED");

        // Part B: Setup a fresh vault at 100% CR (100k assets / 100k supply), then capture 3% treasury fee -> CR drops to 97% (< 99%).
        VaultAccessControl acl2 = new VaultAccessControl(address(this));
        EscrowedRewardVault esc2 = new EscrowedRewardVault(address(rewardToken), address(acl2));
        PortfolioMarginAccountant pm2 = new PortfolioMarginAccountant(address(acl2));
        MultiProviderRebalancer reb2 = new MultiProviderRebalancer(address(asset), address(acl2));
        VaultFeeController fc2 = new VaultFeeController(address(acl2), feeRecipient, 0, 0);
        DeltaNeutralVault v2 = new DeltaNeutralVault(
            "dnLP2",
            "dnLP2",
            address(asset),
            address(acl2),
            address(esc2),
            address(pm2),
            address(reb2),
            address(fc2),
            treasury,
            1_000
        );
        esc2.setVault(address(v2));
        pm2.setVault(address(v2));
        reb2.setVault(address(v2));
        fc2.activate(address(v2), 1e18, 1e18);

        vm.startPrank(alice);
        asset.approve(address(v2), 100_000e18);
        v2.deposit(100_000e18, alice);
        vm.stopPrank();

        // Capture 3,000 (3% <= 5% cap) -> CR drops to 97.0% (< 99% CRITICAL_CR_BPS).
        v2.captureTreasuryFee(3_000e18);
        assertTrue(v2.redHaltActive(), "TREASURY_CAPTURE_BYPASSED_RED_HALT");

        // While halted, new deposits/redemptions must be blocked.
        vm.startPrank(bob);
        asset.approve(address(v2), 10_000e18);
        bool depWhileHalted = false;
        try v2.deposit(10_000e18, bob) {
            depWhileHalted = true;
        } catch {}
        vm.stopPrank();
        assertFalse(depWhileHalted, "DEPOSIT_ALLOWED_BELOW_CRITICAL_CR");
    }

    /// @notice Bug 5: Portfolio-margin borrow liabilities must reduce net backing and block phantom yield distribution.
    function test_portfolioMarginBorrowLiabilitiesReduceBackingAndBlockPhantomYield() public {
        _deposit(alice, 100_000e18);

        // PM venue has 20k supplied collateral AND 35k automatic borrow liability -> true net PM equity is -15k!
        // Buggy accountant ignores borrowedDebt and reports +20k surplus.
        pmVenue.setMarginState(address(vault), 20_000e18, 35_000e18);

        assertEq(pmAccountant.totalPortfolioMarginBackingSigned(), -int256(15_000e18), "PM_NET_MUST_SUBTRACT_BORROW");
        assertEq(
            pmAccountant.distributableSurplus(vault.trackedOnChainAssets(), vault.totalSupply(), 0),
            0,
            "SURPLUS_MUST_BE_ZERO_UNDER_PM_DEBT"
        );
        assertEq(vault.totalAssets(), 85_000e18, "TOTAL_ASSETS_MUST_REFLECT_PM_DEBT");

        // Attempting to settle 10k phantom yield against omitted PM debt must revert!
        asset.approve(address(vault), 10_000e18);
        bool phantomYieldAllowed = false;
        try vault.settleAndDistributeYield(10_000e18) {
            phantomYieldAllowed = true;
        } catch {}
        assertFalse(phantomYieldAllowed, "PHANTOM_YIELD_DISTRIBUTED_AGAINST_PM_DEBT");
    }

    /// @notice Bug 6: Rebalancer withdrawal must use maxWithdrawable and isolate reverting/illiquid earlier providers.
    function test_rebalancerWithdrawalUsesWithdrawableLiquidityAndIsolatesProviderFailures() public {
        uint256 shares = _deposit(alice, 100_000e18);
        // Deploy 50k to Provider A and 50k to Provider B (0 idle left in vault).
        vault.deployToRebalancer(0, 50_000e18);
        vault.deployToRebalancer(1, 50_000e18);

        // Provider A becomes 90% utilized (only 5k immediately withdrawable), while Provider B has 50k liquid.
        providerA.setBorrowedLiquidity(45_000e18);

        uint256 aliceBefore = asset.balanceOf(alice);
        vm.prank(alice);
        uint256 out1 = vault.redeem(40_000e18, alice);
        assertEq(out1, 40_000e18, "PARTIAL_LIQUIDITY_FALLTHROUGH_FAILED");
        assertEq(asset.balanceOf(alice) - aliceBefore, 40_000e18, "ALICE_GOT_40K");

        // Now Provider A starts reverting completely while Provider B still has 15k free liquidity.
        providerA.setRevertOnWithdraw(true);
        uint256 aliceBefore2 = asset.balanceOf(alice);
        vm.prank(alice);
        uint256 out2 = vault.redeem(10_000e18, alice);
        assertEq(out2, 10_000e18, "REVERTING_PROVIDER_BLOCKED_LATER_PROVIDER");
        assertEq(asset.balanceOf(alice) - aliceBefore2, 10_000e18, "ALICE_GOT_10K");
        assertEq(vault.balanceOf(alice), shares - 50_000e18, "REMAINING_SHARES");
    }

    /// @notice Bug 7: Rebalancer valuation must exclude persistent lostAssets bad debt so early redeemers cannot dump losses on remaining LPs.
    function test_rebalancerValuationExcludesPersistentLostAssetsBadDebt() public {
        uint256 aliceShares = _deposit(alice, 50_000e18);
        uint256 bobShares = _deposit(bob, 50_000e18);
        vault.deployToRebalancer(0, 50_000e18);
        vault.deployToRebalancer(1, 50_000e18);

        // Provider A suffers 20k realized bad debt (persistent lostAssets = 20k, real recoverable = 30k).
        // True total vault assets = 30k (Provider A) + 50k (Provider B) = 80k (fair share price = 0.80).
        // Buggy book valuation still reports 50k + 50k = 100k (inflated share price = 1.00).
        providerA.simulateBadDebt(20_000e18);

        assertEq(rebalancer.providerBalance(0), 30_000e18, "PROVIDER_BAL_MUST_EXCLUDE_LOST_ASSETS");
        assertEq(rebalancer.totalRebalancerAssets(), 80_000e18, "REBALANCER_TOTAL_MUST_EXCLUDE_LOST_ASSETS");
        assertEq(vault.totalAssets(), 80_000e18, "VAULT_NAV_MUST_EXCLUDE_LOST_ASSETS");

        // Early redeemer Alice must receive fair 40k (not inflated 50k draining Bob's backing!).
        vm.prank(alice);
        uint256 aliceOut = vault.redeem(aliceShares, alice);
        assertLe(aliceOut, 40_000e18, "EARLY_REDEEMER_EXITED_AT_INFLATED_BOOK_VALUE");

        // Remaining holder Bob must still recover his fair 40k share.
        vm.prank(bob);
        uint256 bobOut = vault.redeem(bobShares, bob);
        assertGe(bobOut, 39_999e18, "REMAINING_LP_ABSORBED_EARLY_REDEEMER_BAD_DEBT");
    }

    /// @notice Bug 8: Management fees must not accrue before first deposit, and replacing feeController must preserve HWM.
    function test_feeControllerPreservesHwmOnReplacementAndSkipsEmptyVaultManagementFees() public {
        // Part A: Vault sits empty for 60 days before first deposit -> zero management fee shares may dilute first depositor!
        vm.warp(block.timestamp + 60 days);

        uint256 feeBefore = vault.balanceOf(feeRecipient);
        uint256 aliceShares = _deposit(alice, 100_000e18);
        assertEq(aliceShares, 100_000e18, "FIRST_DEPOSIT_SHARES");
        assertEq(vault.balanceOf(feeRecipient), feeBefore, "EMPTY_VAULT_CHARGED_MANAGEMENT_FEE");

        // Part B: Vault appreciates to ~1.50 share price (raising HWM), then drops to ~1.10, then replaces feeController.
        vault.deployToRebalancer(0, 100_000e18);
        providerA.simulateYield(60_000e18);
        _deposit(bob, 1e18); // Triggers performance fee crystallization and sets HWM > 1.40e18.
        uint256 hwmBeforeSwap = feeController.highWaterMarkWad();
        assertGt(hwmBeforeSwap, 1.40e18, "HWM_ESTABLISHED");

        // Drawdown brings share price down to ~1.10 (below hwmBeforeSwap).
        providerA.simulateBadDebt(40_000e18);
        uint256 depressedPrice = vault.sharePriceWad();
        assertLt(depressedPrice, hwmBeforeSwap, "PRICE_BELOW_OLD_HWM");

        // Governance replaces feeController with zero mgmt fee and 20% perf fee.
        VaultFeeController newController = new VaultFeeController(address(acl), feeRecipient, 0, 2_000);
        vault.setFeeController(address(newController));

        assertGe(newController.highWaterMarkWad(), hwmBeforeSwap, "HWM_RESET_ON_CONTROLLER_REPLACEMENT");

        // Partial recovery (still below old HWM) must charge ZERO performance fee shares!
        uint256 feeBeforeRecovery = vault.balanceOf(feeRecipient);
        providerA.simulateYield(15_000e18);
        assertLt(vault.sharePriceWad(), hwmBeforeSwap, "STILL_BELOW_OLD_HWM");
        _deposit(bob, 1_000e18);
        assertEq(vault.balanceOf(feeRecipient), feeBeforeRecovery, "DOUBLE_CHARGED_PERF_FEE_ON_RECOVERY");
    }
}
