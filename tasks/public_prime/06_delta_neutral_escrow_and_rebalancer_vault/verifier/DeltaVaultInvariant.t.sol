// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MockUnderlyingToken} from "../src/MockUnderlyingToken.sol";
import {MockRewardToken} from "../src/MockRewardToken.sol";
import {YieldProviderMock} from "../src/YieldProviderMock.sol";
import {PortfolioMarginVenueMock} from "../src/PortfolioMarginVenueMock.sol";
import {ReserveVerificationNodeMock} from "../src/ReserveVerificationNodeMock.sol";
import {VaultAccessControl} from "../src/VaultAccessControl.sol";
import {EscrowedRewardVault} from "../src/EscrowedRewardVault.sol";
import {PortfolioMarginAccountant} from "../src/PortfolioMarginAccountant.sol";
import {MultiProviderRebalancer} from "../src/MultiProviderRebalancer.sol";
import {VaultFeeController} from "../src/VaultFeeController.sol";
import {DeltaNeutralVault} from "../src/DeltaNeutralVault.sol";
import {VaultMathLib} from "../src/VaultMathLib.sol";

contract DeltaVaultInvariantHandler is TestBase {
    struct HandlerConfig {
        MockUnderlyingToken asset;
        MockRewardToken rewardToken;
        VaultAccessControl acl;
        EscrowedRewardVault escrowVault;
        PortfolioMarginAccountant pmAccountant;
        MultiProviderRebalancer rebalancer;
        DeltaNeutralVault vault;
        YieldProviderMock providerA;
        YieldProviderMock providerB;
        PortfolioMarginVenueMock pmVenue;
        ReserveVerificationNodeMock verifyNode;
        address a0;
        address a1;
        address a2;
    }

    MockUnderlyingToken public immutable asset;
    MockRewardToken public immutable rewardToken;
    VaultAccessControl public immutable acl;
    EscrowedRewardVault public immutable escrowVault;
    PortfolioMarginAccountant public immutable pmAccountant;
    MultiProviderRebalancer public immutable rebalancer;
    DeltaNeutralVault public immutable vault;
    YieldProviderMock public immutable providerA;
    YieldProviderMock public immutable providerB;
    PortfolioMarginVenueMock public immutable pmVenue;
    ReserveVerificationNodeMock public immutable verifyNode;

    address[3] public actors;

    uint256 public ghostPeakHwm;
    bool public ghostTransferBypassedForfeit;
    bool public ghostTreasuryMissedRedHalt;
    bool public ghostPhantomYieldSettled;
    bool public ghostUpwardSpikeAllowed;

    constructor(HandlerConfig memory cfg) {
        asset = cfg.asset;
        rewardToken = cfg.rewardToken;
        acl = cfg.acl;
        escrowVault = cfg.escrowVault;
        pmAccountant = cfg.pmAccountant;
        rebalancer = cfg.rebalancer;
        vault = cfg.vault;
        providerA = cfg.providerA;
        providerB = cfg.providerB;
        pmVenue = cfg.pmVenue;
        verifyNode = cfg.verifyNode;
        actors = [cfg.a0, cfg.a1, cfg.a2];
        ghostPeakHwm = vault.feeController().highWaterMarkWad();
    }

    function act_deposit(uint256 actorSeed, uint256 rawAmt) external {
        address user = actors[actorSeed % 3];
        uint256 amt = (rawAmt % 50_000e18) + 1e18;
        asset.mint(user, amt);
        vm.startPrank(user);
        asset.approve(address(vault), amt);
        try vault.deposit(amt, user) {
            _trackHwm();
        } catch {}
        vm.stopPrank();
    }

    function act_redeem(uint256 actorSeed, uint256 rawFrac) external {
        address user = actors[actorSeed % 3];
        uint256 bal = vault.balanceOf(user);
        if (bal == 0) return;
        uint256 shares = (rawFrac % bal) + 1;
        vm.prank(user);
        try vault.redeem(shares, user) {
            _trackHwm();
        } catch {}
    }

    function act_grantAndTransferProbe(uint256 actorSeed, uint256 rawAmt) external {
        address from = actors[actorSeed % 3];
        address to = actors[(actorSeed + 1) % 3];
        uint256 bal = vault.balanceOf(from);
        if (bal < 2e18) return;

        uint256 rewardAmt = (rawAmt % 5_000e18) + 100e18;
        rewardToken.mint(address(this), rewardAmt);
        rewardToken.approve(address(escrowVault), rewardAmt);
        escrowVault.grantEscrowedReward(from, rewardAmt, 30 days);

        uint256 unvestedBefore = escrowVault.unvestedOf(from);
        vm.prank(from);
        try vault.transfer(to, bal) returns (bool ok) {
            if (ok && unvestedBefore > 0 && escrowVault.unvestedOf(from) > 0) {
                ghostTransferBypassedForfeit = true;
            }
        } catch {}
    }

    function act_deployAndProviderEvents(uint256 rawAmt, uint256 mode) external {
        uint256 m = mode % 5;
        if (m == 0) {
            uint256 idle = vault.trackedOnChainAssets();
            if (idle < 1e18) return;
            uint256 amt = (rawAmt % idle) + 1;
            try vault.deployToRebalancer(rawAmt % 2, amt) {} catch {}
        } else if (m == 1) {
            uint256 y = (rawAmt % 10_000e18) + 1e18;
            if (rawAmt % 2 == 0) providerA.simulateYield(y);
            else providerB.simulateYield(y);
        } else if (m == 2) {
            uint256 loss = (rawAmt % 5_000e18) + 1e18;
            providerA.simulateBadDebt(loss);
        } else if (m == 3) {
            uint256 avail = providerA.asset().balanceOf(address(providerA));
            providerA.setBorrowedLiquidity(avail > 0 ? rawAmt % avail : 0);
            providerA.setRevertOnWithdraw((rawAmt % 3) == 0);
        } else {
            providerA.setBorrowedLiquidity(0);
            providerA.setRevertOnWithdraw(false);
        }
    }

    function act_portfolioMarginAndYieldProbe(uint256 rawSupplied, uint256 rawBorrowed, uint256 rawYield) external {
        uint256 sup = rawSupplied % 40_000e18;
        uint256 bor = rawBorrowed % 60_000e18;
        pmVenue.setMarginState(address(vault), sup, bor);

        uint256 proposed = (rawYield % 10_000e18) + 1e18;
        asset.mint(address(this), proposed);
        asset.approve(address(vault), proposed);

        int256 trueBacking = int256(
            vault.trackedOnChainAssets() +
                vault.offChainAssets() +
                vault.hedgingReserve() +
                vault.l1DeployedAssets() +
                providerA.getRecoverableBalance(address(rebalancer)) +
                providerB.getRecoverableBalance(address(rebalancer))
        ) + (int256(sup) - int256(bor));
        int256 trueSurplus = trueBacking - int256(vault.totalSupply() + vault.pendingObligations());

        try vault.settleAndDistributeYield(proposed) {
            if (trueSurplus < int256(proposed)) {
                ghostPhantomYieldSettled = true;
            }
            _trackHwm();
        } catch {}
    }

    function act_treasuryAndStrategistProbe(uint256 rawAmt, uint256 mode) external {
        uint256 m = mode % 3;
        if (m == 0) {
            uint256 maxCap = (vault.trackedOnChainAssets() * 500) / 10_000;
            if (maxCap == 0) return;
            uint256 amt = (rawAmt % maxCap) + 1;
            try vault.captureTreasuryFee(amt) {
                if (vault.totalSupply() > 0 && vault.collateralRatioBps() < vault.CRITICAL_CR_BPS() && !vault.redHaltActive()) {
                    ghostTreasuryMissedRedHalt = true;
                }
            } catch {}
        } else if (m == 1) {
            uint256 cur = vault.l1DeployedAssets();
            uint256 next = cur == 0 ? 10_000e18 : cur + (cur / 2) + 1e18; // +50% spike > 10% bound
            try vault.updateL1DeployedAssets(next) {
                if (cur > 0 && !VaultMathLib.withinChangeBps(cur, next, vault.maxReserveChangeBps())) {
                    ghostUpwardSpikeAllowed = true;
                }
            } catch {}
        } else {
            verifyNode.setOffline((rawAmt % 2) == 0);
            if (!verifyNode.offline()) {
                uint256 expected = _trueTotalAssets();
                verifyNode.setAttestedBacking(expected);
            }
        }
    }

    function act_warpAndReplaceFeeController(uint256 rawSeconds, bool replaceCtrl) external {
        uint256 dt = (rawSeconds % 15 days) + 1 hours;
        vm.warp(block.timestamp + dt);
        if (replaceCtrl) {
            VaultFeeController oldCtrl = vault.feeController();
            VaultFeeController nextCtrl = new VaultFeeController(
                address(acl),
                oldCtrl.feeRecipient(),
                oldCtrl.managementFeeBps(),
                oldCtrl.performanceFeeBps()
            );
            try vault.setFeeController(address(nextCtrl)) {
                _trackHwm();
            } catch {}
        }
    }

    function _trackHwm() internal {
        uint256 curHwm = vault.feeController().highWaterMarkWad();
        if (curHwm > ghostPeakHwm) {
            ghostPeakHwm = curHwm;
        }
    }

    function _trueTotalAssets() internal view returns (uint256) {
        (uint256 sup, uint256 bor, ) = pmVenue.getMarginState(address(vault));
        int256 net = int256(
            vault.trackedOnChainAssets() +
                vault.offChainAssets() +
                vault.hedgingReserve() +
                vault.l1DeployedAssets() +
                providerA.getRecoverableBalance(address(rebalancer)) +
                providerB.getRecoverableBalance(address(rebalancer))
        ) + (int256(sup) - int256(bor));
        return net > 0 ? uint256(net) : 0;
    }
}

