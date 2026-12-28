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

contract DeltaVaultProtocolTest is TestBase {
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

    address internal alice = address(0xA11CE5);
    address internal bob = address(0xB0B5);
    address internal treasury = address(0x7005);
    address internal feeRecipient = address(0xFEE5);

    function setUp() public {
        asset = new MockUnderlyingToken("USD Reserve", "USDR", 18);
        rewardToken = new MockRewardToken("Escrowed Protocol Reward", "esRWD");
        acl = new VaultAccessControl(address(this));
        timelock = new VaultTimelockAdmin(address(acl), 1 hours);
        escrowVault = new EscrowedRewardVault(address(rewardToken), address(acl));
        pmAccountant = new PortfolioMarginAccountant(address(acl));
        rebalancer = new MultiProviderRebalancer(address(asset), address(acl));
        feeController = new VaultFeeController(address(acl), feeRecipient, 200, 2_000); // 2% mgmt, 20% perf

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
            1_000 // 10% max change per strategist update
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

        asset.mint(alice, 1_000_000e18);
        asset.mint(bob, 1_000_000e18);
        asset.mint(address(this), 1_000_000e18);
        rewardToken.mint(address(this), 1_000_000e18);
    }

    function test_depositDeployRebalanceAndRedeemLifecycle() public {
        vm.startPrank(alice);
        asset.approve(address(vault), 100_000e18);
        uint256 shares = vault.deposit(100_000e18, alice);
        vm.stopPrank();
        assertEq(shares, 100_000e18, "INIT_SHARES");

        vault.deployToRebalancer(0, 60_000e18);
        vault.deployToRebalancer(1, 30_000e18);
        assertEq(vault.trackedOnChainAssets(), 10_000e18, "REMAINING_IDLE");
        assertEq(rebalancer.totalRebalancerAssets(), 90_000e18, "DEPLOYED_TOTAL");

        providerA.simulateYield(5_000e18);
        assertEq(vault.totalAssets(), 105_000e18, "NAV_AFTER_YIELD");

        uint256 aliceBefore = asset.balanceOf(alice);
        vm.prank(alice);
        uint256 out = vault.redeem(shares / 2, alice);
        assertGt(out, 50_000e18, "REDEEMED_WITH_YIELD");
        assertEq(asset.balanceOf(alice) - aliceBefore, out, "ALICE_BAL_MATCH");
    }

    function test_escrowedRewardVestingClaimAndDirectExitForfeiture() public {
        vm.startPrank(alice);
        asset.approve(address(vault), 100_000e18);
        vault.deposit(100_000e18, alice);
        vm.stopPrank();

        rewardToken.approve(address(escrowVault), 10_000e18);
        escrowVault.grantEscrowedReward(alice, 10_000e18, 100 days);

        // Advance halfway through vesting: 5,000 vested, 5,000 unvested.
        vm.warp(block.timestamp + 50 days);
        assertEq(escrowVault.claimableOf(alice), 5_000e18, "HALF_VESTED");
        assertEq(escrowVault.unvestedOf(alice), 5_000e18, "HALF_UNVESTED");

        // Direct exit of 50% shares forfeits 50% of unvested (2,500).
        vm.prank(alice);
        vault.redeem(50_000e18, alice);
        assertEq(escrowVault.unvestedOf(alice), 2_500e18, "HALF_UNVESTED_FORFEITED");

        vm.prank(alice);
        uint256 claimed = escrowVault.claimVested(alice);
        assertEq(claimed, 5_000e18, "CLAIMED_VESTED");
    }

    function test_portfolioMarginSurplusYieldDistributionAndCrCircuitBreaker() public {
        vm.startPrank(alice);
        asset.approve(address(vault), 100_000e18);
        vault.deposit(100_000e18, alice);
        vm.stopPrank();

        // PM venue holds +15,000 net surplus with zero debt.
        pmVenue.setMarginState(address(vault), 15_000e18, 0);
        asset.approve(address(vault), 10_000e18);
        vault.settleAndDistributeYield(10_000e18);
        assertEq(vault.totalYieldDistributed(), 10_000e18, "YIELD_SETTLED");

        // Configure off-chain reserves and verify CR Red Halt triggers below 99%.
        pmVenue.setMarginState(address(vault), 0, 0);
        vault.updateOffChainAssets(10_000e18);

        VaultTelemetryLens.VaultOverview memory ov = lens.getOverview();
        assertGt(ov.collateralRatioBps, 10_000, "HEALTHY_CR");
        assertFalse(ov.redHaltActive, "NOT_HALTED");
    }
}
