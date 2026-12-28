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
import "../src/StakingDelegationRouter.sol";
import "../src/StakingTelemetryLens.sol";

contract StakingProtocolTest is TestBase {
    uint256 internal constant UNIT = 1000000000000000000;
    address internal constant ALICE = address(0xA11CE);
    address internal constant BOB = address(0xB0B);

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
    StakingDelegationRouter internal router;
    StakingTelemetryLens internal lens;

    function setUp() public {
        vm.warp(1_700_000_000);
        stakeToken = new MockERC20("Stake Token", "STK", 18);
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
        router = new StakingDelegationRouter(address(stakeToken), address(vault));
        lens = new StakingTelemetryLens(address(vault), address(registry), address(distributor), address(vesting));

        registry.setStakingVault(address(vault));
        distributor.setStakingVault(address(vault));
        registry.addValidator(1, address(0x101), 500);
        registry.addValidator(2, address(0x102), 500);
        registry.addValidator(3, address(0x103), 500);
        distributor.addRewardToken(address(rewardToken));

        stakeToken.mint(ALICE, 10_000 * UNIT);
        stakeToken.mint(BOB, 10_000 * UNIT);
        rewardToken.mint(address(this), 100_000e18);
    }

    function test_smokeStakeUnbondAndClaim() public {
        vm.startPrank(ALICE);
        stakeToken.approve(address(router), 1_000 * UNIT);
        uint256 vid = router.stakeOnBehalf(0, 1_000 * UNIT, ALICE);
        vm.stopPrank();

        rewardToken.approve(address(distributor), 1_000e18);
        distributor.notifyRewardAmount(address(rewardToken), 1_000e18, 10 days, vault.totalStaked());
        vm.warp(block.timestamp + 5 days);

        vm.prank(ALICE);
        uint256 rPaid = vault.claimRewards(ALICE);
        assertGt(rPaid, 400e18, "rewards paid");

        vm.prank(ALICE);
        uint256 tid = vault.requestUnstake(vid, 400 * UNIT);
        vault.processBatchUnstake(vid);
        vm.warp(block.timestamp + 1814400 + 1);
        vault.settleMaturedUnstake(vid);
        vm.prank(ALICE);
        uint256 outAmt = vault.claimWithdrawalTicket(tid, ALICE);
        assertEq(outAmt, 400 * UNIT, "unbond claimed");
    }

    function test_smokeVestingAndLens() public {
        stakeToken.mint(address(this), 1_000 * UNIT);
        stakeToken.approve(address(vesting), 1_000 * UNIT);
        vesting.createGrant(BOB, 1_000 * UNIT, 100 * UNIT, 100 days);
        vm.warp(block.timestamp + 50 days);
        vm.prank(BOB);
        uint256 claimed = vesting.claimVested(BOB);
        assertGt(claimed, 500 * UNIT, "vested claimed");
        assertEq(lens.getOverview().validatorCount, 3, "lens validators");
    }
}
