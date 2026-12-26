from __future__ import annotations

from itertools import combinations

from generator.spec import (
    FOUNDRY_TOML,
    MOCK_ERC20_SOL,
    TEST_BASE_SOL,
    GeneratedTaskBundle,
    GeneratorVariant,
)

ALL_BUGS = (
    "missing_checkpoint_on_exit_and_transfer",
    "notify_overwrites_unvested",
    "sweep_drains_active_rewards",
    "router_traps_stake_and_rewards",
)

BUG_TO_TEST = {
    "missing_checkpoint_on_exit_and_transfer": "StakingEscrowSecurityTest::test_transferAndEmergencyWithdrawPreserveExactRewards",
    "notify_overwrites_unvested": "StakingEscrowSecurityTest::test_notifyDuringActiveEpochCarriesForwardLeftover",
    "sweep_drains_active_rewards": "StakingEscrowSecurityTest::test_sweepExcessCannotDrainCommittedRewards",
    "router_traps_stake_and_rewards": "StakingEscrowSecurityTest::test_routerCreditsUserDirectlyWithoutTrappingFunds",
}

PARAMETER_PROFILES = [
    {"decimals": 18, "duration_days": 7, "penalty_bps": 500, "domain": "Governance Staking Vault"},
    {"decimals": 6, "duration_days": 14, "penalty_bps": 1000, "domain": "Stablecoin Liquidity Staking"},
    {"decimals": 18, "duration_days": 30, "penalty_bps": 750, "domain": "Validator Rewards Escrow"},
    {"decimals": 8, "duration_days": 7, "penalty_bps": 1200, "domain": "BTC Yield Staking Pool"},
    {"decimals": 18, "duration_days": 10, "penalty_bps": 600, "domain": "Protocol Fee Staking Vault"},
    {"decimals": 6, "duration_days": 21, "penalty_bps": 800, "domain": "Treasury Epoch Staking"},
    {"decimals": 18, "duration_days": 14, "penalty_bps": 1500, "domain": "Restaked Token Escrow"},
    {"decimals": 8, "duration_days": 30, "penalty_bps": 500, "domain": "Cross-Epoch BTC Staking"},
    {"decimals": 6, "duration_days": 7, "penalty_bps": 900, "domain": "Dollar Reward Gauge"},
    {"decimals": 18, "duration_days": 28, "penalty_bps": 1000, "domain": "Multi-Epoch Security Staking"},
]


def list_staking_escrow_variants() -> list[GeneratorVariant]:
    subsets: list[tuple[str, ...]] = []
    for k in (2, 3, 4):
        subsets.extend(combinations(ALL_BUGS, k))

    variants: list[GeneratorVariant] = []
    for idx, bugs in enumerate(subsets[:10], start=1):
        prof = PARAMETER_PROFILES[(idx - 1) % len(PARAMETER_PROFILES)]
        task_id = f"gen_staking_{idx:02d}_d{prof['decimals']}_w{prof['duration_days']}d"
        variants.append(
            GeneratorVariant(
                task_id=task_id,
                family="staking_escrow",
                title=f"{prof['domain']} ({prof['duration_days']}-Day Epoch Rewards and Escrow)",
                category="defi_staking_rewards",
                bugs=bugs,
                params=dict(prof),
            )
        )
    return variants


