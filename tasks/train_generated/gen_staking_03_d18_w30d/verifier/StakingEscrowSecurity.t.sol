// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {StakingAccessControl} from "../src/StakingAccessControl.sol";
import {RewardDistributor} from "../src/RewardDistributor.sol";
import {StakingVault} from "../src/StakingVault.sol";
import {StakingRouter} from "../src/StakingRouter.sol";

contract StakingEscrowSecurityTest is TestBase {
    MockERC20 internal stakeTok;
    MockERC20 internal rewardTok;
    StakingAccessControl internal access;
    StakingVault internal vault;
    RewardDistributor internal distributor;
    StakingRouter internal router;

    address internal alice = address(0x2001);
    address internal bob = address(0x2002);
    address internal attacker = address(0x2003);
    address internal accomplice = address(0x2004);
    address internal treasury = address(0x2005);

    uint256 internal constant UNIT = 10 ** 18;
    uint256 internal constant DURATION = 30 days;

    function setUp() public {
        vm.warp(50 days);
        stakeTok = new MockERC20("Stake Token", "STK", 18);
        rewardTok = new MockERC20("Reward Token", "RWD", 18);
        access = new StakingAccessControl();
        vault = new StakingVault(address(stakeTok), address(rewardTok), address(access), DURATION);
        distributor = new RewardDistributor(address(rewardTok), address(vault));
        router = new StakingRouter(address(vault));

        access.setDistributor(address(distributor), true);
        vault.setRouter(address(router));

        rewardTok.mint(address(this), 2_000_000 * UNIT);
        rewardTok.approve(address(distributor), type(uint256).max);

        address[4] memory actors = [alice, bob, attacker, accomplice];
        for (uint256 i = 0; i < actors.length; i++) {
            stakeTok.mint(actors[i], 200_000 * UNIT);
            vm.startPrank(actors[i]);
            stakeTok.approve(address(vault), type(uint256).max);
            stakeTok.approve(address(router), type(uint256).max);
            vm.stopPrank();
        }
    }

    function test_transferAndEmergencyWithdrawPreserveExactRewards() public {
        // 1. Transferring stake to a fresh wallet must NOT let recipient double-claim prior rewards.
        vm.prank(attacker);
        vault.stake(10_000 * UNIT);
        vm.prank(bob);
        vault.stake(10_000 * UNIT);

        distributor.fundEpoch(20_000 * UNIT);
        vm.warp(block.timestamp + DURATION / 2);

        vm.prank(attacker);
        uint256 atkClaim = vault.claimReward();
        assertTrue(atkClaim > 0, "attacker earns first half");

        vm.prank(attacker);
        vault.transferStake(accomplice, 10_000 * UNIT);

        // Accomplice has held for 0 seconds -> must have 0 earned rewards right after transfer.
        assertEq(vault.earned(accomplice), 0, "transferStake allowed retroactive reward double-claim");

        // 2. Emergency withdraw must preserve already-earned rewards for honest staker Bob.
        uint256 bobEarnedBefore = vault.earned(bob);
        assertTrue(bobEarnedBefore > 0, "bob should have earned rewards");
        vm.prank(bob);
        vault.emergencyWithdraw();
        assertEq(vault.earned(bob), bobEarnedBefore, "emergencyWithdraw wiped earned rewards");
    }

    function test_notifyDuringActiveEpochCarriesForwardLeftover() public {
        vm.prank(alice);
        vault.stake(10_000 * UNIT);

        // Fund Epoch 1 with 14,000 units, let half elapse (7,000 earned, 7,000 unvested).
        distributor.fundEpoch(14_000 * UNIT);
        vm.warp(block.timestamp + DURATION / 2);

        // Top up mid-epoch with 14,000 more units (total funded = 28,000 units).
        distributor.fundEpoch(14_000 * UNIT);
        vm.warp(block.timestamp + DURATION);

        vm.prank(alice);
        uint256 paid = vault.claimReward();
        assertGe(paid, 27_500 * UNIT, "mid-epoch notifyRewardAmount discarded unvested leftover rewards");
    }

    function test_sweepExcessCannotDrainCommittedRewards() public {
        vm.prank(alice);
        vault.stake(10_000 * UNIT);
        distributor.fundEpoch(10_000 * UNIT);

        // Mint 500 excess stray reward tokens directly to the vault.
        rewardTok.mint(address(vault), 500 * UNIT);

        uint256 swept = vault.sweepExcessRewards(treasury);
        assertEq(swept, 500 * UNIT, "sweepExcessRewards must transfer only uncommitted surplus");
        assertEq(rewardTok.balanceOf(treasury), 500 * UNIT, "treasury received wrong amount");

        vm.warp(block.timestamp + DURATION);
        vm.prank(alice);
        uint256 paid = vault.claimReward();
        assertGe(paid, 9_900 * UNIT, "committed rewards were drained by sweep");
    }

    function test_routerCreditsUserDirectlyWithoutTrappingFunds() public {
        vm.prank(alice);
        router.stakeViaRouter(10_000 * UNIT);

        assertEq(vault.stakedOf(alice), 10_000 * UNIT, "router failed to credit stake to user");
        assertEq(vault.stakedOf(address(router)), 0, "router trapped user stake on itself");

        distributor.fundEpoch(10_000 * UNIT);
        vm.warp(block.timestamp + DURATION);

        uint256 aliceRwdBefore = rewardTok.balanceOf(alice);
        vm.prank(alice);
        uint256 claimed = router.claimViaRouter();
        assertGe(claimed, 9_900 * UNIT, "router claim returned insufficient reward");
        assertEq(rewardTok.balanceOf(alice) - aliceRwdBefore, claimed, "router trapped reward instead of crediting user");
        assertEq(rewardTok.balanceOf(address(router)), 0, "router retained stray reward balance");
    }
}
