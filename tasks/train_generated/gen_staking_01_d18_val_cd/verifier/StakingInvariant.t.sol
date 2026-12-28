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

contract StakingInvariantHandler {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 internal constant UNIT = 1000000000000000000;

    MockERC20 public stakeToken;
    LiquidStakingVault public vault;
    ValidatorSetRegistry public registry;
    address[] public actors;

    constructor(MockERC20 stakeToken_, LiquidStakingVault vault_, ValidatorSetRegistry registry_) {
        stakeToken = stakeToken_;
        vault = vault_;
        registry = registry_;
        actors.push(address(0xA11CE));
        actors.push(address(0xB0B));
        actors.push(address(0xCA11));
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }

    function actStake(uint256 actorSeed, uint256 rawAmt, uint256 vidSeed) external {
        address user = _actor(actorSeed);
        uint256 amt = (rawAmt % (400 * UNIT)) + (10 * UNIT);
        if (stakeToken.balanceOf(user) < amt) return;
        uint256 vid = vidSeed % 4;
        vm.startPrank(user);
        stakeToken.approve(address(vault), amt);
        try vault.stake(vid, amt, user) {} catch {}
        vm.stopPrank();
    }

    function actRequestUnstake(uint256 actorSeed, uint256 pct) external {
        address user = _actor(actorSeed);
        uint256 bal = vault.stakedBalance(user);
        if (bal == 0) return;
        uint256 amt = (bal * ((pct % 50) + 10)) / 100;
        if (amt == 0) return;
        vm.prank(user);
        try vault.requestUnstake(0, amt) {} catch {}
    }

    function actProcessAndSettle(uint256 vidSeed) external {
        uint256 vid = (vidSeed % 3) + 1;
        try vault.processBatchUnstake(vid) {} catch {}
        vm.warp(block.timestamp + 1814400 + 1);
        try vault.settleMaturedUnstake(vid) {} catch {}
    }

    function actClaimRewards(uint256 actorSeed) external {
        address user = _actor(actorSeed);
        vm.prank(user);
        try vault.claimRewards(user) {} catch {}
    }
}

contract StakingInvariantTest is TestBase {
    uint256 internal constant UNIT = 1000000000000000000;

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
    StakingInvariantHandler internal handler;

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
        registry.setStakingVault(address(vault));
        distributor.setStakingVault(address(vault));
        registry.addValidator(1, address(0x101), 500);
        registry.addValidator(2, address(0x102), 500);
        registry.addValidator(3, address(0x103), 500);
        distributor.addRewardToken(address(rewardToken));

        handler = new StakingInvariantHandler(stakeToken, vault, registry);
        ac.grantRole(ac.KEEPER_ROLE(), address(handler));

        stakeToken.mint(address(0xA11CE), 50_000 * UNIT);
        stakeToken.mint(address(0xB0B), 50_000 * UNIT);
        stakeToken.mint(address(0xCA11), 50_000 * UNIT);
        targetContract(address(handler));
    }

    function invariant_stakingCustodyAndAccounting() public view {
        uint256 sumStaked = vault.stakedBalance(address(0xA11CE))
            + vault.stakedBalance(address(0xB0B))
            + vault.stakedBalance(address(0xCA11));
        assertEq(sumStaked, vault.totalStaked(), "staked balance conservation");
        assertGe(stakeToken.balanceOf(address(vault)), vault.readyUnbondLiquidity(), "ready liquidity backed");
        assertGe(stakeToken.balanceOf(address(vesting)), vesting.totalEscrowed(), "vesting custody backed");
        uint256 sumVal = registry.getValidator(1).delegatedAssets
            + registry.getValidator(2).delegatedAssets
            + registry.getValidator(3).delegatedAssets;
        assertEq(sumVal, registry.totalDelegatedAcrossValidators(), "validator sum conservation");
    }
}