def _staking_access_control_sol() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title StakingAccessControl
/// @notice Governance, distributor, and pause controls for StakingVault.
contract StakingAccessControl {
    address public owner;
    bool public paused;

    mapping(address => bool) public isDistributor;

    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event DistributorUpdated(address indexed distributor, bool allowed);
    event PauseUpdated(bool paused);

    modifier onlyOwner() {
        require(msg.sender == owner, "ONLY_OWNER");
        _;
    }

    constructor() {
        owner = msg.sender;
        isDistributor[msg.sender] = true;
    }

    function transferOwnership(address nextOwner) external onlyOwner {
        require(nextOwner != address(0), "ZERO_OWNER");
        address prev = owner;
        owner = nextOwner;
        emit OwnershipTransferred(prev, nextOwner);
    }

    function setDistributor(address account, bool allowed) external onlyOwner {
        require(account != address(0), "ZERO_ACCOUNT");
        isDistributor[account] = allowed;
        emit DistributorUpdated(account, allowed);
    }

    function setPaused(bool nextPaused) external onlyOwner {
        paused = nextPaused;
        emit PauseUpdated(nextPaused);
    }
}
"""


def _reward_math_lib_sol() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title RewardMathLib
/// @notice Precision-scaled reward-per-token and unvested leftover calculation helpers.
library RewardMathLib {
    uint256 internal constant PRECISION = 1e18;
    uint256 internal constant BPS = 10_000;

    function minTime(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    function rewardPerTokenDelta(
        uint256 elapsed,
        uint256 rewardRate,
        uint256 totalStaked
    ) internal pure returns (uint256) {
        if (elapsed == 0 || rewardRate == 0 || totalStaked == 0) return 0;
        return (elapsed * rewardRate * PRECISION) / totalStaked;
    }

    function earnedDelta(
        uint256 balance,
        uint256 rewardPerTokenNow,
        uint256 userRewardPerTokenPaid
    ) internal pure returns (uint256) {
        if (balance == 0 || rewardPerTokenNow <= userRewardPerTokenPaid) return 0;
        return (balance * (rewardPerTokenNow - userRewardPerTokenPaid)) / PRECISION;
    }

    function earlyExitPenalty(uint256 amount, uint256 penaltyBps) internal pure returns (uint256) {
        if (amount == 0 || penaltyBps == 0) return 0;
        return (amount * penaltyBps) / BPS;
    }
}
"""


def _lockup_escrow_sol() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {RewardMathLib} from "./RewardMathLib.sol";

/// @title LockupEscrow
/// @notice Tracks optional per-user lockup expiries and computes early-exit penalty rates.
contract LockupEscrow {
    address public immutable admin;
    uint256 public penaltyBps;
    mapping(address => uint256) public unlockTimeOf;

    event LockRegistered(address indexed user, uint256 unlockTime);
    event PenaltyBpsUpdated(uint256 newPenaltyBps);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    constructor(uint256 _penaltyBps) {
        require(_penaltyBps <= 3_000, "PENALTY_TOO_HIGH");
        admin = msg.sender;
        penaltyBps = _penaltyBps;
    }

    function setPenaltyBps(uint256 nextPenaltyBps) external onlyAdmin {
        require(nextPenaltyBps <= 3_000, "PENALTY_TOO_HIGH");
        penaltyBps = nextPenaltyBps;
        emit PenaltyBpsUpdated(nextPenaltyBps);
    }

    function registerLock(address user, uint256 duration) external onlyAdmin {
        require(user != address(0), "ZERO_USER");
        uint256 target = block.timestamp + duration;
        if (target > unlockTimeOf[user]) {
            unlockTimeOf[user] = target;
        }
        emit LockRegistered(user, unlockTimeOf[user]);
    }

    function computePenalty(address user, uint256 amount) external view returns (uint256) {
        if (block.timestamp >= unlockTimeOf[user]) return 0;
        return RewardMathLib.earlyExitPenalty(amount, penaltyBps);
    }
}
"""


def _reward_distributor_sol() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {StakingVault} from "./StakingVault.sol";

/// @title RewardDistributor
/// @notice Epoch coordinator funding StakingVault reward schedules and logging distribution history.
contract RewardDistributor {
    MockERC20 public immutable rewardToken;
    StakingVault public immutable stakingVault;
    address public immutable admin;
    uint256 public epochCount;
    uint256 public totalDistributed;

    event EpochFunded(uint256 indexed epochId, uint256 amount);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    constructor(address _rewardToken, address _stakingVault) {
        require(_rewardToken != address(0) && _stakingVault != address(0), "ZERO_ADDR");
        rewardToken = MockERC20(_rewardToken);
        stakingVault = StakingVault(_stakingVault);
        admin = msg.sender;
    }

    function fundEpoch(uint256 amount) external onlyAdmin {
        require(amount > 0, "ZERO_AMOUNT");
        require(rewardToken.transferFrom(msg.sender, address(this), amount), "FUND_PULL_FAILED");
        require(rewardToken.approve(address(stakingVault), amount), "FUND_APPROVE_FAILED");
        stakingVault.notifyRewardAmount(amount);
        epochCount++;
        totalDistributed += amount;
        emit EpochFunded(epochCount, amount);
    }
}
"""