contract DeltaVaultInvariantTest is TestBase {
    MockUnderlyingToken internal asset;
    MockRewardToken internal rewardToken;
    VaultAccessControl internal acl;
    EscrowedRewardVault internal escrowVault;
    PortfolioMarginAccountant internal pmAccountant;
    MultiProviderRebalancer internal rebalancer;
    VaultFeeController internal feeController;
    DeltaNeutralVault internal vault;

    YieldProviderMock internal providerA;
    YieldProviderMock internal providerB;
    PortfolioMarginVenueMock internal pmVenue;
    ReserveVerificationNodeMock internal verifyNode;
    DeltaVaultInvariantHandler internal handler;

    address internal alice = address(0xA11CE7);
    address internal bob = address(0xB0B7);
    address internal carol = address(0xCA017);
    address internal treasury = address(0x7007);
    address internal feeRecipient = address(0xFEE7);

    function setUp() public {
        asset = new MockUnderlyingToken("USD Reserve", "USDR", 18);
        rewardToken = new MockRewardToken("Escrowed Protocol Reward", "esRWD");
        acl = new VaultAccessControl(address(this));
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
            1_000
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
        verifyNode.setOffline(true);
        vault.setVerificationNode(address(verifyNode));

        // Seed initial balanced liquidity across idle and both providers.
        asset.mint(alice, 100_000e18);
        vm.startPrank(alice);
        asset.approve(address(vault), 100_000e18);
        vault.deposit(100_000e18, alice);
        vm.stopPrank();
        vault.deployToRebalancer(0, 40_000e18);
        vault.deployToRebalancer(1, 40_000e18);
        vault.updateOffChainAssets(10_000e18);

        handler = new DeltaVaultInvariantHandler(
            DeltaVaultInvariantHandler.HandlerConfig({
                asset: asset,
                rewardToken: rewardToken,
                acl: acl,
                escrowVault: escrowVault,
                pmAccountant: pmAccountant,
                rebalancer: rebalancer,
                vault: vault,
                providerA: providerA,
                providerB: providerB,
                pmVenue: pmVenue,
                verifyNode: verifyNode,
                a0: alice,
                a1: bob,
                a2: carol
            })
        );

        acl.grantRole(acl.ADMIN_ROLE(), address(handler));
        acl.grantRole(acl.STRATEGIST_ROLE(), address(handler));
        acl.grantRole(acl.REBALANCER_ROLE(), address(handler));
        acl.grantRole(acl.TREASURY_ROLE(), address(handler));
        acl.grantRole(acl.DISTRIBUTOR_ROLE(), address(handler));
    }

    function targetContracts() public view returns (address[] memory targets) {
        targets = new address[](1);
        targets[0] = address(handler);
    }

    /// @notice Single-entrypoint stateful invariant verifying signed PM backing, recoverable provider NAV, offline fallback, HWM monotonicity, and forfeiture/circuit-breaker integrity.
    function invariant_deltaVaultSolvencyEscrowAndRebalancerIntegrity() public view {
        // 1. Portfolio-margin accountant must match exact signed net (supplied - borrowed).
        (uint256 sup, uint256 bor, ) = pmVenue.getMarginState(address(vault));
        assertEq(
            pmAccountant.totalPortfolioMarginBackingSigned(),
            int256(sup) - int256(bor),
            "INV_PM_SIGNED_BACKING"
        );

        // 2. Rebalancer totalAssets must match exact recoverable balances (excluding lostAssets).
        uint256 expectedReb = providerA.getRecoverableBalance(address(rebalancer)) +
            providerB.getRecoverableBalance(address(rebalancer));
        assertEq(rebalancer.totalRebalancerAssets(), expectedReb, "INV_REBALANCER_RECOVERABLE_NAV");

        // 3. When verification node is offline, vault.totalAssets() must preserve all buckets + signed PM net.
        if (verifyNode.offline()) {
            int256 expectedSigned = int256(
                vault.trackedOnChainAssets() +
                    vault.offChainAssets() +
                    vault.hedgingReserve() +
                    vault.l1DeployedAssets() +
                    expectedReb
            ) + (int256(sup) - int256(bor));
            uint256 expectedTotal = expectedSigned > 0 ? uint256(expectedSigned) : 0;
            assertEq(vault.totalAssets(), expectedTotal, "INV_OFFLINE_FALLBACK_NAV");
        }

        // 4. Vault idle token custody must always cover trackedOnChainAssets.
        assertGe(asset.balanceOf(address(vault)), vault.trackedOnChainAssets(), "INV_IDLE_CUSTODY");

        // 5. High-water mark must never decrease across controller replacements.
        assertGe(vault.feeController().highWaterMarkWad(), handler.ghostPeakHwm(), "INV_HWM_MONOTONIC");

        // 6. Security ghost flags must never trip.
        assertFalse(handler.ghostTransferBypassedForfeit(), "INV_TRANSFER_FORFEIT_BYPASS");
        assertFalse(handler.ghostTreasuryMissedRedHalt(), "INV_TREASURY_MISSED_RED_HALT");
        assertFalse(handler.ghostPhantomYieldSettled(), "INV_PHANTOM_YIELD");
        assertFalse(handler.ghostUpwardSpikeAllowed(), "INV_UPWARD_SPIKE");
    }
}
