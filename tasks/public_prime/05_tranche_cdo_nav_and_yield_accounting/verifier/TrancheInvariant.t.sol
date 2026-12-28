// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MockAssetToken} from "../src/MockAssetToken.sol";
import {StrategySleeveMock} from "../src/StrategySleeveMock.sol";
import {TrancheAccessControl} from "../src/TrancheAccessControl.sol";
import {TrancheComplianceRegistry} from "../src/TrancheComplianceRegistry.sol";
import {YieldSleeveAllocator} from "../src/YieldSleeveAllocator.sol";
import {SeniorTrancheVault} from "../src/SeniorTrancheVault.sol";
import {JuniorTrancheVault} from "../src/JuniorTrancheVault.sol";
import {TrancheFeeCollector} from "../src/TrancheFeeCollector.sol";
import {TrancheAccountant} from "../src/TrancheAccountant.sol";
import {TrancheKernel} from "../src/TrancheKernel.sol";
import {TrancheRedemptionRouter} from "../src/TrancheRedemptionRouter.sol";
import {TrancheMathLib} from "../src/TrancheMathLib.sol";

contract TrancheInvariantHandler is TestBase {
    MockAssetToken public immutable asset;
    TrancheComplianceRegistry public immutable compliance;
    YieldSleeveAllocator public immutable allocator;
    StrategySleeveMock public immutable stSleeveA;
    StrategySleeveMock public immutable stSleeveB;
    StrategySleeveMock public immutable jtSleeveA;
    TrancheFeeCollector public immutable feeCollector;
    TrancheAccountant public immutable accountant;
    TrancheKernel public immutable kernel;
    SeniorTrancheVault public immutable seniorVault;
    JuniorTrancheVault public immutable juniorVault;
    TrancheRedemptionRouter public immutable router;

    address[3] public actors;

    bool public ghostStIlDiluted;
    bool public ghostLltvDepositBreach;
    bool public ghostSyncUnderflowed;
    bool public ghostFrozenEscaped;
    bool public ghostSevereRecoveryHijacked;

    struct HandlerConfig {
        MockAssetToken asset;
        TrancheComplianceRegistry compliance;
        YieldSleeveAllocator allocator;
        StrategySleeveMock stSleeveA;
        StrategySleeveMock stSleeveB;
        StrategySleeveMock jtSleeveA;
        TrancheFeeCollector feeCollector;
        TrancheAccountant accountant;
        TrancheKernel kernel;
        SeniorTrancheVault seniorVault;
        JuniorTrancheVault juniorVault;
        TrancheRedemptionRouter router;
        address a0;
        address a1;
        address a2;
    }

    constructor(HandlerConfig memory cfg) {
        asset = cfg.asset;
        compliance = cfg.compliance;
        allocator = cfg.allocator;
        stSleeveA = cfg.stSleeveA;
        stSleeveB = cfg.stSleeveB;
        jtSleeveA = cfg.jtSleeveA;
        feeCollector = cfg.feeCollector;
        accountant = cfg.accountant;
        kernel = cfg.kernel;
        seniorVault = cfg.seniorVault;
        juniorVault = cfg.juniorVault;
        router = cfg.router;
        actors = [cfg.a0, cfg.a1, cfg.a2];
    }

    function act_depositJunior(uint256 actorSeed, uint256 rawAmt) external {
        address user = actors[actorSeed % 3];
        if (compliance.isFrozen(user)) return;
        uint256 amt = (rawAmt % 50_000e18) + 1e18;
        asset.mint(user, amt);
        vm.startPrank(user);
        asset.approve(address(kernel), amt);
        try kernel.depositJunior(amt, user) {} catch {}
        vm.stopPrank();
    }

    function act_depositSenior(uint256 actorSeed, uint256 rawAmt) external {
        address user = actors[actorSeed % 3];
        if (compliance.isFrozen(user)) return;
        uint256 amt = (rawAmt % 50_000e18) + 1e18;
        asset.mint(user, amt);

        uint256 preStIL = accountant.seniorImpermanentLoss();
        vm.startPrank(user);
        asset.approve(address(kernel), amt);
        try kernel.depositSenior(amt, user) returns (uint256 minted) {
            if (accountant.currentLtvWad() >= accountant.lltvWad()) {
                ghostLltvDepositBreach = true;
            }
            if (preStIL > 0 && minted > 0) {
                try kernel.redeemSenior(minted, user) {
                    if (accountant.seniorImpermanentLoss() < preStIL) {
                        ghostStIlDiluted = true;
                    }
                } catch {}
            }
        } catch {}
        vm.stopPrank();
    }

    function act_redeemSenior(uint256 actorSeed, uint256 rawFrac) external {
        address user = actors[actorSeed % 3];
        uint256 bal = seniorVault.balanceOf(user);
        if (bal == 0 || compliance.isFrozen(user)) return;
        uint256 shares = (rawFrac % bal) + 1;
        vm.prank(user);
        try kernel.redeemSenior(shares, user) {} catch {}
    }

    function act_redeemJunior(uint256 actorSeed, uint256 rawFrac) external {
        address user = actors[actorSeed % 3];
        uint256 bal = juniorVault.balanceOf(user);
        if (bal == 0 || compliance.isFrozen(user)) return;
        uint256 shares = (rawFrac % bal) + 1;
        vm.prank(user);
        try kernel.redeemJunior(shares, user) {} catch {}
    }

    function act_allocateToSleeves(uint256 rawAmt, bool isSenior, bool useSecond) external {
        uint256 idle = isSenior ? allocator.idleSenior() : allocator.idleJunior();
        if (idle < 1e18) return;
        uint256 amt = (rawAmt % idle) + 1;
        uint256 idx = (isSenior && useSecond) ? 1 : 0;
        try allocator.allocateToSleeve(isSenior, idx, amt) {} catch {}
    }

    function act_sleeveYieldAndLoss(uint256 rawYield, uint256 rawLoss, uint256 mode) external {
        uint256 m = mode % 4;
        uint256 y = (rawYield % 10_000e18) + 1e18;
        uint256 l = (rawLoss % 15_000e18) + 1e18;

        if (m == 0) {
            stSleeveA.realizeYield(y);
        } else if (m == 1) {
            jtSleeveA.realizeYield(y);
            if (stSleeveA.collateralAssets() > 0) {
                stSleeveA.realizeCollateralLoss(TrancheMathLib.min(l, stSleeveA.collateralAssets()));
            }
        } else if (m == 2) {
            stSleeveA.accrueDebtLiability(l);
            stSleeveB.realizeYield(y);
        } else {
            if (jtSleeveA.collateralAssets() > 0) {
                jtSleeveA.realizeCollateralLoss(TrancheMathLib.min(l, jtSleeveA.collateralAssets()));
            }
        }

        uint256 stSupplyBefore = seniorVault.totalSupply();
        uint256 stRawBefore = accountant.lastSeniorRawNav();
        uint256 stEffBefore = accountant.seniorEffectiveNav();
        uint256 stRawLive = allocator.poolRawNav(true);

        try kernel.syncAccounting() {
            if (stSupplyBefore > 0 && stRawBefore == 0 && stEffBefore == 0 && stRawLive > 0) {
                if (accountant.seniorEffectiveNav() == 0 && accountant.juniorEffectiveNav() > 0) {
                    ghostSevereRecoveryHijacked = true;
                }
            }
        } catch {
            ghostSyncUnderflowed = true;
        }
    }

    function act_repaySleeveDebt(uint256 rawAmt) external {
        uint256 debt = stSleeveA.debtAssets();
        uint256 idle = allocator.idleSenior();
        if (debt == 0 || idle == 0) return;
        uint256 amt = TrancheMathLib.min((rawAmt % debt) + 1, idle);
        try allocator.repaySleeveDebt(true, 0, amt) {} catch {}
    }

    function act_queueAndFreezeProbe(uint256 actorSeed, uint256 rawShares) external {
        address user = actors[actorSeed % 3];
        address clean = actors[(actorSeed + 1) % 3];
        if (compliance.isFrozen(user) || compliance.isFrozen(clean)) return;
        uint256 bal = seniorVault.balanceOf(user);
        if (bal < 1e18) return;
        uint256 shares = (rawShares % (bal / 2)) + 1;

        vm.startPrank(user);
        seniorVault.approve(address(router), shares);
        uint256 reqId = router.queueRedemption(true, shares, clean);
        vm.stopPrank();

        compliance.setFrozen(user, true);

        uint256 cleanSharesBefore = seniorVault.balanceOf(clean);
        vm.prank(user);
        try router.cancelRedemption(reqId, clean) {
            if (seniorVault.balanceOf(clean) > cleanSharesBefore) {
                ghostFrozenEscaped = true;
            }
        } catch {}

        uint256 cleanAssetsBefore = asset.balanceOf(clean);
        vm.warp(block.timestamp + 1 hours);
        try router.settleEpochQueue(5) {} catch {}
        if (asset.balanceOf(clean) > cleanAssetsBefore) {
            ghostFrozenEscaped = true;
        }

        compliance.setFrozen(user, false);
    }

    function act_warpTime(uint256 rawSeconds) external {
        uint256 dt = (rawSeconds % 10 days) + 1 hours;
        vm.warp(block.timestamp + dt);
        try kernel.syncAccounting() {} catch {
            ghostSyncUnderflowed = true;
        }
    }
}