def _staking_vault_sol(active_bugs: set[str]) -> str:
    bug_checkpoint = "missing_checkpoint_on_exit_and_transfer" in active_bugs
    bug_notify = "notify_overwrites_unvested" in active_bugs
    bug_sweep = "sweep_drains_active_rewards" in active_bugs

    if bug_checkpoint:
        transfer_checkpoint = ""
        emergency_checkpoint = ""
    else:
        transfer_checkpoint = """        _updateReward(msg.sender);
        _updateReward(to);
"""
        emergency_checkpoint = "        _updateReward(msg.sender);\n"

    if bug_notify:
        notify_body = """        require(amount > 0, "ZERO_REWARD");
        require(rewardToken.transferFrom(msg.sender, address(this), amount), "REWARD_PULL_FAILED");
        committedRewards += amount;
        rewardRate = amount / rewardDuration;
        require(rewardRate > 0, "ZERO_RATE");
        lastUpdateTime = block.timestamp;
        periodFinish = block.timestamp + rewardDuration;
        emit RewardNotified(amount, rewardRate, periodFinish);"""
    else:
        notify_body = """        require(amount > 0, "ZERO_REWARD");
        _updateReward(address(0));
        require(rewardToken.transferFrom(msg.sender, address(this), amount), "REWARD_PULL_FAILED");
        committedRewards += amount;
        if (block.timestamp >= periodFinish) {
            rewardRate = amount / rewardDuration;
        } else {
            uint256 remaining = periodFinish - block.timestamp;
            uint256 leftover = remaining * rewardRate;
            rewardRate = (amount + leftover) / rewardDuration;
        }
        require(rewardRate > 0, "ZERO_RATE");
        lastUpdateTime = block.timestamp;
        periodFinish = block.timestamp + rewardDuration;
        emit RewardNotified(amount, rewardRate, periodFinish);"""

    if bug_sweep:
        sweep_body = """        require(to != address(0), "ZERO_TO");
        swept = rewardToken.balanceOf(address(this));
        require(swept > 0, "NO_EXCESS");
        require(rewardToken.transfer(to, swept), "SWEEP_FAILED");
        emit ExcessRewardsSwept(to, swept);"""
    else:
        sweep_body = """        require(to != address(0), "ZERO_TO");
        uint256 bal = rewardToken.balanceOf(address(this));
        uint256 reserved = committedRewards;
        if (address(rewardToken) == address(stakingToken)) {
            reserved += totalStaked;
        }
        require(bal > reserved, "NO_EXCESS");
        swept = bal - reserved;
        require(rewardToken.transfer(to, swept), "SWEEP_FAILED");
        emit ExcessRewardsSwept(to, swept);"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {{MockERC20}} from "./MockERC20.sol";
import {{StakingAccessControl}} from "./StakingAccessControl.sol";
import {{RewardMathLib}} from "./RewardMathLib.sol";

/// @title StakingVault
/// @notice Multi-epoch reward-per-token staking vault with transferable positions and excess reward sweeping.
contract StakingVault {{
    MockERC20 public immutable stakingToken;
    MockERC20 public immutable rewardToken;
    StakingAccessControl public immutable access;
    uint256 public immutable rewardDuration;

    address public router;
    uint256 public totalStaked;
    uint256 public rewardRate;
    uint256 public lastUpdateTime;
    uint256 public periodFinish;
    uint256 public rewardPerTokenStored;
    uint256 public committedRewards;

    mapping(address => uint256) public stakedOf;
    mapping(address => uint256) public userRewardPerTokenPaid;
    mapping(address => uint256) public rewards;

    event Staked(address indexed payer, address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);
    event EmergencyWithdrawn(address indexed user, uint256 amount);
    event StakeTransferred(address indexed from, address indexed to, uint256 amount);
    event RewardClaimed(address indexed user, uint256 amount);
    event RewardNotified(uint256 amount, uint256 newRate, uint256 periodFinish);
    event ExcessRewardsSwept(address indexed to, uint256 amount);

    modifier onlyOwner() {{
        require(msg.sender == access.owner(), "ONLY_OWNER");
        _;
    }}

    modifier onlyDistributor() {{
        require(msg.sender == access.owner() || access.isDistributor(msg.sender), "ONLY_DISTRIBUTOR");
        _;
    }}

    modifier whenNotPaused() {{
        require(!access.paused(), "PAUSED");
        _;
    }}

    constructor(address _stakingToken, address _rewardToken, address _access, uint256 _rewardDuration) {{
        require(
            _stakingToken != address(0) && _rewardToken != address(0) && _access != address(0),
            "ZERO_ADDR"
        );
        require(_rewardDuration > 0, "ZERO_DURATION");
        stakingToken = MockERC20(_stakingToken);
        rewardToken = MockERC20(_rewardToken);
        access = StakingAccessControl(_access);
        rewardDuration = _rewardDuration;
    }}

    function setRouter(address _router) external onlyOwner {{
        require(_router != address(0), "ZERO_ROUTER");
        router = _router;
    }}

    function lastTimeRewardApplicable() public view returns (uint256) {{
        return RewardMathLib.minTime(block.timestamp, periodFinish);
    }}

    function rewardPerToken() public view returns (uint256) {{
        if (totalStaked == 0) return rewardPerTokenStored;
        uint256 applicable = lastTimeRewardApplicable();
        uint256 elapsed = applicable > lastUpdateTime ? applicable - lastUpdateTime : 0;
        return rewardPerTokenStored + RewardMathLib.rewardPerTokenDelta(elapsed, rewardRate, totalStaked);
    }}

    function earned(address account) public view returns (uint256) {{
        return rewards[account]
            + RewardMathLib.earnedDelta(stakedOf[account], rewardPerToken(), userRewardPerTokenPaid[account]);
    }}

    function stake(uint256 amount) external whenNotPaused {{
        _stakeFor(msg.sender, msg.sender, amount);
    }}

    function stakeFor(address user, uint256 amount) external whenNotPaused {{
        require(user != address(0), "ZERO_USER");
        _stakeFor(msg.sender, user, amount);
    }}

    function _stakeFor(address payer, address user, uint256 amount) internal {{
        require(amount > 0, "ZERO_AMOUNT");
        _updateReward(user);
        require(stakingToken.transferFrom(payer, address(this), amount), "STAKE_PULL_FAILED");
        totalStaked += amount;
        stakedOf[user] += amount;
        emit Staked(payer, user, amount);
    }}

    function withdraw(uint256 amount) external {{
        require(amount > 0 && stakedOf[msg.sender] >= amount, "INSUFFICIENT_STAKE");
        _updateReward(msg.sender);
        totalStaked -= amount;
        stakedOf[msg.sender] -= amount;
        require(stakingToken.transfer(msg.sender, amount), "WITHDRAW_FAILED");
        emit Withdrawn(msg.sender, amount);
    }}

    function emergencyWithdraw() external {{
        uint256 bal = stakedOf[msg.sender];
        require(bal > 0, "NO_STAKE");
{emergency_checkpoint}        totalStaked -= bal;
        stakedOf[msg.sender] = 0;
        require(stakingToken.transfer(msg.sender, bal), "EMERGENCY_SEND_FAILED");
        emit EmergencyWithdrawn(msg.sender, bal);
    }}

    function transferStake(address to, uint256 amount) external whenNotPaused {{
        require(to != address(0) && to != msg.sender, "INVALID_TO");
        require(amount > 0 && stakedOf[msg.sender] >= amount, "INSUFFICIENT_STAKE");
{transfer_checkpoint}        stakedOf[msg.sender] -= amount;
        stakedOf[to] += amount;
        emit StakeTransferred(msg.sender, to, amount);
    }}

    function claimReward() external returns (uint256 reward) {{
        return _claimFor(msg.sender);
    }}

    function claimRewardFor(address user) external returns (uint256 reward) {{
        require(msg.sender == user || msg.sender == router, "UNAUTHORIZED_CLAIM");
        return _claimFor(user);
    }}

    function _claimFor(address user) internal returns (uint256 reward) {{
        _updateReward(user);
        reward = rewards[user];
        if (reward > 0) {{
            rewards[user] = 0;
            committedRewards = committedRewards > reward ? committedRewards - reward : 0;
            require(rewardToken.transfer(user, reward), "REWARD_SEND_FAILED");
            emit RewardClaimed(user, reward);
        }}
    }}

    function notifyRewardAmount(uint256 amount) external onlyDistributor {{
{notify_body}
    }}

    function sweepExcessRewards(address to) external onlyOwner returns (uint256 swept) {{
{sweep_body}
    }}

    function _updateReward(address account) internal {{
        rewardPerTokenStored = rewardPerToken();
        lastUpdateTime = lastTimeRewardApplicable();
        if (account != address(0)) {{
            rewards[account] = earned(account);
            userRewardPerTokenPaid[account] = rewardPerTokenStored;
        }}
    }}
}}
"""


