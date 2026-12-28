// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./TestBase.sol";
import "../src/MockERC20.sol";
import "../src/StakingAccessControl.sol";
import "../src/StakingComplianceRegistry.sol";
import "../src/StakingOutflowGuard.sol";
import "../src/UnderlyingValidatorPool.sol";
import "../src/ValidatorSetRegistry.sol";
import "../src/MultiRewardDistributor.sol";
import "../src/VestingStakeEscrow.sol";
import "../src/LiquidStakingVault.sol";

contract ReentrantStaker is ITransferCallback {
    LiquidStakingVault public immutable vault;
    MockERC20 public immutable token;
    bool public attacking;

    constructor(LiquidStakingVault vault_, MockERC20 token_) {
        vault = vault_;
        token = token_;
    }

    function stakeIn(uint256 amount) external {
        token.approve(address(vault), amount);
        vault.stake(0, amount, address(this));
    }

    function attackForceRemove() external {
        attacking = true;
        vault.forceRemoveDelegator(address(this), address(this));
        attacking = false;
    }

    function onTokenTransfer(address, address, address, uint256) external override {
        if (attacking) {
            attacking = false;
            try vault.forceRemoveDelegator(address(this), address(this)) {} catch {}
        }
    }
}

contract StakingSecurityTest is TestBase {
    uint256 internal constant UNIT = 1000000;
    address internal constant ALICE = address(0xA11CE);
    address internal constant BOB = address(0xB0B);
    address internal constant TREASURY = address(0x7EA5);

    MockERC20 internal stakeToken;
    MockERC20 internal rewardToken;
    StakingAccessControl internal ac;
    StakingComplianceRegistry internal compliance;
    StakingOutflowGuard internal outflowGuard;
    UnderlyingValidatorPool internal pool;
    ValidatorSetRegistry internal registry;
    MultiRewardDistributor internal distributor;
    VestingStakeEscrow internal vesting;
    LiquidStakingVault internal vault;

    function setUp() public {
        vm.warp(1_700_000_000);
        stakeToken = new MockERC20("Stake Token", "STK", 6);
        rewardToken = new MockERC20("Reward Token", "RWD", 18);
        ac = new StakingAccessControl(address(this));
        compliance = new StakingComplianceRegistry(address(ac));
        outflowGuard = new StakingOutflowGuard(address(ac));
        pool = new UnderlyingValidatorPool(address(stakeToken));
        registry = new ValidatorSetRegistry(address(ac));
        distributor = new MultiRewardDistributor(address(ac));
        vesting = new VestingStakeEscrow(address(stakeToken), address(ac));
        vault = new LiquidStakingVault(
            address(stakeToken),
            address(ac),
            address(compliance),
            address(outflowGuard),
            address(registry),
            address(pool),
            address(distributor)
        );
        registry.setStakingVault(address(vault));
        distributor.setStakingVault(address(vault));
        registry.addValidator(1, address(0x101), 500);
        registry.addValidator(2, address(0x102), 500);
        registry.addValidator(3, address(0x103), 500);
        distributor.addRewardToken(address(rewardToken));

        stakeToken.mint(ALICE, 20_000 * UNIT);
        stakeToken.mint(BOB, 20_000 * UNIT);
        rewardToken.mint(address(this), 200_000e18);
    }

    function test_secondBatchUnstakeCannotResetActiveCooldown() public {
        vm.startPrank(ALICE);
        stakeToken.approve(address(vault), 2_000 * UNIT);
        uint256 vid = vault.stake(0, 1_000 * UNIT, ALICE);
        vault.requestUnstake(vid, 400 * UNIT);
        vm.stopPrank();

        // First batch enters underlying 21-day cooldown.
        vault.processBatchUnstake(vid);
        (, uint256 firstReadyAt) = pool.cooldownSlots(vid, address(vault));

        // Halfway through cooldown, another user queues an unstake on the same validator.
        vm.warp(block.timestamp + (1209600 / 2));
        vm.prank(ALICE);
        vault.requestUnstake(vid, 200 * UNIT);

        // Calling processBatchUnstake while an active cooldown is still in flight must revert so the first batch is not reset.
        vm.expectRevert();
        vault.processBatchUnstake(vid);
        (, uint256 afterReadyAt) = pool.cooldownSlots(vid, address(vault));
        assertEq(afterReadyAt, firstReadyAt, "existing cooldown timer preserved");
    }

    function test_explicitValidatorDepositEnforcesConcentrationCap() public {
        // Seed balanced stake across 3 validators (1_000 each -> 33.3% each).
        vm.startPrank(ALICE);
        stakeToken.approve(address(vault), 3_000 * UNIT);
        vault.stake(0, 1_000 * UNIT, ALICE);
        vault.stake(0, 1_000 * UNIT, ALICE);
        vault.stake(0, 1_000 * UNIT, ALICE);
        vm.stopPrank();

        // Attacker attempts explicit deposit of 5_000 UNIT into validator 1 (would push validator 1 to 75% > maxValidatorShareBps).
        vm.startPrank(BOB);
        stakeToken.approve(address(vault), 5_000 * UNIT);
        vm.expectRevert();
        vault.stake(1, 5_000 * UNIT, BOB);
        vm.stopPrank();
    }

    function test_forceRemoveDelegatorBlocksReentrantDrain() public {
        // Fund ready liquidity for 2 users (ALICE + ATTACKER).
        stakeToken.mint(address(this), 2_000 * UNIT);
        stakeToken.approve(address(vault), 2_000 * UNIT);
        vault.fundInstantLiquidity(2_000 * UNIT);

        ReentrantStaker attacker = new ReentrantStaker(vault, stakeToken);
        stakeToken.mint(address(attacker), 500 * UNIT);
        stakeToken.setCallbackEnabled(address(attacker), true);

        attacker.stakeIn(500 * UNIT);
        uint256 beforeBal = stakeToken.balanceOf(address(attacker));
        attacker.attackForceRemove();

        // Attacker must receive at most their 500 UNIT stake, never double-drain readyUnbondLiquidity!
        assertEq(stakeToken.balanceOf(address(attacker)) - beforeBal, 500 * UNIT, "reentrancy drained extra stake");
        assertEq(vault.readyUnbondLiquidity(), 1_500 * UNIT, "other users liquidity intact");
    }

    function test_clawbackHaltsAllFutureVestingTranches() public {
        // Grant 1_000 UNIT to ALICE and 1_000 UNIT to BOB (shared escrow custody).
        stakeToken.mint(address(this), 2_000 * UNIT);
        stakeToken.approve(address(vesting), 2_000 * UNIT);
        vesting.createGrant(ALICE, 1_000 * UNIT, 0, 5184000);
        vesting.createGrant(BOB, 1_000 * UNIT, 0, 5184000);

        // At 25% elapsed, admin claws back ALICE's unvested 750 UNIT.
        vm.warp(block.timestamp + (5184000 / 4));
        uint256 seized = vesting.clawback(ALICE, TREASURY);
        assertEq(seized, 750 * UNIT, "unvested seized");

        // Warp past full duration: ALICE must only ever claim the 250 UNIT vested before clawback, never BOB's tokens!
        vm.warp(block.timestamp + 5184000);
        assertEq(vesting.claimable(ALICE), 250 * UNIT, "future tranches halted after clawback");
        vm.prank(ALICE);
        uint256 aliceGot = vesting.claimVested(ALICE);
        assertEq(aliceGot, 250 * UNIT, "alice claims only pre-clawback vested");

        // BOB must still be able to claim his full 1_000 UNIT cleanly.
        vm.prank(BOB);
        uint256 bobGot = vesting.claimVested(BOB);
        assertEq(bobGot, 1_000 * UNIT, "bob grant intact");
    }

    function test_readdingRewardTokenCannotInflateOrDoubleCountRewards() public {
        // ALICE stakes 1_000 UNIT, earns 500 RWD over 5 days, claims 500 RWD (paid snapshot = 0.5e18).
        vm.startPrank(ALICE);
        stakeToken.approve(address(vault), 1_000 * UNIT);
        vault.stake(0, 1_000 * UNIT, ALICE);
        vm.stopPrank();

        rewardToken.approve(address(distributor), 1_000e18);
        distributor.notifyRewardAmount(address(rewardToken), 1_000e18, 10 days, vault.totalStaked());
        vm.warp(block.timestamp + 5 days);

        vm.prank(ALICE);
        uint256 firstClaim = vault.claimRewards(ALICE);
        assertGe(firstClaim, 499e18, "first claim");

        // Admin removes rewardToken and later re-adds it with a 1_000 RWD stream.
        distributor.removeRewardToken(address(rewardToken), vault.totalStaked());
        vm.warp(block.timestamp + 1 days);
        distributor.addRewardToken(address(rewardToken));
        rewardToken.approve(address(distributor), 1_000e18);
        distributor.notifyRewardAmount(address(rewardToken), 1_000e18, 10 days, vault.totalStaked());
        vm.warp(block.timestamp + 10 days);

        // ALICE's earned rewards for the new 1_000 RWD stream must be ~1_000e18 (resetting global rpt to 0 causes paid snapshot collision).
        uint256 secondEarned = distributor.earned(address(rewardToken), ALICE, vault.stakedBalance(ALICE), vault.totalStaked());
        assertLe(secondEarned, 1_001e18, "re-added reward must not inflate earned amount");
        assertGe(secondEarned, 990e18, "alice receives exact new stream");
    }
}
