// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MockAssetToken} from "../src/MockAssetToken.sol";
import {StrategySleeveMock} from "../src/StrategySleeveMock.sol";
import {TrancheAccessControl} from "../src/TrancheAccessControl.sol";
import {TrancheTimelockController} from "../src/TrancheTimelockController.sol";
import {TrancheComplianceRegistry} from "../src/TrancheComplianceRegistry.sol";
import {YieldSleeveAllocator} from "../src/YieldSleeveAllocator.sol";
import {SeniorTrancheVault} from "../src/SeniorTrancheVault.sol";
import {JuniorTrancheVault} from "../src/JuniorTrancheVault.sol";
import {TrancheFeeCollector} from "../src/TrancheFeeCollector.sol";
import {TrancheAccountant} from "../src/TrancheAccountant.sol";
import {TrancheKernel} from "../src/TrancheKernel.sol";
import {TrancheRedemptionRouter} from "../src/TrancheRedemptionRouter.sol";
import {TrancheLens} from "../src/TrancheLens.sol";

contract TrancheSecurityTest is TestBase {
    MockAssetToken internal asset;
    TrancheAccessControl internal acl;
    TrancheTimelockController internal timelock;
    TrancheComplianceRegistry internal compliance;
    YieldSleeveAllocator internal allocator;
    StrategySleeveMock internal stSleeveA;
    StrategySleeveMock internal stSleeveB;
    StrategySleeveMock internal jtSleeveA;
    StrategySleeveMock internal jtSleeveB;
    TrancheFeeCollector internal feeCollector;
    TrancheAccountant internal accountant;
    TrancheKernel internal kernel;
    SeniorTrancheVault internal seniorVault;
    JuniorTrancheVault internal juniorVault;
    TrancheRedemptionRouter internal router;
    TrancheLens internal lens;

    address internal alice = address(0xA11CE2);
    address internal bob = address(0xB0B2);
    address internal carol = address(0xCA012);
    address internal attacker = address(0xD00D2);
    address internal feeRecipient = address(0xFEE2);

    function setUp() public {
        asset = new MockAssetToken("USD Reserve", "USDR", 18);
        acl = new TrancheAccessControl(address(this));
        timelock = new TrancheTimelockController(address(acl), 1 hours);
        compliance = new TrancheComplianceRegistry(address(acl));
        allocator = new YieldSleeveAllocator(address(asset), address(acl));
        feeCollector = new TrancheFeeCollector(address(acl), feeRecipient);
        accountant = new TrancheAccountant(
            address(acl),
            0.20e18, // 20% minimum coverage
            0.85e18, // 85% LLTV
            0.30e18, // 30% senior yield share to junior
            0.10e18, // 10% senior fee
            0.10e18, // 10% junior fee
            0.05e18, // 5% self-liquidation bonus
            7 days   // fixed-term recovery window
        );
        kernel = new TrancheKernel(
            address(asset),
            address(acl),
            address(compliance),
            address(allocator),
            address(feeCollector),
            address(accountant)
        );
        seniorVault = new SeniorTrancheVault("Senior Tranche", "srTR", address(kernel), address(compliance));
        juniorVault = new JuniorTrancheVault("Junior Tranche", "jrTR", address(kernel), address(compliance));

        allocator.setKernel(address(kernel));
        accountant.setKernel(address(kernel));
        feeCollector.configure(address(kernel), address(seniorVault), address(juniorVault));
        kernel.configureVaults(address(seniorVault), address(juniorVault));

        stSleeveA = new StrategySleeveMock(address(asset), address(allocator), "Senior-A");
        stSleeveB = new StrategySleeveMock(address(asset), address(allocator), "Senior-B");
        jtSleeveA = new StrategySleeveMock(address(asset), address(allocator), "Junior-A");
        jtSleeveB = new StrategySleeveMock(address(asset), address(allocator), "Junior-B");
        allocator.registerSleeve(true, address(stSleeveA));
        allocator.registerSleeve(true, address(stSleeveB));
        allocator.registerSleeve(false, address(jtSleeveA));
        allocator.registerSleeve(false, address(jtSleeveB));

        router = new TrancheRedemptionRouter(
            address(asset),
            address(acl),
            address(compliance),
            address(kernel),
            address(seniorVault),
            address(juniorVault),
            1 hours
        );
        lens = new TrancheLens(
            address(allocator),
            address(seniorVault),
            address(juniorVault),
            address(feeCollector),
            address(accountant),
            address(kernel),
            address(router)
        );

        asset.mint(alice, 5_000_000e18);
        asset.mint(bob, 5_000_000e18);
        asset.mint(carol, 5_000_000e18);
        asset.mint(attacker, 5_000_000e18);
    }

    function _depositJunior(address user, uint256 amount) internal returns (uint256) {
        vm.startPrank(user);
        asset.approve(address(kernel), amount);
        uint256 shares = kernel.depositJunior(amount, user);
        vm.stopPrank();
        return shares;
    }

    function _depositSenior(address user, uint256 amount) internal returns (uint256) {
        vm.startPrank(user);
        asset.approve(address(kernel), amount);
        uint256 shares = kernel.depositSenior(amount, user);
        vm.stopPrank();
        return shares;
    }

    /// @notice Bug 1: Severe write-down to zero raw/effective NAV followed by recovery must restore Senior first.
    function test_severeWriteDownRecoveryRestoresSeniorBeforeJunior() public {
        _depositJunior(attacker, 20_000e18);
        uint256 stShares = _depositSenior(alice, 100_000e18);
        allocator.allocateToSleeve(true, 0, 100_000e18);
        allocator.allocateToSleeve(false, 0, 20_000e18);

        // Severe loss wipes both raw NAVs to 0 while shares remain outstanding.
        stSleeveA.realizeCollateralLoss(100_000e18);
        jtSleeveA.realizeCollateralLoss(20_000e18);
        kernel.syncAccounting();

        assertEq(accountant.seniorEffectiveNav(), 0, "ST_WIPED");
        assertEq(accountant.juniorEffectiveNav(), 0, "JT_WIPED");
        assertEq(accountant.seniorImpermanentLoss(), 100_000e18, "ST_IL_RECORDED");

        // Underlying recovers: +50k on Senior sleeve, +10k on Junior sleeve.
        stSleeveA.realizeYield(50_000e18);
        jtSleeveA.realizeYield(10_000e18);
        kernel.syncAccounting();

        // Senior has first claim on recovery until seniorImpermanentLoss (100k) is made whole.
        assertEq(accountant.seniorEffectiveNav(), 60_000e18, "ST_MUST_RECOVER_FIRST");
        assertEq(accountant.juniorEffectiveNav(), 0, "JT_CANNOT_HIJACK_ST_RECOVERY");
        assertEq(accountant.seniorImpermanentLoss(), 40_000e18, "ST_IL_REDUCED_BY_60K");

        // Junior attacker must NOT be able to redeem senior's recovered assets.
        vm.prank(attacker);
        try kernel.redeemJunior(10_000e18, attacker) returns (uint256 stolen) {
            assertEq(stolen, 0, "JT_STOLE_ST_RECOVERY");
        } catch {}

        // Honest Senior holder can redeem the recovered 60k.
        uint256 aliceBefore = asset.balanceOf(alice);
        vm.prank(alice);
        uint256 out = kernel.redeemSenior(stShares, alice);
        assertEq(out, 60_000e18, "ALICE_REDEEMS_RECOVERY");
        assertEq(asset.balanceOf(alice) - aliceBefore, 60_000e18, "ALICE_RECEIVED_RECOVERY");
    }

    /// @notice Bug 2: Repeated Senior deposit + immediate redeem cannot dilute seniorImpermanentLoss.
    function test_seniorImpermanentLossCannotBeDilutedByDepositRedeemCycle() public {
        _depositJunior(bob, 20_000e18);
        _depositSenior(alice, 100_000e18);
        allocator.allocateToSleeve(true, 0, 100_000e18);

        // Senior suffers -40k: JT absorbs 20k, ST suffers 20k impermanent loss.
        stSleeveA.realizeCollateralLoss(40_000e18);
        kernel.syncAccounting();

        uint256 initialStIL = accountant.seniorImpermanentLoss();
        assertEq(initialStIL, 20_000e18, "INITIAL_ST_IL");

        // Attacker injects Junior buffer so raw coverage is satisfied, then tries ST deposit-and-redeem cycle.
        _depositJunior(attacker, 20_000e18);

        vm.startPrank(attacker);
        asset.approve(address(kernel), 40_000e18);
        bool deposited = false;
        uint256 minted = 0;
        try kernel.depositSenior(40_000e18, attacker) returns (uint256 s) {
            deposited = true;
            minted = s;
        } catch {}
        if (deposited && minted > 0) {
            kernel.redeemSenior(minted, attacker);
        }
        vm.stopPrank();

        assertGe(accountant.seniorImpermanentLoss(), initialStIL, "ST_IL_WAS_DILUTED");
    }

    /// @notice Bug 3: Senior deposits must enforce LLTV, and self-liquidation bonus must cap at LLTV cure.
    function test_seniorDepositEnforcesLltvAndSelfLiquidationBonusCapsAtCure() public {
        // Part A: Coverage passes on deflated raw NAV, but deposit pushes LTV >= LLTV (85%).
        _depositJunior(bob, 45_000e18);
        _depositSenior(alice, 100_000e18);
        allocator.allocateToSleeve(true, 0, 100_000e18);

        // ST loses 21k -> stRaw=79k, stEff=100k, jtEff=24k (LTV = 100/124 = 80.6% < 85%).
        stSleeveA.realizeCollateralLoss(21_000e18);
        kernel.syncAccounting();
        assertLt(accountant.currentLtvWad(), accountant.lltvWad(), "HEALTHY_BEFORE_ATTACK");

        // A 41k ST deposit satisfies raw coverage (120k * 0.20 = 24k <= 24k) but pushes LTV to 141/165 = 85.45%.
        uint256 attackerBalBefore = asset.balanceOf(attacker);
        vm.startPrank(attacker);
        asset.approve(address(kernel), 41_000e18);
        bool depositAllowed = false;
        try kernel.depositSenior(41_000e18, attacker) returns (uint256 shares) {
            depositAllowed = true;
            kernel.redeemSenior(shares, attacker);
        } catch {}
        vm.stopPrank();

        assertFalse(depositAllowed, "ST_DEPOSIT_PUSHED_ABOVE_LLTV");
        assertLe(asset.balanceOf(attacker), attackerBalBefore, "ATTACKER_EXTRACTED_LIQ_BONUS");

        // Part B: Legitimate LLTV breach (86% LTV vs 85% LLTV) -> large ST withdrawal bonus must cap at cure amount.
        // Drop ST by 10k more -> stEff=100k, jtEff=14k -> LTV = 100/114 = 87.7% >= 85%.
        // Wait: let's engineer exact stEff=86k, jtEff=14k (total 100k, LTV=86.0%).
        // Currently stEff=100k, jtEff=24k. Alice redeems 14k ST -> stEff=86k, jtEff=24k. Then ST drops 10k -> jtEff=14k!
        vm.prank(alice);
        kernel.redeemSenior(14_000e18, alice);
        stSleeveA.realizeCollateralLoss(10_000e18);
        kernel.syncAccounting();

        assertEq(accountant.seniorEffectiveNav(), 86_000e18, "ST_86K");
        assertEq(accountant.juniorEffectiveNav(), 14_000e18, "JT_14K");
        assertEq(accountant.currentLtvWad(), 0.86e18, "EXACT_86PCT_LTV");

        // Alice withdraws 70k of ST in one tx.
        // Exact cure NAV to restore 85% LTV with 5% bonus is 1k / (1 - 0.85*1.05) = 9,302.32 -> bonus ~= 465.12.
        // Uncapped buggy bonus pays 5% * 70k = 3,500 (7.5x overpayment draining JT!).
        uint256 jtBefore = accountant.juniorEffectiveNav();
        uint256 aliceBefore = asset.balanceOf(alice);
        vm.prank(alice);
        uint256 outAssets = kernel.redeemSenior(70_000e18, alice);
        uint256 bonusPaid = outAssets - 70_000e18;

        assertGt(bonusPaid, 0, "CURE_BONUS_SHOULD_BE_NONZERO");
        assertLe(bonusPaid, 500e18, "BONUS_EXCEEDED_CURE_CAP");
        assertEq(asset.balanceOf(alice) - aliceBefore, outAssets, "ALICE_OUT_MATCH");
        assertEq(jtBefore - accountant.juniorEffectiveNav(), bonusPaid, "JT_DEBIT_MATCH");
    }

    /// @notice Bug 4: Simultaneous JT yield + ST loss wiping JT NAV must not underflow-brick fees, and dust ticks accumulate.
    function test_protocolFeesSurviveZeroNavSyncAndAccumulateDustTicks() public {
        // Part A: Simultaneous JT yield (+5k) and ST loss (-25k) drives jtEffectiveNav to 0 while jtFeeAccrued > 0.
        _depositJunior(bob, 20_000e18);
        _depositSenior(alice, 100_000e18);
        allocator.allocateToSleeve(true, 0, 100_000e18);
        allocator.allocateToSleeve(false, 0, 20_000e18);

        jtSleeveA.realizeYield(5_000e18);
        stSleeveA.realizeCollateralLoss(25_000e18);

        // Must NOT revert with arithmetic underflow on fee minting!
        kernel.syncAccounting();
        assertEq(accountant.juniorEffectiveNav(), 0, "JT_WIPED_CLEANLY");
        assertEq(accountant.seniorEffectiveNav(), 100_000e18, "ST_PROTECTED");

        // Subsequent operations must remain unbricked.
        vm.prank(alice);
        uint256 out = kernel.redeemSenior(10_000e18, alice);
        assertEq(out, 10_000e18, "PROTOCOL_UNBRICKED");

        // Part B: Dust fee ticks below 1 share value must accumulate rather than being zeroed and lost.
        _assertDustFeeTicksAccumulate();
    }

    function _assertDustFeeTicksAccumulate() internal {
        TrancheAccessControl acl2 = new TrancheAccessControl(address(this));
        TrancheComplianceRegistry comp2 = new TrancheComplianceRegistry(address(acl2));
        YieldSleeveAllocator alloc2 = new YieldSleeveAllocator(address(asset), address(acl2));
        TrancheFeeCollector fee2 = new TrancheFeeCollector(address(acl2), feeRecipient);
        TrancheAccountant acct2 = new TrancheAccountant(
            address(acl2),
            0.20e18,
            0.85e18,
            0.30e18,
            0.10e18,
            0.10e18,
            0.05e18,
            7 days
        );
        TrancheKernel kern2 = new TrancheKernel(
            address(asset),
            address(acl2),
            address(comp2),
            address(alloc2),
            address(fee2),
            address(acct2)
        );
        SeniorTrancheVault sv2 = new SeniorTrancheVault("sr2", "sr2", address(kern2), address(comp2));
        JuniorTrancheVault jv2 = new JuniorTrancheVault("jr2", "jr2", address(kern2), address(comp2));
        alloc2.setKernel(address(kern2));
        acct2.setKernel(address(kern2));
        fee2.configure(address(kern2), address(sv2), address(jv2));
        kern2.configureVaults(address(sv2), address(jv2));
        StrategySleeveMock jtS2 = new StrategySleeveMock(address(asset), address(alloc2), "JT-Dust");
        alloc2.registerSleeve(false, address(jtS2));

        vm.startPrank(bob);
        asset.approve(address(kern2), 1e18);
        kern2.depositJunior(1e18, bob);
        vm.stopPrank();
        alloc2.allocateToSleeve(false, 0, 1e18);

        // Inflate share price to ~90 assets/share so a 50-wei fee per tick rounds to 0 shares individually.
        jtS2.realizeYield(99e18);
        kern2.syncAccounting();
        uint256 feeSharesBefore = jv2.balanceOf(feeRecipient);

        for (uint256 i = 0; i < 20; ++i) {
            jtS2.realizeYield(500);
            kern2.syncAccounting();
        }

        assertGt(jv2.balanceOf(feeRecipient), feeSharesBefore, "DUST_FEES_WERE_LOST");
    }

    /// @notice Bug 5: Junior holders must be able to redeem ST-backed effective NAV when lastJuniorRawNav == 0 and jtSelfIL > 0.
    function test_juniorRedemptionWorksWhenJuniorRawNavZeroWithSelfIL() public {
        uint256 jtShares = _depositJunior(bob, 50_000e18);
        _depositSenior(alice, 100_000e18);
        allocator.allocateToSleeve(true, 0, 100_000e18);
        allocator.allocateToSleeve(false, 0, 50_000e18);

        // Senior earns 50k -> JT receives 15k yield claim backed by Senior pool.
        stSleeveA.realizeYield(50_000e18);
        kernel.syncAccounting();
        assertGt(accountant.juniorEffectiveNav(), 50_000e18, "JT_EARNED_ST_PREMIUM");

        // Junior sleeve is completely wiped to 0 -> lastJuniorRawNav == 0, jtSelfIL == 50k, jtEff == 15k.
        jtSleeveA.realizeCollateralLoss(50_000e18);
        kernel.syncAccounting();

        assertEq(accountant.lastJuniorRawNav(), 0, "JT_RAW_ZERO");
        assertEq(accountant.juniorSelfImpermanentLoss(), 50_000e18, "JT_SELF_IL_SET");
        assertGt(accountant.juniorEffectiveNav(), 0, "JT_STILL_HAS_ST_BACKED_NAV");

        // Senior holders exit first so coverage/LLTV allows Junior to redeem freely.
        uint256 aliceStShares = seniorVault.balanceOf(alice);
        vm.prank(alice);
        kernel.redeemSenior(aliceStShares, alice);

        uint256 feeStShares = seniorVault.balanceOf(feeRecipient);
        if (feeStShares > 0) {
            vm.prank(feeRecipient);
            kernel.redeemSenior(feeStShares, feeRecipient);
        }

        assertEq(accountant.lastJuniorRawNav(), 0, "JT_RAW_STILL_ZERO");
        assertGt(accountant.juniorEffectiveNav(), 0, "JT_EFF_STILL_POSITIVE");

        // Now Bob redeems half then remaining JT shares while lastJuniorRawNav == 0 and jtSelfIL > 0.
        uint256 bobBefore = asset.balanceOf(bob);
        vm.startPrank(bob);
        uint256 out1 = kernel.redeemJunior(jtShares / 2, bob);
        uint256 out2 = kernel.redeemJunior(jtShares - (jtShares / 2), bob);
        vm.stopPrank();

        assertGt(out1, 0, "JT_PARTIAL_REDEEM_SUCCEEDED");
        assertGt(out2, 0, "JT_FULL_REDEEM_SUCCEEDED");
        assertEq(asset.balanceOf(bob) - bobBefore, out1 + out2, "BOB_RECEIVED_CLAIM");
        assertEq(
            accountant.seniorEffectiveNav() + accountant.juniorEffectiveNav(),
            accountant.lastSeniorRawNav() + accountant.lastJuniorRawNav(),
            "CONSERVATION_AFTER_JT_EXIT"
        );
    }

    /// @notice Bug 6: Multi-sleeve allocator must aggregate signed sleeve net values so underwater debt cannot inflate NAV or mint phantom fees.
    function test_multiSleeveNavReflectsUnderwaterDebtWithoutPhantomFees() public {
        _depositJunior(bob, 60_000e18);
        _depositSenior(alice, 100_000e18);

        // Allocate 50k to stSleeveA and 50k to stSleeveB.
        allocator.allocateToSleeve(true, 0, 50_000e18);
        allocator.allocateToSleeve(true, 1, 50_000e18);
        kernel.syncAccounting();

        stSleeveA.accrueDebtLiability(50_000e18);
        kernel.syncAccounting(); // Clean baseline: stSleeveA=0, stSleeveB=50k -> true stRawNav=50k.
        uint256 stFeeBefore = seniorVault.balanceOf(feeRecipient);
        uint256 jtFeeBefore = juniorVault.balanceOf(feeRecipient);

        // Now stSleeveA accrues +20k more debt (-20k underwater) while stSleeveB earns +10k yield (+60k).
        // True portfolio net = -20k + 60k = 40k (a real -10k loss).
        // Zero-clipped bug reports max(0, -20k) + 60k = 60k (a fake +10k profit).
        stSleeveA.accrueDebtLiability(20_000e18);
        stSleeveB.realizeYield(10_000e18);

        assertEq(allocator.poolRawNav(true), 40_000e18, "RAW_NAV_MUST_INCLUDE_UNDERWATER_DEBT");

        kernel.syncAccounting();
        // Because true NAV fell from 50k -> 40k, ZERO performance fee shares may be minted!
        assertEq(seniorVault.balanceOf(feeRecipient), stFeeBefore, "PHANTOM_ST_FEE_MINTED");
        assertEq(juniorVault.balanceOf(feeRecipient), jtFeeBefore, "PHANTOM_JT_FEE_MINTED");

        // Verify total floor at zero when aggregate signed NAV is negative (must not underflow).
        stSleeveA.accrueDebtLiability(100_000e18);
        assertEq(allocator.poolRawNav(true), 0, "AGGREGATE_FLOOR_AT_ZERO");
    }

    struct FreshRouterEnv {
        YieldSleeveAllocator alloc;
        TrancheKernel kern;
        SeniorTrancheVault sv;
        JuniorTrancheVault jv;
        StrategySleeveMock stSleeve;
        TrancheRedemptionRouter rtr;
    }

    function _deployFreshRouterEnv() internal returns (FreshRouterEnv memory env) {
        TrancheAccessControl acl2 = new TrancheAccessControl(address(this));
        TrancheComplianceRegistry comp2 = new TrancheComplianceRegistry(address(acl2));
        env.alloc = new YieldSleeveAllocator(address(asset), address(acl2));
        TrancheFeeCollector fee2 = new TrancheFeeCollector(address(acl2), feeRecipient);
        TrancheAccountant acct2 = new TrancheAccountant(
            address(acl2),
            0.20e18,
            0.85e18,
            0.30e18,
            0.10e18,
            0.10e18,
            0.05e18,
            7 days
        );
        env.kern = new TrancheKernel(
            address(asset),
            address(acl2),
            address(comp2),
            address(env.alloc),
            address(fee2),
            address(acct2)
        );
        env.sv = new SeniorTrancheVault("sr2", "sr2", address(env.kern), address(comp2));
        env.jv = new JuniorTrancheVault("jr2", "jr2", address(env.kern), address(comp2));
        env.alloc.setKernel(address(env.kern));
        acct2.setKernel(address(env.kern));
        fee2.configure(address(env.kern), address(env.sv), address(env.jv));
        env.kern.configureVaults(address(env.sv), address(env.jv));
        env.stSleeve = new StrategySleeveMock(address(asset), address(env.alloc), "ST-Q");
        env.alloc.registerSleeve(true, address(env.stSleeve));
        env.rtr = new TrancheRedemptionRouter(
            address(asset),
            address(acl2),
            address(comp2),
            address(env.kern),
            address(env.sv),
            address(env.jv),
            1 hours
        );
    }

    /// @notice Bug 7: Async router must enforce compliance on queued owner/receiver and clear zero-value Senior dust heads.
    function test_asyncRouterEnforcesComplianceAndClearsZeroValueSeniorDustHead() public {
        _assertComplianceFreezeBlockedOnRouter();
        _assertZeroValueSeniorDustHeadDoesNotDeferJuniorExit();
    }

    function _assertComplianceFreezeBlockedOnRouter() internal {
        _depositJunior(bob, 60_000e18);
        _depositSenior(alice, 100_000e18);

        vm.startPrank(alice);
        seniorVault.approve(address(router), 20_000e18);
        uint256 reqCancel = router.queueRedemption(true, 10_000e18, carol);
        router.queueRedemption(true, 10_000e18, carol);
        vm.stopPrank();

        // Compliance freezes Alice while requests are pending.
        compliance.setFrozen(alice, true);

        // Alice must NOT be able to cancel to clean address Carol.
        vm.prank(alice);
        bool cancelSucceeded = false;
        try router.cancelRedemption(reqCancel, carol) {
            cancelSucceeded = true;
        } catch {}
        assertFalse(cancelSucceeded, "FROZEN_USER_ESCAPED_VIA_CANCEL");
        assertEq(seniorVault.balanceOf(carol), 0, "CAROL_RECEIVED_FROZEN_SHARES");

        // Settling epoch must NOT pay out Alice's frozen redemption to Carol.
        uint256 carolAssetBefore = asset.balanceOf(carol);
        vm.warp(block.timestamp + 1 hours);
        router.settleEpochQueue(10);
        assertEq(asset.balanceOf(carol), carolAssetBefore, "FROZEN_USER_ESCAPED_VIA_SETTLE");

        compliance.setFrozen(alice, false);
    }

    function _assertZeroValueSeniorDustHeadDoesNotDeferJuniorExit() internal {
        FreshRouterEnv memory env = _deployFreshRouterEnv();

        // Seed 20k JT + 100k ST, then drop ST by 25k so stEff=95k < stSupply=100k (1 wei ST share quotes 0 assets).
        vm.startPrank(bob);
        asset.approve(address(env.kern), 80_000e18);
        env.kern.depositJunior(20_000e18, bob);
        vm.stopPrank();

        vm.startPrank(alice);
        asset.approve(address(env.kern), 100_000e18);
        env.kern.depositSenior(100_000e18, alice);
        vm.stopPrank();
        env.alloc.allocateToSleeve(true, 0, 100_000e18);

        env.stSleeve.realizeCollateralLoss(25_000e18);
        env.kern.syncAccounting();

        // Bob recapitalizes JT with 60k so Junior exit has ample coverage and LTV headroom.
        vm.prank(bob);
        env.kern.depositJunior(60_000e18, bob);

        // Alice transfers 1 wei ST share to attacker so attacker can queue a dust Senior head behind Alice's payable head.
        vm.prank(alice);
        env.sv.transfer(attacker, 1);

        vm.startPrank(alice);
        env.sv.approve(address(env.rtr), 10_000e18);
        env.rtr.queueRedemption(true, 10_000e18, alice);
        vm.stopPrank();

        vm.startPrank(attacker);
        env.sv.approve(address(env.rtr), 1);
        env.rtr.queueRedemption(true, 1, attacker);
        vm.stopPrank();

        // Honest Bob queues mature fundable Junior exit; attacker queues Junior deposit in same epoch.
        vm.startPrank(bob);
        env.jv.approve(address(env.rtr), 20_000e18);
        uint256 bobJrReq = env.rtr.queueRedemption(false, 20_000e18, bob);
        vm.stopPrank();

        vm.startPrank(attacker);
        asset.approve(address(env.rtr), 10_000e18);
        env.rtr.queueDeposit(false, 10_000e18, attacker);
        vm.stopPrank();

        uint256 bobBalBefore = asset.balanceOf(bob);
        vm.warp(block.timestamp + 1 hours);
        env.rtr.settleEpochQueue(10);

        // Dust Senior head must have been refunded/cleared in the SAME call so Bob's mature Junior exit settled.
        (, , , , , , TrancheRedemptionRouter.RequestStatus bobStatus) = env.rtr.redemptionRequests(bobJrReq);
        assertTrue(bobStatus == TrancheRedemptionRouter.RequestStatus.SETTLED, "DUST_SENIOR_HEAD_DEFERRED_JUNIOR_EXIT");
        assertGt(asset.balanceOf(bob), bobBalBefore, "BOB_RECEIVED_JUNIOR_EXIT");
        assertEq(env.rtr.pendingSeniorRedeemCount(), 0, "SENIOR_QUEUE_CLEARED");
    }

    /// @notice Bug 8: Risk parameter updates must enforce live coverage/LLTV and protect active FIXED_TERM recovery.
    function test_riskParameterUpdatesEnforceLiveStateAndProtectActiveFixedTerm() public {
        _depositJunior(bob, 30_000e18);
        _depositSenior(alice, 100_000e18);
        allocator.allocateToSleeve(true, 0, 100_000e18);
        // Live LTV = 100/130 = 76.92%, live coverage ratio JT/ST = 30%.

        // Attempting to raise coverageWad to 40% (violating live 30% buffer) must revert.
        bool badCovAllowed = false;
        try accountant.setCoverageWad(0.40e18) {
            badCovAllowed = true;
        } catch {}
        assertFalse(badCovAllowed, "LIVE_COVERAGE_BREACH_ALLOWED");

        // Attempting to lower lltvWad to 75% (below live 76.92% LTV) must revert.
        bool badLltvAllowed = false;
        try accountant.setLltvWad(0.75e18) {
            badLltvAllowed = true;
        } catch {}
        assertFalse(badLltvAllowed, "LIVE_LLTV_BREACH_ALLOWED");

        // Trigger a Senior loss of 5k so JT covers it and enters FIXED_TERM with juniorCoverageImpermanentLoss = 5k.
        stSleeveA.realizeCollateralLoss(5_000e18);
        kernel.syncAccounting();
        assertTrue(accountant.marketState() == TrancheAccountant.MarketState.FIXED_TERM, "IN_FIXED_TERM");
        assertEq(accountant.juniorCoverageImpermanentLoss(), 5_000e18, "HAS_JT_COV_IL");

        // Setting fixedTermDuration to 0 during active FIXED_TERM must revert rather than wiping JT coverage IL.
        bool zeroTermAllowed = false;
        try accountant.setFixedTermDuration(0) {
            zeroTermAllowed = true;
        } catch {}
        assertFalse(zeroTermAllowed, "ZERO_TERM_WIPED_ACTIVE_FIXED_TERM");
        assertTrue(accountant.marketState() == TrancheAccountant.MarketState.FIXED_TERM, "STILL_FIXED_TERM");
        assertEq(accountant.juniorCoverageImpermanentLoss(), 5_000e18, "JT_COV_IL_PRESERVED");

        // Valid atomic parameter update that satisfies static + live state must succeed.
        accountant.setRiskParameters(0.22e18, 0.84e18, 0.25e18, 0.04e18);
        assertEq(accountant.coverageWad(), 0.22e18, "VALID_ATOMIC_UPDATE");
        assertEq(accountant.lltvWad(), 0.84e18, "VALID_ATOMIC_LLTV");
    }
}