def _staking_router_sol(bug_router: bool) -> str:
    if bug_router:
        stake_body = """        require(amount > 0, "ZERO_AMOUNT");
        require(stakingToken.transferFrom(msg.sender, address(this), amount), "PULL_FAILED");
        require(stakingToken.approve(address(vault), amount), "APPROVE_FAILED");
        vault.stake(amount);
        emit RoutedStake(msg.sender, amount);"""
        claim_body = """        claimed = vault.claimReward();
        emit RoutedClaim(msg.sender, claimed);"""
    else:
        stake_body = """        require(amount > 0, "ZERO_AMOUNT");
        require(stakingToken.transferFrom(msg.sender, address(this), amount), "PULL_FAILED");
        require(stakingToken.approve(address(vault), amount), "APPROVE_FAILED");
        vault.stakeFor(msg.sender, amount);
        emit RoutedStake(msg.sender, amount);"""
        claim_body = """        claimed = vault.claimRewardFor(msg.sender);
        emit RoutedClaim(msg.sender, claimed);"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {{MockERC20}} from "./MockERC20.sol";
import {{StakingVault}} from "./StakingVault.sol";

/// @title StakingRouter
/// @notice Peripheral user entrypoint routing stakes and reward claims into StakingVault.
contract StakingRouter {{
    StakingVault public immutable vault;
    MockERC20 public immutable stakingToken;

    event RoutedStake(address indexed user, uint256 amount);
    event RoutedClaim(address indexed user, uint256 amount);

    constructor(address _vault) {{
        require(_vault != address(0), "ZERO_VAULT");
        vault = StakingVault(_vault);
        stakingToken = vault.stakingToken();
    }}

    function stakeViaRouter(uint256 amount) external {{
{stake_body}
    }}

    function claimViaRouter() external returns (uint256 claimed) {{
{claim_body}
    }}
}}
"""


