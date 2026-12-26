// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {StakingAccessControl} from "../src/StakingAccessControl.sol";
import {LockupEscrow} from "../src/LockupEscrow.sol";
import {RewardDistributor} from "../src/RewardDistributor.sol";
import {StakingVault} from "../src/StakingVault.sol";
import {StakingRouter} from "../src/StakingRouter.sol";

contract StakingEscrowTest is TestBase {
    MockERC20 internal stakeTok;
    MockERC20 internal rewardTok;
    StakingAccessControl internal access;
    LockupEscrow internal escrow;
    StakingVault internal vault;
    RewardDistributor internal distributor;
    StakingRouter internal router;

    address internal alice = address(0x1001);
    uint256 internal constant UNIT = 10 ** 18;
    uint256 internal constant DURATION = 14 days;

    function setUp() public {
        vm.warp(50 days);
        stakeTok = new MockERC20("Stake Token", "STK", 18);
        rewardTok = new MockERC20("Reward Token", "RWD", 18);
        access = new StakingAccessControl();
        escrow = new LockupEscrow(1500);
        vault = new StakingVault(address(stakeTok), address(rewardTok), address(access), DURATION);
        distributor = new RewardDistributor(address(rewardTok), address(vault));
        router = new StakingRouter(address(vault));

        access.setDistributor(address(distributor), true);
        vault.setRouter(address(router));

        stakeTok.mint(alice, 100_000 * UNIT);
        rewardTok.mint(address(this), 500_000 * UNIT);
        rewardTok.approve(address(distributor), type(uint256).max);

        vm.prank(alice);
        stakeTok.approve(address(vault), type(uint256).max);
    }

    function test_basicStakeEarnAndClaimFullEpoch() public {
        vm.prank(alice);
        vault.stake(10_000 * UNIT);

        uint256 rewardAmt = 7_000 * UNIT;
        distributor.fundEpoch(rewardAmt);

        vm.warp(block.timestamp + DURATION);
        uint256 balBefore = rewardTok.balanceOf(alice);
        vm.prank(alice);
        uint256 paid = vault.claimReward();

        assertGe(paid, (rewardAmt * 99) / 100, "alice should earn full epoch reward");
        assertEq(rewardTok.balanceOf(alice) - balBefore, paid, "reward transfer mismatch");
    }

    function test_withdrawReturnsStakedPrincipal() public {
        vm.startPrank(alice);
        vault.stake(5_000 * UNIT);
        vault.withdraw(2_000 * UNIT);
        assertEq(vault.stakedOf(alice), 3_000 * UNIT, "remaining stake mismatch");
        vm.stopPrank();
    }

    function test_lockupEscrowPenaltyExpiresAfterDuration() public {
        escrow.registerLock(alice, 3 days);
        assertTrue(escrow.computePenalty(alice, 1_000 * UNIT) > 0, "expected active lock penalty");
        vm.warp(block.timestamp + 3 days);
        assertEq(escrow.computePenalty(alice, 1_000 * UNIT), 0, "penalty should expire");
    }
}