contract TrancheInvariantTest is TestBase {
    MockAssetToken internal asset;
    TrancheAccessControl internal acl;
    TrancheComplianceRegistry internal compliance;
    YieldSleeveAllocator internal allocator;
    StrategySleeveMock internal stSleeveA;
    StrategySleeveMock internal stSleeveB;
    StrategySleeveMock internal jtSleeveA;
    TrancheFeeCollector internal feeCollector;
    TrancheAccountant internal accountant;
    TrancheKernel internal kernel;
    SeniorTrancheVault internal seniorVault;
    JuniorTrancheVault internal juniorVault;
    TrancheRedemptionRouter internal router;
    TrancheInvariantHandler internal handler;

    address internal alice = address(0xA11CE9);
    address internal bob = address(0xB0B9);
    address internal carol = address(0xCA019);
    address internal feeRecipient = address(0xFEE9);

    function setUp() public {
        asset = new MockAssetToken("USD Reserve", "USDR", 18);
        acl = new TrancheAccessControl(address(this));
        compliance = new TrancheComplianceRegistry(address(acl));
        allocator = new YieldSleeveAllocator(address(asset), address(acl));
        feeCollector = new TrancheFeeCollector(address(acl), feeRecipient);
        accountant = new TrancheAccountant(
            address(acl),
            0.20e18,
            0.85e18,
            0.30e18,
            0.10e18,
            0.10e18,
            0.05e18,
            7 days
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

        stSleeveA = new StrategySleeveMock(address(asset), address(allocator), "ST-A");
        stSleeveB = new StrategySleeveMock(address(asset), address(allocator), "ST-B");
        jtSleeveA = new StrategySleeveMock(address(asset), address(allocator), "JT-A");
        allocator.registerSleeve(true, address(stSleeveA));
        allocator.registerSleeve(true, address(stSleeveB));
        allocator.registerSleeve(false, address(jtSleeveA));

        router = new TrancheRedemptionRouter(
            address(asset),
            address(acl),
            address(compliance),
            address(kernel),
            address(seniorVault),
            address(juniorVault),
            1 hours
        );

        // Seed initial balanced liquidity so stateful fuzzing explores deep multi-step transitions immediately.
        asset.mint(bob, 100_000e18);
        vm.startPrank(bob);
        asset.approve(address(kernel), 100_000e18);
        kernel.depositJunior(50_000e18, bob);
        vm.stopPrank();

        asset.mint(alice, 100_000e18);
        vm.startPrank(alice);
        asset.approve(address(kernel), 100_000e18);
        kernel.depositSenior(100_000e18, alice);
        vm.stopPrank();

        allocator.allocateToSleeve(true, 0, 50_000e18);
        allocator.allocateToSleeve(true, 1, 30_000e18);
        allocator.allocateToSleeve(false, 0, 30_000e18);

        handler = new TrancheInvariantHandler(
            TrancheInvariantHandler.HandlerConfig({
                asset: asset,
                compliance: compliance,
                allocator: allocator,
                stSleeveA: stSleeveA,
                stSleeveB: stSleeveB,
                jtSleeveA: jtSleeveA,
                feeCollector: feeCollector,
                accountant: accountant,
                kernel: kernel,
                seniorVault: seniorVault,
                juniorVault: juniorVault,
                router: router,
                a0: alice,
                a1: bob,
                a2: carol
            })
        );

        acl.grantRole(acl.SLEEVE_MANAGER_ROLE(), address(handler));
        acl.grantRole(acl.COMPLIANCE_ROLE(), address(handler));
    }

    function targetContracts() public view returns (address[] memory targets) {
        targets = new address[](1);
        targets[0] = address(handler);
    }

    /// @notice Single-entrypoint stateful invariant verifying NAV conservation, signed multi-sleeve NAV, solvency, and zero security breaches.
    function invariant_trancheConservationAndAccounting() public view {
        // 1. Strict NAV conservation: effective tranche NAVs must sum to checkpointed raw NAVs.
        assertEq(
            accountant.seniorEffectiveNav() + accountant.juniorEffectiveNav(),
            accountant.lastSeniorRawNav() + accountant.lastJuniorRawNav(),
            "INV_NAV_CONSERVATION"
        );

        // 2. True signed multi-sleeve NAV reconciliation (no per-sleeve zero clipping).
        int256 expectedStSigned = int256(allocator.idleSenior()) +
            stSleeveA.signedNetAssets() +
            stSleeveB.signedNetAssets();
        uint256 expectedStNav = expectedStSigned > 0 ? uint256(expectedStSigned) : 0;
        assertEq(allocator.poolRawNav(true), expectedStNav, "INV_SIGNED_ST_RAW_NAV");

        int256 expectedJtSigned = int256(allocator.idleJunior()) + jtSleeveA.signedNetAssets();
        uint256 expectedJtNav = expectedJtSigned > 0 ? uint256(expectedJtSigned) : 0;
        assertEq(allocator.poolRawNav(false), expectedJtNav, "INV_SIGNED_JT_RAW_NAV");

        // 3. Reported raw NAV must never exceed real withdrawable underlying liquidity.
        assertGe(allocator.poolWithdrawableLiquidity(true), allocator.poolRawNav(true), "INV_ST_LIQ_SOLVENCY");
        assertGe(allocator.poolWithdrawableLiquidity(false), allocator.poolRawNav(false), "INV_JT_LIQ_SOLVENCY");

        // 4. Fixed-term state consistency.
        if (accountant.marketState() == TrancheAccountant.MarketState.FIXED_TERM) {
            assertGt(accountant.fixedTermDuration(), 0, "INV_FIXED_TERM_DURATION");
            assertGt(accountant.juniorCoverageImpermanentLoss(), 0, "INV_FIXED_TERM_HAS_COV_IL");
        }

        // 5. No security invariants violated during randomized multi-actor sequences.
        assertFalse(handler.ghostStIlDiluted(), "INV_ST_IL_DILUTED");
        assertFalse(handler.ghostLltvDepositBreach(), "INV_LLTV_DEPOSIT_BREACH");
        assertFalse(handler.ghostSyncUnderflowed(), "INV_SYNC_UNDERFLOW_BRICK");
        assertFalse(handler.ghostFrozenEscaped(), "INV_FROZEN_ESCAPED");
        assertFalse(handler.ghostSevereRecoveryHijacked(), "INV_RECOVERY_HIJACKED");
    }
}