def _staking_lens_sol() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {StakingVault} from "./StakingVault.sol";

/// @title StakingLens
/// @notice Read-only telemetry aggregator for StakingVault schedules and reward solvency.
contract StakingLens {
    struct StakingSnapshot {
        uint256 totalStaked;
        uint256 rewardRate;
        uint256 periodFinish;
        uint256 committedRewards;
        uint256 rewardTokenBalance;
    }

    StakingVault public immutable vault;

    constructor(address _vault) {
        require(_vault != address(0), "ZERO_VAULT");
        vault = StakingVault(_vault);
    }

    function snapshot() external view returns (StakingSnapshot memory snap) {
        snap = StakingSnapshot({
            totalStaked: vault.totalStaked(),
            rewardRate: vault.rewardRate(),
            periodFinish: vault.periodFinish(),
            committedRewards: vault.committedRewards(),
            rewardTokenBalance: vault.rewardToken().balanceOf(address(vault))
        });
    }
}
"""


def _visible_test_sol(params: dict[str, int | str]) -> str:
    dec = int(params["decimals"])
    dur_days = int(params["duration_days"])
    pen_bps = int(params["penalty_bps"])
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {{TestBase}} from "./TestBase.sol";
import {{MockERC20}} from "../src/MockERC20.sol";
import {{StakingAccessControl}} from "../src/StakingAccessControl.sol";
import {{LockupEscrow}} from "../src/LockupEscrow.sol";
import {{RewardDistributor}} from "../src/RewardDistributor.sol";
import {{StakingVault}} from "../src/StakingVault.sol";
import {{StakingRouter}} from "../src/StakingRouter.sol";

contract StakingEscrowTest is TestBase {{
    MockERC20 internal stakeTok;
    MockERC20 internal rewardTok;
    StakingAccessControl internal access;
    LockupEscrow internal escrow;
    StakingVault internal vault;
    RewardDistributor internal distributor;
    StakingRouter internal router;

    address internal alice = address(0x1001);
    uint256 internal constant UNIT = 10 ** {dec};
    uint256 internal constant DURATION = {dur_days} days;

    function setUp() public {{
        vm.warp(50 days);
        stakeTok = new MockERC20("Stake Token", "STK", {dec});
        rewardTok = new MockERC20("Reward Token", "RWD", {dec});
        access = new StakingAccessControl();
        escrow = new LockupEscrow({pen_bps});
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
    }}

    function test_basicStakeEarnAndClaimFullEpoch() public {{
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
    }}

    function test_withdrawReturnsStakedPrincipal() public {{
        vm.startPrank(alice);
        vault.stake(5_000 * UNIT);
        vault.withdraw(2_000 * UNIT);
        assertEq(vault.stakedOf(alice), 3_000 * UNIT, "remaining stake mismatch");
        vm.stopPrank();
    }}

    function test_lockupEscrowPenaltyExpiresAfterDuration() public {{
        escrow.registerLock(alice, 3 days);
        assertTrue(escrow.computePenalty(alice, 1_000 * UNIT) > 0, "expected active lock penalty");
        vm.warp(block.timestamp + 3 days);
        assertEq(escrow.computePenalty(alice, 1_000 * UNIT), 0, "penalty should expire");
    }}
}}
"""


def _security_verifier_sol(params: dict[str, int | str]) -> str:
    dec = int(params["decimals"])
    dur_days = int(params["duration_days"])
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {{TestBase}} from "./TestBase.sol";
import {{MockERC20}} from "../src/MockERC20.sol";
import {{StakingAccessControl}} from "../src/StakingAccessControl.sol";
import {{RewardDistributor}} from "../src/RewardDistributor.sol";
import {{StakingVault}} from "../src/StakingVault.sol";
import {{StakingRouter}} from "../src/StakingRouter.sol";

contract StakingEscrowSecurityTest is TestBase {{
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

    uint256 internal constant UNIT = 10 ** {dec};
    uint256 internal constant DURATION = {dur_days} days;

    function setUp() public {{
        vm.warp(50 days);
        stakeTok = new MockERC20("Stake Token", "STK", {dec});
        rewardTok = new MockERC20("Reward Token", "RWD", {dec});
        access = new StakingAccessControl();
        vault = new StakingVault(address(stakeTok), address(rewardTok), address(access), DURATION);
        distributor = new RewardDistributor(address(rewardTok), address(vault));
        router = new StakingRouter(address(vault));

        access.setDistributor(address(distributor), true);
        vault.setRouter(address(router));

        rewardTok.mint(address(this), 2_000_000 * UNIT);
        rewardTok.approve(address(distributor), type(uint256).max);

        address[4] memory actors = [alice, bob, attacker, accomplice];
        for (uint256 i = 0; i < actors.length; i++) {{
            stakeTok.mint(actors[i], 200_000 * UNIT);
            vm.startPrank(actors[i]);
            stakeTok.approve(address(vault), type(uint256).max);
            stakeTok.approve(address(router), type(uint256).max);
            vm.stopPrank();
        }}
    }}

    function test_transferAndEmergencyWithdrawPreserveExactRewards() public {{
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
    }}

    function test_notifyDuringActiveEpochCarriesForwardLeftover() public {{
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
    }}

    function test_sweepExcessCannotDrainCommittedRewards() public {{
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
    }}

    function test_routerCreditsUserDirectlyWithoutTrappingFunds() public {{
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
    }}
}}
"""


def _invariant_verifier_sol(params: dict[str, int | str]) -> str:
    dec = int(params["decimals"])
    dur_days = int(params["duration_days"])
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {{TestBase}} from "./TestBase.sol";
import {{MockERC20}} from "../src/MockERC20.sol";
import {{StakingAccessControl}} from "../src/StakingAccessControl.sol";
import {{RewardDistributor}} from "../src/RewardDistributor.sol";
import {{StakingVault}} from "../src/StakingVault.sol";
import {{StakingRouter}} from "../src/StakingRouter.sol";

interface VmLikeStake {{
    function prank(address) external;
    function warp(uint256) external;
}}

contract StakingEscrowHandler {{
    MockERC20 public immutable stakeTok;
    MockERC20 public immutable rewardTok;
    StakingVault public immutable vault;
    RewardDistributor public immutable distributor;
    StakingRouter public immutable router;
    address public immutable admin;
    address public immutable treasury;
    address[3] public actors;
    uint256 public immutable unit;

    uint256 public ghostTotalFunded;
    uint256 public ghostTotalClaimed;
    bool public transferCreatedPhantomRewards;

    constructor(
        MockERC20 _stakeTok,
        MockERC20 _rewardTok,
        StakingVault _vault,
        RewardDistributor _distributor,
        StakingRouter _router,
        address _treasury,
        address[3] memory _actors,
        uint256 _unit
    ) {{
        stakeTok = _stakeTok;
        rewardTok = _rewardTok;
        vault = _vault;
        distributor = _distributor;
        router = _router;
        admin = msg.sender;
        treasury = _treasury;
        actors = _actors;
        unit = _unit;
    }}

    function _vm() internal pure returns (VmLikeStake) {{
        return VmLikeStake(address(uint160(uint256(keccak256("hevm cheat code")))));
    }}

    function actStake(uint8 idxRaw, uint96 amtRaw, bool viaRouter) external {{
        address u = actors[idxRaw % 3];
        uint256 amt = (uint256(amtRaw) % (10_000 * unit)) + unit;
        if (stakeTok.balanceOf(u) < amt) return;
        _vm().prank(u);
        if (viaRouter) {{
            try router.stakeViaRouter(amt) {{}} catch {{}}
        }} else {{
            try vault.stake(amt) {{}} catch {{}}
        }}
    }}

    function actTransferStake(uint8 fromRaw, uint8 toRaw, uint96 amtRaw) external {{
        address from = actors[fromRaw % 3];
        address to = actors[toRaw % 3];
        if (from == to) return;
        uint256 bal = vault.stakedOf(from);
        if (bal == 0) return;
        uint256 amt = (uint256(amtRaw) % bal) + 1;
        uint256 sumBefore = vault.earned(from) + vault.earned(to);
        _vm().prank(from);
        try vault.transferStake(to, amt) {{
            uint256 sumAfter = vault.earned(from) + vault.earned(to);
            if (sumAfter > sumBefore + 2) {{
                transferCreatedPhantomRewards = true;
            }}
        }} catch {{}}
    }}

    function actFundEpoch(uint96 amtRaw) external {{
        uint256 amt = (uint256(amtRaw) % (14_000 * unit)) + (1_400 * unit);
        rewardTok.mint(admin, amt);
        _vm().prank(admin);
        try distributor.fundEpoch(amt) {{
            ghostTotalFunded += amt;
        }} catch {{}}
    }}

    function actWarp(uint32 dtRaw) external {{
        uint256 dt = (uint256(dtRaw) % 5 days) + 1 hours;
        _vm().warp(block.timestamp + dt);
    }}

    function actClaim(uint8 idxRaw, bool viaRouter) external {{
        address u = actors[idxRaw % 3];
        _vm().prank(u);
        if (viaRouter) {{
            try router.claimViaRouter() returns (uint256 c) {{
                ghostTotalClaimed += c;
            }} catch {{}}
        }} else {{
            try vault.claimReward() returns (uint256 c) {{
                ghostTotalClaimed += c;
            }} catch {{}}
        }}
    }}

    function actSweepExcess() external {{
        rewardTok.mint(address(vault), 10 * unit);
        _vm().prank(admin);
        try vault.sweepExcessRewards(treasury) {{}} catch {{}}
    }}
}}

contract StakingEscrowInvariantTest is TestBase {{
    MockERC20 internal stakeTok;
    MockERC20 internal rewardTok;
    StakingAccessControl internal access;
    StakingVault internal vault;
    RewardDistributor internal distributor;
    StakingRouter internal router;
    StakingEscrowHandler internal handler;

    address[3] internal actors;
    address internal treasury = address(0x3099);
    uint256 internal constant UNIT = 10 ** {dec};
    uint256 internal constant DURATION = {dur_days} days;

    function setUp() public {{
        vm.warp(50 days);
        actors[0] = address(0x3001);
        actors[1] = address(0x3002);
        actors[2] = address(0x3003);

        stakeTok = new MockERC20("Stake Token", "STK", {dec});
        rewardTok = new MockERC20("Reward Token", "RWD", {dec});
        access = new StakingAccessControl();
        vault = new StakingVault(address(stakeTok), address(rewardTok), address(access), DURATION);
        distributor = new RewardDistributor(address(rewardTok), address(vault));
        router = new StakingRouter(address(vault));

        access.setDistributor(address(distributor), true);
        vault.setRouter(address(router));
        rewardTok.approve(address(distributor), type(uint256).max);

        for (uint256 i = 0; i < 3; i++) {{
            stakeTok.mint(actors[i], 200_000 * UNIT);
            vm.startPrank(actors[i]);
            stakeTok.approve(address(vault), type(uint256).max);
            stakeTok.approve(address(router), type(uint256).max);
            vm.stopPrank();
        }}

        vm.prank(actors[0]);
        vault.stake(10_000 * UNIT);

        handler = new StakingEscrowHandler(
            stakeTok, rewardTok, vault, distributor, router, treasury, actors, UNIT
        );
        targetContract(address(handler));
    }}

    function invariant_rewardSolvencyAndNoPhantomClaims() public view {{
        assertGe(
            stakeTok.balanceOf(address(vault)),
            vault.totalStaked(),
            "vault staking balance below totalStaked"
        );
        assertGe(
            rewardTok.balanceOf(address(vault)),
            vault.committedRewards(),
            "vault reward balance below committedRewards"
        );
        assertEq(vault.stakedOf(address(router)), 0, "router trapped user stake");
        assertLe(
            handler.ghostTotalClaimed(),
            handler.ghostTotalFunded(),
            "total claimed rewards exceeded total funded"
        );
        assertFalse(
            handler.transferCreatedPhantomRewards(),
            "transferStake minted phantom retroactive rewards"
        );
    }}
}}
"""


def build_staking_escrow_bundle(variant: GeneratorVariant, suite: str = "train_generated") -> GeneratedTaskBundle:
    params = variant.params
    active_bugs = set(variant.bugs)
    bug_router = "router_traps_stake_and_rewards" in active_bugs

    common_src = {
        "src/MockERC20.sol": MOCK_ERC20_SOL,
        "src/StakingAccessControl.sol": _staking_access_control_sol(),
        "src/RewardMathLib.sol": _reward_math_lib_sol(),
        "src/LockupEscrow.sol": _lockup_escrow_sol(),
        "src/RewardDistributor.sol": _reward_distributor_sol(),
        "src/StakingLens.sol": _staking_lens_sol(),
    }

    repo_files = {
        "foundry.toml": FOUNDRY_TOML,
        **common_src,
        "src/StakingVault.sol": _staking_vault_sol(active_bugs),
        "src/StakingRouter.sol": _staking_router_sol(bug_router),
        "test/TestBase.sol": TEST_BASE_SOL,
        "test/StakingEscrow.t.sol": _visible_test_sol(params),
    }

    solution_files = {
        "src/StakingVault.sol": _staking_vault_sol(set()),
        "src/StakingRouter.sol": _staking_router_sol(False),
    }

    verifier_files = {
        "StakingEscrowSecurity.t.sol": _security_verifier_sol(params),
        "StakingEscrowInvariant.t.sol": _invariant_verifier_sol(params),
    }

    editable_paths = (
        "src/StakingVault.sol",
        "src/StakingRouter.sol",
        "src/RewardDistributor.sol",
        "src/LockupEscrow.sol",
        "src/RewardMathLib.sol",
        "src/StakingAccessControl.sol",
        "src/StakingLens.sol",
    )

    pass_to_pass = (
        "StakingEscrowTest::test_basicStakeEarnAndClaimFullEpoch",
        "StakingEscrowTest::test_withdrawReturnsStakedPrincipal",
        "StakingEscrowTest::test_lockupEscrowPenaltyExpiresAfterDuration",
    )

    fail_to_pass = (
        "StakingEscrowSecurityTest::test_transferAndEmergencyWithdrawPreserveExactRewards",
        "StakingEscrowSecurityTest::test_notifyDuringActiveEpochCarriesForwardLeftover",
        "StakingEscrowSecurityTest::test_sweepExcessCannotDrainCommittedRewards",
        "StakingEscrowSecurityTest::test_routerCreditsUserDirectlyWithoutTrappingFunds",
        "StakingEscrowInvariantTest::invariant_rewardSolvencyAndNoPhantomClaims",
    )

    required_baseline_failures = tuple(BUG_TO_TEST[b] for b in variant.bugs)

    prompt = (
        "Perform a pre-launch security audit of the multi-contract epoch staking, reward distribution, and "
        "escrow protocol in `src/`.\n\n"
        "Protocol overview:\n"
        "- `StakingVault` manages staked ERC20 positions, stake transfers, emergency exits, continuous "
        "reward-per-token accrual across funded epochs, and excess-reward sweeping.\n"
        "- `RewardDistributor` funds reward epochs; `StakingRouter` routes user stakes and reward claims; "
        "`LockupEscrow`, `StakingAccessControl`, `RewardMathLib`, and `StakingLens` provide lockup penalties, "
        "governance, math, and telemetry.\n\n"
        "Audit the entire codebase in `src/` and fix every reward-accounting, checkpoint, epoch-rollover, "
        "custody, and routing vulnerability across all contracts. Preserve all existing constructor and "
        "external signatures and verify all tests in `test/StakingEscrow.t.sol` pass with `forge test`."
    )

    return GeneratedTaskBundle(
        variant=variant,
        suite=suite,
        difficulty="hard",
        prompt=prompt,
        editable_paths=editable_paths,
        pass_to_pass=pass_to_pass,
        fail_to_pass=fail_to_pass,
        required_baseline_failures=required_baseline_failures,
        repo_files=repo_files,
        verifier_files=verifier_files,
        solution_files=solution_files,
    )
