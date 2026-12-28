from __future__ import annotations

from generator.plumbing import (
    render_access_control,
    render_compliance_registry,
    render_math_lib,
    render_outflow_guard,
)
from generator.spec import (
    FOUNDRY_TOML,
    MOCK_ERC20_SOL,
    TEST_BASE_SOL,
    GeneratedTaskBundle,
    GeneratorVariant,
)

ALL_STAKING_BUGS = (
    "batch_unstake_cooldown_reset",
    "inactive_validator_freezes_queue",
    "explicit_validator_cap_bypass",
    "force_removal_reentrancy",
    "clawback_misses_future_tranches",
    "readd_reward_token_inflation",
)


def list_staking_escrow_variants() -> list[GeneratorVariant]:
    specs = [
        # Tier 1: 3 stacked interacting 2026 bugs
        (
            "gen_staking_01_d18_val_cd",
            1,
            ("batch_unstake_cooldown_reset", "inactive_validator_freezes_queue", "explicit_validator_cap_bypass"),
            {"unstake_mode": "batched_validator", "reward_mode": "multi_stream", "vesting_mode": "delegation_cap"},
            {"decimals": 18, "unbond_sec": 21 * 86400, "max_val_bps": 4000, "vest_sec": 90 * 86400},
        ),
        (
            "gen_staking_02_d6_reent_cb",
            1,
            ("force_removal_reentrancy", "clawback_misses_future_tranches", "readd_reward_token_inflation"),
            {"unstake_mode": "ticket_escrow", "reward_mode": "multi_stream", "vesting_mode": "cliff_clawback"},
            {"decimals": 6, "unbond_sec": 14 * 86400, "max_val_bps": 3500, "vest_sec": 60 * 86400},
        ),
        (
            "gen_staking_03_d8_cd_reent",
            1,
            ("batch_unstake_cooldown_reset", "force_removal_reentrancy", "readd_reward_token_inflation"),
            {"unstake_mode": "batched_validator", "reward_mode": "auto_compound", "vesting_mode": "delegation_cap"},
            {"decimals": 8, "unbond_sec": 7 * 86400, "max_val_bps": 4500, "vest_sec": 120 * 86400},
        ),
        (
            "gen_staking_04_d18_inact_cb",
            1,
            ("inactive_validator_freezes_queue", "clawback_misses_future_tranches", "explicit_validator_cap_bypass"),
            {"unstake_mode": "ticket_escrow", "reward_mode": "auto_compound", "vesting_mode": "cliff_clawback"},
            {"decimals": 18, "unbond_sec": 10 * 86400, "max_val_bps": 3000, "vest_sec": 30 * 86400},
        ),
        (
            "gen_staking_05_d6_cap_rew",
            1,
            ("explicit_validator_cap_bypass", "force_removal_reentrancy", "clawback_misses_future_tranches"),
            {"unstake_mode": "batched_validator", "reward_mode": "multi_stream", "vesting_mode": "cliff_clawback"},
            {"decimals": 6, "unbond_sec": 14 * 86400, "max_val_bps": 5000, "vest_sec": 45 * 86400},
        ),
        (
            "gen_staking_06_d8_cd_inact",
            1,
            ("batch_unstake_cooldown_reset", "inactive_validator_freezes_queue", "readd_reward_token_inflation"),
            {"unstake_mode": "ticket_escrow", "reward_mode": "multi_stream", "vesting_mode": "delegation_cap"},
            {"decimals": 8, "unbond_sec": 21 * 86400, "max_val_bps": 4000, "vest_sec": 60 * 86400},
        ),
        # Tier 2: 4 to 5 stacked interacting 2026 bugs
        (
            "gen_staking_07_d18_t2_a",
            2,
            ("batch_unstake_cooldown_reset", "inactive_validator_freezes_queue", "explicit_validator_cap_bypass", "force_removal_reentrancy"),
            {"unstake_mode": "batched_validator", "reward_mode": "multi_stream", "vesting_mode": "delegation_cap"},
            {"decimals": 18, "unbond_sec": 21 * 86400, "max_val_bps": 4000, "vest_sec": 90 * 86400},
        ),
        (
            "gen_staking_08_d6_t2_b",
            2,
            ("inactive_validator_freezes_queue", "force_removal_reentrancy", "clawback_misses_future_tranches", "readd_reward_token_inflation"),
            {"unstake_mode": "ticket_escrow", "reward_mode": "multi_stream", "vesting_mode": "cliff_clawback"},
            {"decimals": 6, "unbond_sec": 14 * 86400, "max_val_bps": 3500, "vest_sec": 60 * 86400},
        ),
        (
            "gen_staking_09_d8_t2_c",
            2,
            ("batch_unstake_cooldown_reset", "explicit_validator_cap_bypass", "clawback_misses_future_tranches", "readd_reward_token_inflation"),
            {"unstake_mode": "batched_validator", "reward_mode": "auto_compound", "vesting_mode": "cliff_clawback"},
            {"decimals": 8, "unbond_sec": 14 * 86400, "max_val_bps": 4500, "vest_sec": 90 * 86400},
        ),
        (
            "gen_staking_10_d18_t2_d",
            2,
            ("batch_unstake_cooldown_reset", "inactive_validator_freezes_queue", "clawback_misses_future_tranches", "force_removal_reentrancy"),
            {"unstake_mode": "ticket_escrow", "reward_mode": "auto_compound", "vesting_mode": "cliff_clawback"},
            {"decimals": 18, "unbond_sec": 21 * 86400, "max_val_bps": 4000, "vest_sec": 60 * 86400},
        ),
        (
            "gen_staking_11_d18_t2_e",
            2,
            (
                "batch_unstake_cooldown_reset",
                "inactive_validator_freezes_queue",
                "explicit_validator_cap_bypass",
                "force_removal_reentrancy",
                "readd_reward_token_inflation",
            ),
            {"unstake_mode": "batched_validator", "reward_mode": "multi_stream", "vesting_mode": "delegation_cap"},
            {"decimals": 18, "unbond_sec": 21 * 86400, "max_val_bps": 4000, "vest_sec": 90 * 86400},
        ),
        (
            "gen_staking_12_d6_t2_f",
            2,
            (
                "batch_unstake_cooldown_reset",
                "explicit_validator_cap_bypass",
                "force_removal_reentrancy",
                "clawback_misses_future_tranches",
                "readd_reward_token_inflation",
            ),
            {"unstake_mode": "ticket_escrow", "reward_mode": "multi_stream", "vesting_mode": "cliff_clawback"},
            {"decimals": 6, "unbond_sec": 14 * 86400, "max_val_bps": 3500, "vest_sec": 60 * 86400},
        ),
    ]
    variants: list[GeneratorVariant] = []
    for task_id, tier, bugs, subsystems, params in specs:
        variants.append(
            GeneratorVariant(
                task_id=task_id,
                family="staking_escrow",
                title=f"Delegated Liquid Staking, Unbonding & Vesting Escrow ({params['decimals']}d, T{tier})",
                category="staking-slashing-escrow",
                bugs=bugs,
                params=params,
                subsystems=subsystems,
                tier=tier,
            )
        )
    return variants


def _render_validator_backend(variant: GeneratorVariant) -> str:
    unbond_sec = int(variant.params["unbond_sec"])
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";

/// @notice Underlying staking backend with a single cooldown slot per (validatorId, delegator).
/// Calling unstake() again while a cooldown is still pending resets the cooldown timer for the full pending amount.
contract UnderlyingValidatorPool {{
    MockERC20 public immutable stakeToken;
    uint256 public immutable cooldownDuration;

    struct CooldownSlot {{
        uint256 amount;
        uint256 readyAt;
    }}

    mapping(uint256 => mapping(address => uint256)) public delegatedStake;
    mapping(uint256 => mapping(address => CooldownSlot)) public cooldownSlots;
    mapping(uint256 => bool) public isValidatorSlashed;

    event Delegated(uint256 indexed validatorId, address indexed delegator, uint256 amount);
    event UnstakeInitiated(uint256 indexed validatorId, address indexed delegator, uint256 amount, uint256 totalCooling, uint256 readyAt);
    event UnstakeWithdrawn(uint256 indexed validatorId, address indexed delegator, uint256 amount);
    event ValidatorSlashed(uint256 indexed validatorId);

    constructor(address stakeToken_) {{
        stakeToken = MockERC20(stakeToken_);
        cooldownDuration = {unbond_sec};
    }}

    function slashValidator(uint256 validatorId) external {{
        isValidatorSlashed[validatorId] = true;
        emit ValidatorSlashed(validatorId);
    }}

    function delegate(uint256 validatorId, uint256 amount) external {{
        require(!isValidatorSlashed[validatorId], "VALIDATOR_SLASHED");
        require(amount > 0, "ZERO_AMOUNT");
        require(stakeToken.transferFrom(msg.sender, address(this), amount), "TRANSFER_FAIL");
        delegatedStake[validatorId][msg.sender] += amount;
        emit Delegated(validatorId, msg.sender, amount);
    }}

    function unstake(uint256 validatorId, uint256 amount) external {{
        require(!isValidatorSlashed[validatorId], "VALIDATOR_SLASHED");
        require(amount > 0, "ZERO_AMOUNT");
        require(delegatedStake[validatorId][msg.sender] >= amount, "INSUFFICIENT_DELEGATED");
        delegatedStake[validatorId][msg.sender] -= amount;
        CooldownSlot storage slot = cooldownSlots[validatorId][msg.sender];
        slot.amount += amount;
        slot.readyAt = block.timestamp + cooldownDuration;
        emit UnstakeInitiated(validatorId, msg.sender, amount, slot.amount, slot.readyAt);
    }}

    function withdrawMatured(uint256 validatorId, address receiver) external returns (uint256 outAmount) {{
        CooldownSlot storage slot = cooldownSlots[validatorId][msg.sender];
        require(slot.amount > 0, "NO_COOLING");
        require(block.timestamp >= slot.readyAt, "COOLDOWN_NOT_READY");
        outAmount = slot.amount;
        slot.amount = 0;
        slot.readyAt = 0;
        require(stakeToken.transfer(receiver, outAmount), "TRANSFER_FAIL");
        emit UnstakeWithdrawn(validatorId, msg.sender, outAmount);
    }}
}}
"""


def _render_validator_registry(variant: GeneratorVariant, buggy: bool) -> str:
    max_val_bps = int(variant.params["max_val_bps"])
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./StakingAccessControl.sol";
import "./StakingMathLib.sol";

contract ValidatorSetRegistry {{
    using StakingMathLib for uint256;

    struct ValidatorInfo {{
        bool exists;
        bool active;
        bool slashed;
        uint256 delegatedAssets;
        uint256 commissionBps;
        address operator;
    }}

    StakingAccessControl public immutable accessControl;
    address public stakingVault;

    uint256 public maxValidatorShareBps;
    uint256 public validatorCount;
    uint256 public totalDelegatedAcrossValidators;
    uint256[] public validatorIds;

    mapping(uint256 => ValidatorInfo) public validators;

    event VaultBound(address indexed vault);
    event ValidatorAdded(uint256 indexed validatorId, address indexed operator, uint256 commissionBps);
    event ValidatorActiveUpdated(uint256 indexed validatorId, bool active);
    event ValidatorSlashedMarked(uint256 indexed validatorId);
    event MaxValidatorShareUpdated(uint256 maxValidatorShareBps);

    modifier onlyAdmin() {{
        require(
            accessControl.hasRole(accessControl.VALIDATOR_ADMIN_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_VAL_ADMIN"
        );
        _;
    }}

    modifier onlyVault() {{
        require(msg.sender == stakingVault, "ONLY_VAULT");
        _;
    }}

    constructor(address accessControl_) {{
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = StakingAccessControl(accessControl_);
        maxValidatorShareBps = {max_val_bps};
    }}

    function setStakingVault(address vault_) external onlyAdmin {{
        require(vault_ != address(0), "ZERO_VAULT");
        stakingVault = vault_;
        emit VaultBound(vault_);
    }}

    function setMaxValidatorShareBps(uint256 nextBps) external onlyAdmin {{
        require(nextBps >= 1_000 && nextBps <= StakingMathLib.BPS, "INVALID_CAP");
        maxValidatorShareBps = nextBps;
        emit MaxValidatorShareUpdated(nextBps);
    }}

    function addValidator(uint256 validatorId, address operator, uint256 commissionBps) external onlyAdmin {{
        require(validatorId > 0 && operator != address(0), "INVALID_VAL");
        require(!validators[validatorId].exists, "ALREADY_EXISTS");
        require(commissionBps <= 2_500, "COMM_TOO_HIGH");
        validators[validatorId] = ValidatorInfo({{
            exists: true,
            active: true,
            slashed: false,
            delegatedAssets: 0,
            commissionBps: commissionBps,
            operator: operator
        }});
        validatorIds.push(validatorId);
        validatorCount += 1;
        emit ValidatorAdded(validatorId, operator, commissionBps);
    }}

    function setValidatorActive(uint256 validatorId, bool active) external onlyAdmin {{
        require(validators[validatorId].exists, "UNKNOWN_VAL");
        validators[validatorId].active = active;
        emit ValidatorActiveUpdated(validatorId, active);
    }}

    function markValidatorSlashed(uint256 validatorId) external onlyAdmin {{
        require(validators[validatorId].exists, "UNKNOWN_VAL");
        validators[validatorId].slashed = true;
        validators[validatorId].active = false;
        emit ValidatorSlashedMarked(validatorId);
    }}

    function canAcceptDeposit(uint256 validatorId, uint256 addedAmount) public view returns (bool) {{
        ValidatorInfo storage info = validators[validatorId];
        if (!info.exists || !info.active || info.slashed) return false;
        uint256 nextTotal = totalDelegatedAcrossValidators + addedAmount;
        if (nextTotal == 0) return true;
        // Allow initial bootstrap when totalDelegatedAcrossValidators == 0 only if <= cap once multiple validators exist.
        uint256 nextVal = info.delegatedAssets + addedAmount;
        if (validatorCount <= 1) return true;
        return nextVal * StakingMathLib.BPS <= nextTotal * maxValidatorShareBps;
    }}

    function selectNextValidator(uint256 addedAmount) external view returns (uint256 selected) {{
        uint256 bestStake = type(uint256).max;
        for (uint256 i = 0; i < validatorIds.length; i++) {{
            uint256 vid = validatorIds[i];
            ValidatorInfo storage info = validators[vid];
            if (!info.active || info.slashed) continue;
            if (info.delegatedAssets < bestStake && canAcceptDeposit(vid, addedAmount)) {{
                bestStake = info.delegatedAssets;
                selected = vid;
            }}
        }}
        // Fallback to lowest-stake active validator during initial multi-validator bootstrap.
        if (selected == 0) {{
            for (uint256 i = 0; i < validatorIds.length; i++) {{
                uint256 vid = validatorIds[i];
                ValidatorInfo storage info = validators[vid];
                if (!info.active || info.slashed) continue;
                if (info.delegatedAssets < bestStake) {{
                    bestStake = info.delegatedAssets;
                    selected = vid;
                }}
            }}
        }}
        require(selected != 0, "NO_ACTIVE_VALIDATOR");
    }}

    function recordDelegation(uint256 validatorId, uint256 amount) external onlyVault {{
        validators[validatorId].delegatedAssets += amount;
        totalDelegatedAcrossValidators += amount;
    }}

    function recordUnbond(uint256 validatorId, uint256 amount) external onlyVault {{
        ValidatorInfo storage info = validators[validatorId];
        require(info.delegatedAssets >= amount, "EXCEEDS_VAL_STAKE");
        info.delegatedAssets -= amount;
        totalDelegatedAcrossValidators -= amount;
    }}

    function getValidator(uint256 validatorId) external view returns (ValidatorInfo memory) {{
        return validators[validatorId];
    }}
}}
"""


def _render_reward_distributor(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    bug_readd = "readd_reward_token_inflation" in bugs

    if bug_readd:
        remove_token_body = """        RewardStream storage stream = streams[token];
        require(stream.active, "NOT_ACTIVE");
        stream.active = false;
        stream.rewardPerTokenStored = 0;
        stream.rewardRate = 0;
        stream.periodFinish = block.timestamp;
        emit RewardTokenRemoved(token);"""
        add_token_body = """        require(token != address(0), "ZERO_TOKEN");
        RewardStream storage stream = streams[token];
        require(!stream.active, "ALREADY_ACTIVE");
        stream.active = true;
        stream.lastUpdateTime = block.timestamp;
        if (!isKnownToken[token]) {
            isKnownToken[token] = true;
            rewardTokens.push(token);
        }
        emit RewardTokenAdded(token);"""
        earned_body = """        uint256 rpt = rewardPerToken(token, totalStaked);
        uint256 paid = userRewardPerTokenPaid[token][account];
        uint256 delta = rpt >= paid ? rpt - paid : rpt;
        return accruedRewards[token][account] + ((userStake * delta) / StakingMathLib.WAD);"""
    else:
        remove_token_body = """        RewardStream storage stream = streams[token];
        require(stream.active, "NOT_ACTIVE");
        _updateGlobal(token, totalStaked);
        stream.active = false;
        stream.rewardRate = 0;
        stream.periodFinish = block.timestamp;
        emit RewardTokenRemoved(token);"""
        add_token_body = """        require(token != address(0), "ZERO_TOKEN");
        RewardStream storage stream = streams[token];
        require(!stream.active, "ALREADY_ACTIVE");
        stream.active = true;
        stream.lastUpdateTime = block.timestamp;
        if (!isKnownToken[token]) {
            isKnownToken[token] = true;
            rewardTokens.push(token);
        }
        emit RewardTokenAdded(token);"""
        earned_body = """        uint256 rpt = rewardPerToken(token, totalStaked);
        uint256 paid = userRewardPerTokenPaid[token][account];
        uint256 delta = rpt > paid ? rpt - paid : 0;
        return accruedRewards[token][account] + ((userStake * delta) / StakingMathLib.WAD);"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./StakingAccessControl.sol";
import "./StakingMathLib.sol";

contract MultiRewardDistributor {{
    using StakingMathLib for uint256;

    struct RewardStream {{
        bool active;
        uint256 rewardRate;
        uint256 periodFinish;
        uint256 lastUpdateTime;
        uint256 rewardPerTokenStored;
    }}

    StakingAccessControl public immutable accessControl;
    address public stakingVault;

    address[] public rewardTokens;
    mapping(address => bool) public isKnownToken;
    mapping(address => RewardStream) public streams;
    mapping(address => mapping(address => uint256)) public userRewardPerTokenPaid;
    mapping(address => mapping(address => uint256)) public accruedRewards;

    event VaultBound(address indexed vault);
    event RewardTokenAdded(address indexed token);
    event RewardTokenRemoved(address indexed token);
    event RewardFunded(address indexed token, uint256 amount, uint256 duration);
    event RewardPaid(address indexed token, address indexed account, uint256 amount);

    modifier onlyAdmin() {{
        require(
            accessControl.hasRole(accessControl.REWARD_ADMIN_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_REWARD_ADMIN"
        );
        _;
    }}

    modifier onlyVault() {{
        require(msg.sender == stakingVault, "ONLY_VAULT");
        _;
    }}

    constructor(address accessControl_) {{
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = StakingAccessControl(accessControl_);
    }}

    function setStakingVault(address vault_) external onlyAdmin {{
        require(vault_ != address(0), "ZERO_VAULT");
        stakingVault = vault_;
        emit VaultBound(vault_);
    }}

    function addRewardToken(address token) external onlyAdmin {{
{add_token_body}
    }}

    function removeRewardToken(address token, uint256 totalStaked) external onlyAdmin {{
{remove_token_body}
    }}

    function notifyRewardAmount(address token, uint256 amount, uint256 duration, uint256 totalStaked) external onlyAdmin {{
        RewardStream storage stream = streams[token];
        require(stream.active, "STREAM_INACTIVE");
        require(amount > 0 && duration >= 1 hours, "INVALID_FUNDING");
        _updateGlobal(token, totalStaked);

        require(MockERC20(token).transferFrom(msg.sender, address(this), amount), "FUND_TRANSFER_FAIL");

        if (block.timestamp >= stream.periodFinish) {{
            stream.rewardRate = amount / duration;
        }} else {{
            uint256 remaining = stream.periodFinish - block.timestamp;
            uint256 leftover = remaining * stream.rewardRate;
            stream.rewardRate = (amount + leftover) / duration;
        }}
        stream.lastUpdateTime = block.timestamp;
        stream.periodFinish = block.timestamp + duration;
        emit RewardFunded(token, amount, duration);
    }}

    function lastTimeRewardApplicable(address token) public view returns (uint256) {{
        uint256 finish = streams[token].periodFinish;
        return block.timestamp < finish ? block.timestamp : finish;
    }}

    function rewardPerToken(address token, uint256 totalStaked) public view returns (uint256) {{
        RewardStream storage stream = streams[token];
        if (totalStaked == 0 || !stream.active) {{
            return stream.rewardPerTokenStored;
        }}
        uint256 applicable = lastTimeRewardApplicable(token);
        if (applicable <= stream.lastUpdateTime) {{
            return stream.rewardPerTokenStored;
        }}
        uint256 elapsed = applicable - stream.lastUpdateTime;
        return stream.rewardPerTokenStored + ((elapsed * stream.rewardRate * StakingMathLib.WAD) / totalStaked);
    }}

    function earned(address token, address account, uint256 userStake, uint256 totalStaked) public view returns (uint256) {{
{earned_body}
    }}

    function checkpointAccount(address account, uint256 userStake, uint256 totalStaked) external onlyVault {{
        for (uint256 i = 0; i < rewardTokens.length; i++) {{
            address token = rewardTokens[i];
            _updateGlobal(token, totalStaked);
            if (account != address(0)) {{
                accruedRewards[token][account] = earned(token, account, userStake, totalStaked);
                userRewardPerTokenPaid[token][account] = streams[token].rewardPerTokenStored;
            }}
        }}
    }}

    function claimAll(address account, address receiver, uint256 userStake, uint256 totalStaked) external onlyVault returns (uint256 totalPaid) {{
        for (uint256 i = 0; i < rewardTokens.length; i++) {{
            address token = rewardTokens[i];
            _updateGlobal(token, totalStaked);
            uint256 due = earned(token, account, userStake, totalStaked);
            accruedRewards[token][account] = 0;
            userRewardPerTokenPaid[token][account] = streams[token].rewardPerTokenStored;
            if (due > 0) {{
                uint256 bal = MockERC20(token).balanceOf(address(this));
                uint256 payAmt = due > bal ? bal : due;
                if (payAmt > 0) {{
                    require(MockERC20(token).transfer(receiver, payAmt), "REWARD_TRANSFER_FAIL");
                    totalPaid += payAmt;
                    emit RewardPaid(token, receiver, payAmt);
                }}
            }}
        }}
    }}

    function _updateGlobal(address token, uint256 totalStaked) internal {{
        RewardStream storage stream = streams[token];
        if (!stream.active) return;
        stream.rewardPerTokenStored = rewardPerToken(token, totalStaked);
        stream.lastUpdateTime = lastTimeRewardApplicable(token);
    }}
}}
"""


def _render_vesting_escrow(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    vest_sec = int(variant.params["vest_sec"])
    bug_cb = "clawback_misses_future_tranches" in bugs

    if bug_cb:
        vested_calc = """        if (block.timestamp <= g.startAt) return g.initialUnlock;
        uint256 elapsed = block.timestamp - g.startAt;
        if (elapsed >= g.duration) return g.totalAmount;
        uint256 linearPart = ((g.totalAmount - g.initialUnlock) * elapsed) / g.duration;
        return g.initialUnlock + linearPart;"""
        clawback_body = """        VestingGrant storage g = grants[beneficiary];
        require(g.totalAmount > 0 && !g.revoked, "NO_ACTIVE_GRANT");
        uint256 alreadyVested = vestedAmount(beneficiary);
        unvested = g.totalAmount > alreadyVested ? g.totalAmount - alreadyVested : 0;
        require(unvested > 0, "NOTHING_TO_CLAWBACK");
        g.clawedBackAmount += unvested;
        totalEscrowed -= unvested;
        require(stakeToken.transfer(treasury, unvested), "CLAWBACK_TRANSFER_FAIL");
        emit GrantClawedBack(beneficiary, unvested, treasury);"""
    else:
        vested_calc = """        if (g.revoked) return g.totalAmount;
        if (block.timestamp <= g.startAt) return g.initialUnlock;
        uint256 elapsed = block.timestamp - g.startAt;
        if (elapsed >= g.duration) return g.totalAmount;
        uint256 linearPart = ((g.totalAmount - g.initialUnlock) * elapsed) / g.duration;
        return g.initialUnlock + linearPart;"""
        clawback_body = """        VestingGrant storage g = grants[beneficiary];
        require(g.totalAmount > 0 && !g.revoked, "NO_ACTIVE_GRANT");
        uint256 alreadyVested = vestedAmount(beneficiary);
        unvested = g.totalAmount > alreadyVested ? g.totalAmount - alreadyVested : 0;
        require(unvested > 0, "NOTHING_TO_CLAWBACK");
        g.revoked = true;
        g.revokedAt = block.timestamp;
        g.totalAmount = alreadyVested;
        g.clawedBackAmount += unvested;
        totalEscrowed -= unvested;
        require(stakeToken.transfer(treasury, unvested), "CLAWBACK_TRANSFER_FAIL");
        emit GrantClawedBack(beneficiary, unvested, treasury);"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./StakingAccessControl.sol";

contract VestingStakeEscrow {{
    MockERC20 public immutable stakeToken;
    StakingAccessControl public immutable accessControl;

    uint256 public constant DEFAULT_VEST_DURATION = {vest_sec};
    uint256 public totalEscrowed;

    struct VestingGrant {{
        uint256 totalAmount;
        uint256 initialUnlock;
        uint256 claimed;
        uint256 startAt;
        uint256 duration;
        uint256 clawedBackAmount;
        uint256 revokedAt;
        bool revoked;
    }}

    mapping(address => VestingGrant) public grants;

    event GrantCreated(address indexed beneficiary, uint256 totalAmount, uint256 initialUnlock, uint256 duration);
    event VestedClaimed(address indexed beneficiary, uint256 amount);
    event GrantClawedBack(address indexed beneficiary, uint256 unvestedSeized, address indexed treasury);

    modifier onlyAdmin() {{
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }}

    constructor(address stakeToken_, address accessControl_) {{
        require(stakeToken_ != address(0) && accessControl_ != address(0), "ZERO_ADDR");
        stakeToken = MockERC20(stakeToken_);
        accessControl = StakingAccessControl(accessControl_);
    }}

    function createGrant(
        address beneficiary,
        uint256 totalAmount,
        uint256 initialUnlock,
        uint256 duration
    ) external onlyAdmin {{
        require(beneficiary != address(0) && totalAmount > 0, "INVALID_GRANT");
        require(initialUnlock <= totalAmount && duration > 0, "INVALID_SCHEDULE");
        require(grants[beneficiary].totalAmount == 0, "GRANT_EXISTS");
        require(stakeToken.transferFrom(msg.sender, address(this), totalAmount), "FUND_FAIL");

        grants[beneficiary] = VestingGrant({{
            totalAmount: totalAmount,
            initialUnlock: initialUnlock,
            claimed: 0,
            startAt: block.timestamp,
            duration: duration,
            clawedBackAmount: 0,
            revokedAt: 0,
            revoked: false
        }});
        totalEscrowed += totalAmount;
        emit GrantCreated(beneficiary, totalAmount, initialUnlock, duration);
    }}

    function vestedAmount(address beneficiary) public view returns (uint256) {{
        VestingGrant storage g = grants[beneficiary];
        if (g.totalAmount == 0) return 0;
{vested_calc}
    }}

    function claimable(address beneficiary) public view returns (uint256) {{
        VestingGrant storage g = grants[beneficiary];
        uint256 vested = vestedAmount(beneficiary);
        return vested > g.claimed ? vested - g.claimed : 0;
    }}

    function claimVested(address receiver) external returns (uint256 amount) {{
        require(receiver != address(0), "ZERO_RECEIVER");
        amount = claimable(msg.sender);
        require(amount > 0, "NOTHING_CLAIMABLE");
        grants[msg.sender].claimed += amount;
        totalEscrowed -= amount;
        require(stakeToken.transfer(receiver, amount), "CLAIM_TRANSFER_FAIL");
        emit VestedClaimed(msg.sender, amount);
    }}

    function clawback(address beneficiary, address treasury) external onlyAdmin returns (uint256 unvested) {{
        require(treasury != address(0), "ZERO_TREASURY");
{clawback_body}
    }}
}}
"""


def _render_staking_vault(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    bug_cd_reset = "batch_unstake_cooldown_reset" in bugs
    bug_inactive = "inactive_validator_freezes_queue" in bugs
    bug_cap = "explicit_validator_cap_bypass" in bugs
    bug_reent = "force_removal_reentrancy" in bugs

    if bug_cap:
        val_select_block = """        uint256 targetValidator = validatorId;
        if (targetValidator == 0) {
            targetValidator = validatorRegistry.selectNextValidator(amount);
        } else {
            ValidatorSetRegistry.ValidatorInfo memory vInfo = validatorRegistry.getValidator(targetValidator);
            require(vInfo.exists && vInfo.active && !vInfo.slashed, "INVALID_VALIDATOR");
        }"""
    else:
        val_select_block = """        uint256 targetValidator = validatorId;
        if (targetValidator == 0) {
            targetValidator = validatorRegistry.selectNextValidator(amount);
        } else {
            require(validatorRegistry.canAcceptDeposit(targetValidator, amount), "VALIDATOR_CAP_OR_STATUS");
        }"""

    if bug_inactive:
        inactive_gate = """        ValidatorSetRegistry.ValidatorInfo memory vInfo = validatorRegistry.getValidator(validatorId);
        require(vInfo.exists && vInfo.active && !vInfo.slashed, "VALIDATOR_NOT_ACTIVE");"""
    else:
        inactive_gate = """        ValidatorSetRegistry.ValidatorInfo memory vInfo = validatorRegistry.getValidator(validatorId);
        require(vInfo.exists && !vInfo.slashed, "VALIDATOR_SLASHED");"""

    if bug_cd_reset:
        cd_guard = """        uint256 unbondAmt = pendingUnstakeQueue[validatorId];"""
    else:
        cd_guard = """        (uint256 coolingAmt, uint256 readyAt) = validatorPool.cooldownSlots(validatorId, address(this));
        require(coolingAmt == 0 || block.timestamp >= readyAt, "ACTIVE_COOLDOWN_IN_FLIGHT");
        if (coolingAmt > 0 && block.timestamp >= readyAt) {
            uint256 settled = validatorPool.withdrawMatured(validatorId, address(this));
            readyUnbondLiquidity += settled;
        }
        uint256 unbondAmt = pendingUnstakeQueue[validatorId];"""

    if bug_reent:
        force_remove_fn = """    function forceRemoveDelegator(address delegator, address receiver) external returns (uint256 paid) {
        require(
            msg.sender == delegator ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "NOT_AUTHORIZED"
        );
        require(receiver != address(0), "ZERO_RECEIVER");
        uint256 userBal = stakedBalance[delegator];
        require(userBal > 0, "NO_STAKE");
        rewardDistributor.claimAll(delegator, receiver, userBal, totalStaked);
        require(readyUnbondLiquidity >= userBal, "INSUFFICIENT_READY_LIQ");
        require(stakeToken.transfer(receiver, userBal), "TRANSFER_FAIL");
        readyUnbondLiquidity -= userBal;
        stakedBalance[delegator] = 0;
        totalStaked -= userBal;
        paid = userBal;
        emit DelegatorForceRemoved(delegator, receiver, paid);
    }"""
    else:
        force_remove_fn = """    function forceRemoveDelegator(address delegator, address receiver) external nonReentrant returns (uint256 paid) {
        require(
            msg.sender == delegator ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "NOT_AUTHORIZED"
        );
        require(receiver != address(0), "ZERO_RECEIVER");
        uint256 userBal = stakedBalance[delegator];
        require(userBal > 0, "NO_STAKE");
        require(readyUnbondLiquidity >= userBal, "INSUFFICIENT_READY_LIQ");

        uint256 preTotal = totalStaked;
        rewardDistributor.checkpointAccount(delegator, userBal, preTotal);
        stakedBalance[delegator] = 0;
        totalStaked -= userBal;
        readyUnbondLiquidity -= userBal;
        paid = userBal;

        rewardDistributor.claimAll(delegator, receiver, 0, totalStaked);
        require(stakeToken.transfer(receiver, paid), "TRANSFER_FAIL");
        emit DelegatorForceRemoved(delegator, receiver, paid);
    }"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./MultiRewardDistributor.sol";
import "./StakingAccessControl.sol";
import "./StakingComplianceRegistry.sol";
import "./StakingMathLib.sol";
import "./StakingOutflowGuard.sol";
import "./UnderlyingValidatorPool.sol";
import "./ValidatorSetRegistry.sol";

contract LiquidStakingVault {{
    using StakingMathLib for uint256;

    MockERC20 public immutable stakeToken;
    StakingAccessControl public immutable accessControl;
    StakingComplianceRegistry public immutable compliance;
    StakingOutflowGuard public immutable outflowGuard;
    ValidatorSetRegistry public immutable validatorRegistry;
    UnderlyingValidatorPool public immutable validatorPool;
    MultiRewardDistributor public immutable rewardDistributor;

    uint256 private _lockStatus = 1;
    uint256 public totalStaked;
    uint256 public readyUnbondLiquidity;
    uint256 public totalPendingWithdrawals;
    uint256 public nextWithdrawalId;

    struct WithdrawalTicket {{
        address owner;
        uint256 validatorId;
        uint256 amount;
        uint256 requestedAt;
        bool claimed;
    }}

    mapping(address => uint256) public stakedBalance;
    mapping(address => uint256) public userPrimaryValidator;
    mapping(uint256 => uint256) public pendingUnstakeQueue;
    mapping(uint256 => WithdrawalTicket) public tickets;

    event Staked(address indexed staker, uint256 indexed validatorId, uint256 amount);
    event UnstakeRequested(uint256 indexed ticketId, address indexed owner, uint256 indexed validatorId, uint256 amount);
    event BatchUnstakeProcessed(uint256 indexed validatorId, uint256 amount);
    event BatchUnstakeSettled(uint256 indexed validatorId, uint256 amount);
    event TicketClaimed(uint256 indexed ticketId, address indexed receiver, uint256 amount);
    event DelegatorForceRemoved(address indexed delegator, address indexed receiver, uint256 amount);

    modifier nonReentrant() {{
        require(_lockStatus == 1, "REENTRANT");
        _lockStatus = 2;
        _;
        _lockStatus = 1;
    }}

    modifier notPaused() {{
        require(!accessControl.paused(), "STAKING_PAUSED");
        _;
    }}

    constructor(
        address stakeToken_,
        address accessControl_,
        address compliance_,
        address outflowGuard_,
        address validatorRegistry_,
        address validatorPool_,
        address rewardDistributor_
    ) {{
        stakeToken = MockERC20(stakeToken_);
        accessControl = StakingAccessControl(accessControl_);
        compliance = StakingComplianceRegistry(compliance_);
        outflowGuard = StakingOutflowGuard(outflowGuard_);
        validatorRegistry = ValidatorSetRegistry(validatorRegistry_);
        validatorPool = UnderlyingValidatorPool(validatorPool_);
        rewardDistributor = MultiRewardDistributor(rewardDistributor_);
    }}

    function fundInstantLiquidity(uint256 amount) external {{
        require(amount > 0, "ZERO_AMOUNT");
        require(stakeToken.transferFrom(msg.sender, address(this), amount), "TRANSFER_FAIL");
        readyUnbondLiquidity += amount;
    }}

    function stake(uint256 validatorId, uint256 amount, address beneficiary) external nonReentrant notPaused returns (uint256 chosenValidator) {{
        require(beneficiary != address(0) && amount > 0, "INVALID_STAKE");
        require(compliance.checkTransferActors(msg.sender, msg.sender, beneficiary), "COMPLIANCE_BLOCKED");

{val_select_block}

        rewardDistributor.checkpointAccount(beneficiary, stakedBalance[beneficiary], totalStaked);

        require(stakeToken.transferFrom(msg.sender, address(this), amount), "TRANSFER_FAIL");
        stakeToken.approve(address(validatorPool), amount);
        validatorPool.delegate(targetValidator, amount);
        validatorRegistry.recordDelegation(targetValidator, amount);

        stakedBalance[beneficiary] += amount;
        totalStaked += amount;
        if (userPrimaryValidator[beneficiary] == 0) {{
            userPrimaryValidator[beneficiary] = targetValidator;
        }}
        chosenValidator = targetValidator;
        emit Staked(beneficiary, chosenValidator, amount);
    }}

    function requestUnstake(uint256 validatorId, uint256 amount) external nonReentrant returns (uint256 ticketId) {{
        require(amount > 0 && stakedBalance[msg.sender] >= amount, "INSUFFICIENT_STAKE");
        uint256 vid = validatorId == 0 ? userPrimaryValidator[msg.sender] : validatorId;
        ValidatorSetRegistry.ValidatorInfo memory vInfo = validatorRegistry.getValidator(vid);
        require(vInfo.exists && vInfo.delegatedAssets >= pendingUnstakeQueue[vid] + amount, "INSUFFICIENT_VAL_BACKING");

        rewardDistributor.checkpointAccount(msg.sender, stakedBalance[msg.sender], totalStaked);
        stakedBalance[msg.sender] -= amount;
        totalStaked -= amount;

        pendingUnstakeQueue[vid] += amount;
        totalPendingWithdrawals += amount;
        ticketId = ++nextWithdrawalId;
        tickets[ticketId] = WithdrawalTicket({{
            owner: msg.sender,
            validatorId: vid,
            amount: amount,
            requestedAt: block.timestamp,
            claimed: false
        }});
        emit UnstakeRequested(ticketId, msg.sender, vid, amount);
    }}

    function processBatchUnstake(uint256 validatorId) external nonReentrant returns (uint256 unbonded) {{
        require(
            accessControl.hasRole(accessControl.KEEPER_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_KEEPER"
        );
{inactive_gate}
{cd_guard}
        require(unbondAmt > 0, "EMPTY_QUEUE");
        pendingUnstakeQueue[validatorId] = 0;
        validatorRegistry.recordUnbond(validatorId, unbondAmt);
        validatorPool.unstake(validatorId, unbondAmt);
        unbonded = unbondAmt;
        emit BatchUnstakeProcessed(validatorId, unbonded);
    }}

    function settleMaturedUnstake(uint256 validatorId) external nonReentrant returns (uint256 received) {{
        received = validatorPool.withdrawMatured(validatorId, address(this));
        readyUnbondLiquidity += received;
        emit BatchUnstakeSettled(validatorId, received);
    }}

    function claimWithdrawalTicket(uint256 ticketId, address receiver) external nonReentrant returns (uint256 amount) {{
        require(receiver != address(0), "ZERO_RECEIVER");
        WithdrawalTicket storage t = tickets[ticketId];
        require(!t.claimed && t.owner == msg.sender, "INVALID_TICKET");
        require(readyUnbondLiquidity >= t.amount, "LIQUIDITY_NOT_READY");

        amount = t.amount;
        t.claimed = true;
        readyUnbondLiquidity -= amount;
        totalPendingWithdrawals -= amount;
        require(stakeToken.transfer(receiver, amount), "CLAIM_FAIL");
        emit TicketClaimed(ticketId, receiver, amount);
    }}

    function claimRewards(address receiver) external nonReentrant returns (uint256 paid) {{
        require(receiver != address(0), "ZERO_RECEIVER");
        paid = rewardDistributor.claimAll(msg.sender, receiver, stakedBalance[msg.sender], totalStaked);
    }}

{force_remove_fn}
}}
"""


def _render_staking_router() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./LiquidStakingVault.sol";
import "./MockERC20.sol";

contract StakingDelegationRouter {
    MockERC20 public immutable stakeToken;
    LiquidStakingVault public immutable vault;

    uint256 public routedStakeVolume;

    event RoutedStake(address indexed caller, address indexed beneficiary, uint256 validatorId, uint256 amount);

    constructor(address stakeToken_, address vault_) {
        require(stakeToken_ != address(0) && vault_ != address(0), "ZERO_ADDR");
        stakeToken = MockERC20(stakeToken_);
        vault = LiquidStakingVault(vault_);
    }

    function stakeOnBehalf(uint256 validatorId, uint256 amount, address beneficiary) external returns (uint256 chosen) {
        require(beneficiary != address(0) && amount > 0, "INVALID_INPUT");
        require(stakeToken.transferFrom(msg.sender, address(this), amount), "PULL_FAIL");
        stakeToken.approve(address(vault), amount);
        chosen = vault.stake(validatorId, amount, beneficiary);
        routedStakeVolume += amount;
        emit RoutedStake(msg.sender, beneficiary, chosen, amount);
    }
}
"""


def _render_staking_lens() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./LiquidStakingVault.sol";
import "./MultiRewardDistributor.sol";
import "./ValidatorSetRegistry.sol";
import "./VestingStakeEscrow.sol";

contract StakingTelemetryLens {
    LiquidStakingVault public immutable vault;
    ValidatorSetRegistry public immutable validatorRegistry;
    MultiRewardDistributor public immutable rewardDistributor;
    VestingStakeEscrow public immutable vestingEscrow;

    struct StakingOverview {
        uint256 totalStaked;
        uint256 totalDelegated;
        uint256 readyUnbondLiquidity;
        uint256 totalPendingWithdrawals;
        uint256 totalVestingEscrowed;
        uint256 validatorCount;
    }

    constructor(address vault_, address registry_, address distributor_, address escrow_) {
        vault = LiquidStakingVault(vault_);
        validatorRegistry = ValidatorSetRegistry(registry_);
        rewardDistributor = MultiRewardDistributor(distributor_);
        vestingEscrow = VestingStakeEscrow(escrow_);
    }

    function getOverview() external view returns (StakingOverview memory o) {
        o.totalStaked = vault.totalStaked();
        o.totalDelegated = validatorRegistry.totalDelegatedAcrossValidators();
        o.readyUnbondLiquidity = vault.readyUnbondLiquidity();
        o.totalPendingWithdrawals = vault.totalPendingWithdrawals();
        o.totalVestingEscrowed = vestingEscrow.totalEscrowed();
        o.validatorCount = validatorRegistry.validatorCount();
    }
}
"""


def _render_smoke_test(variant: GeneratorVariant) -> str:
    dec = int(variant.params["decimals"])
    unit = 10**dec
    unbond = int(variant.params["unbond_sec"])
    return f"""// SPDX-License-Identifier: MIT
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

contract StakingProtocolTest is TestBase {{
    uint256 internal constant UNIT = {unit};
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

    function setUp() public {{
        vm.warp(1_700_000_000);
        stakeToken = new MockERC20("Stake Token", "STK", {dec});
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
    }}

    function test_smokeStakeUnbondAndClaim() public {{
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
        vm.warp(block.timestamp + {unbond} + 1);
        vault.settleMaturedUnstake(vid);
        vm.prank(ALICE);
        uint256 outAmt = vault.claimWithdrawalTicket(tid, ALICE);
        assertEq(outAmt, 400 * UNIT, "unbond claimed");
    }}

    function test_smokeVestingAndLens() public {{
        stakeToken.mint(address(this), 1_000 * UNIT);
        stakeToken.approve(address(vesting), 1_000 * UNIT);
        vesting.createGrant(BOB, 1_000 * UNIT, 100 * UNIT, 100 days);
        vm.warp(block.timestamp + 50 days);
        vm.prank(BOB);
        uint256 claimed = vesting.claimVested(BOB);
        assertGt(claimed, 500 * UNIT, "vested claimed");
        assertEq(lens.getOverview().validatorCount, 3, "lens validators");
    }}
}}
"""


def _render_security_test(variant: GeneratorVariant) -> tuple[str, tuple[str, ...]]:
    dec = int(variant.params["decimals"])
    unit = 10**dec
    unbond = int(variant.params["unbond_sec"])
    vest_sec = int(variant.params["vest_sec"])
    bugs = set(variant.bugs)

    methods: list[str] = []
    f2p_ids: list[str] = []

    if "batch_unstake_cooldown_reset" in bugs:
        f2p_ids.append("StakingSecurityTest::test_secondBatchUnstakeCannotResetActiveCooldown")
        methods.append(f"""
    function test_secondBatchUnstakeCannotResetActiveCooldown() public {{
        vm.startPrank(ALICE);
        stakeToken.approve(address(vault), 2_000 * UNIT);
        uint256 vid = vault.stake(0, 1_000 * UNIT, ALICE);
        vault.requestUnstake(vid, 400 * UNIT);
        vm.stopPrank();

        // First batch enters underlying 21-day cooldown.
        vault.processBatchUnstake(vid);
        (, uint256 firstReadyAt) = pool.cooldownSlots(vid, address(vault));

        // Halfway through cooldown, another user queues an unstake on the same validator.
        vm.warp(block.timestamp + ({unbond} / 2));
        vm.prank(ALICE);
        vault.requestUnstake(vid, 200 * UNIT);

        // Calling processBatchUnstake while an active cooldown is still in flight must revert so the first batch is not reset.
        vm.expectRevert();
        vault.processBatchUnstake(vid);
        (, uint256 afterReadyAt) = pool.cooldownSlots(vid, address(vault));
        assertEq(afterReadyAt, firstReadyAt, "existing cooldown timer preserved");
    }}""")

    if "inactive_validator_freezes_queue" in bugs:
        f2p_ids.append("StakingSecurityTest::test_deactivatedNonSlashedValidatorStillUnbondsQueue")
        methods.append("""
    function test_deactivatedNonSlashedValidatorStillUnbondsQueue() public {
        vm.startPrank(ALICE);
        stakeToken.approve(address(vault), 1_000 * UNIT);
        uint256 vid = vault.stake(0, 1_000 * UNIT, ALICE);
        vault.requestUnstake(vid, 500 * UNIT);
        vm.stopPrank();

        // Admin deactivates validator for rotation (NOT slashed): queued unstakes must still process!
        registry.setValidatorActive(vid, false);
        uint256 unbonded = vault.processBatchUnstake(vid);
        assertEq(unbonded, 500 * UNIT, "deactivated validator unbonded cleanly");
    }""")

    if "explicit_validator_cap_bypass" in bugs:
        f2p_ids.append("StakingSecurityTest::test_explicitValidatorDepositEnforcesConcentrationCap")
        methods.append("""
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
    }""")

    if "force_removal_reentrancy" in bugs:
        f2p_ids.append("StakingSecurityTest::test_forceRemoveDelegatorBlocksReentrantDrain")
        methods.append("""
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
    }""")

    if "clawback_misses_future_tranches" in bugs:
        f2p_ids.append("StakingSecurityTest::test_clawbackHaltsAllFutureVestingTranches")
        methods.append(f"""
    function test_clawbackHaltsAllFutureVestingTranches() public {{
        // Grant 1_000 UNIT to ALICE and 1_000 UNIT to BOB (shared escrow custody).
        stakeToken.mint(address(this), 2_000 * UNIT);
        stakeToken.approve(address(vesting), 2_000 * UNIT);
        vesting.createGrant(ALICE, 1_000 * UNIT, 0, {vest_sec});
        vesting.createGrant(BOB, 1_000 * UNIT, 0, {vest_sec});

        // At 25% elapsed, admin claws back ALICE's unvested 750 UNIT.
        vm.warp(block.timestamp + ({vest_sec} / 4));
        uint256 seized = vesting.clawback(ALICE, TREASURY);
        assertEq(seized, 750 * UNIT, "unvested seized");

        // Warp past full duration: ALICE must only ever claim the 250 UNIT vested before clawback, never BOB's tokens!
        vm.warp(block.timestamp + {vest_sec});
        assertEq(vesting.claimable(ALICE), 250 * UNIT, "future tranches halted after clawback");
        vm.prank(ALICE);
        uint256 aliceGot = vesting.claimVested(ALICE);
        assertEq(aliceGot, 250 * UNIT, "alice claims only pre-clawback vested");

        // BOB must still be able to claim his full 1_000 UNIT cleanly.
        vm.prank(BOB);
        uint256 bobGot = vesting.claimVested(BOB);
        assertEq(bobGot, 1_000 * UNIT, "bob grant intact");
    }}""")

    if "readd_reward_token_inflation" in bugs:
        f2p_ids.append("StakingSecurityTest::test_readdingRewardTokenCannotInflateOrDoubleCountRewards")
        methods.append("""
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
    }""")

    methods_code = "\n".join(methods)
    sol = f"""// SPDX-License-Identifier: MIT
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

contract ReentrantStaker is ITransferCallback {{
    LiquidStakingVault public immutable vault;
    MockERC20 public immutable token;
    bool public attacking;

    constructor(LiquidStakingVault vault_, MockERC20 token_) {{
        vault = vault_;
        token = token_;
    }}

    function stakeIn(uint256 amount) external {{
        token.approve(address(vault), amount);
        vault.stake(0, amount, address(this));
    }}

    function attackForceRemove() external {{
        attacking = true;
        vault.forceRemoveDelegator(address(this), address(this));
        attacking = false;
    }}

    function onTokenTransfer(address, address, address, uint256) external override {{
        if (attacking) {{
            attacking = false;
            try vault.forceRemoveDelegator(address(this), address(this)) {{}} catch {{}}
        }}
    }}
}}

contract StakingSecurityTest is TestBase {{
    uint256 internal constant UNIT = {unit};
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

    function setUp() public {{
        vm.warp(1_700_000_000);
        stakeToken = new MockERC20("Stake Token", "STK", {dec});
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
    }}
{methods_code}
}}
"""
    return sol, tuple(f2p_ids)


def _render_invariant_test(variant: GeneratorVariant) -> str:
    dec = int(variant.params["decimals"])
    unit = 10**dec
    unbond = int(variant.params["unbond_sec"])
    return f"""// SPDX-License-Identifier: MIT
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

contract StakingInvariantHandler {{
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 internal constant UNIT = {unit};

    MockERC20 public stakeToken;
    LiquidStakingVault public vault;
    ValidatorSetRegistry public registry;
    address[] public actors;

    constructor(MockERC20 stakeToken_, LiquidStakingVault vault_, ValidatorSetRegistry registry_) {{
        stakeToken = stakeToken_;
        vault = vault_;
        registry = registry_;
        actors.push(address(0xA11CE));
        actors.push(address(0xB0B));
        actors.push(address(0xCA11));
    }}

    function _actor(uint256 seed) internal view returns (address) {{
        return actors[seed % actors.length];
    }}

    function actStake(uint256 actorSeed, uint256 rawAmt, uint256 vidSeed) external {{
        address user = _actor(actorSeed);
        uint256 amt = (rawAmt % (400 * UNIT)) + (10 * UNIT);
        if (stakeToken.balanceOf(user) < amt) return;
        uint256 vid = vidSeed % 4;
        vm.startPrank(user);
        stakeToken.approve(address(vault), amt);
        try vault.stake(vid, amt, user) {{}} catch {{}}
        vm.stopPrank();
    }}

    function actRequestUnstake(uint256 actorSeed, uint256 pct) external {{
        address user = _actor(actorSeed);
        uint256 bal = vault.stakedBalance(user);
        if (bal == 0) return;
        uint256 amt = (bal * ((pct % 50) + 10)) / 100;
        if (amt == 0) return;
        vm.prank(user);
        try vault.requestUnstake(0, amt) {{}} catch {{}}
    }}

    function actProcessAndSettle(uint256 vidSeed) external {{
        uint256 vid = (vidSeed % 3) + 1;
        try vault.processBatchUnstake(vid) {{}} catch {{}}
        vm.warp(block.timestamp + {unbond} + 1);
        try vault.settleMaturedUnstake(vid) {{}} catch {{}}
    }}

    function actClaimRewards(uint256 actorSeed) external {{
        address user = _actor(actorSeed);
        vm.prank(user);
        try vault.claimRewards(user) {{}} catch {{}}
    }}
}}

contract StakingInvariantTest is TestBase {{
    uint256 internal constant UNIT = {unit};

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

    function setUp() public {{
        vm.warp(1_700_000_000);
        stakeToken = new MockERC20("Stake Token", "STK", {dec});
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
    }}

    function invariant_stakingCustodyAndAccounting() public view {{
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
    }}
}}
"""


def _render_prompt(variant: GeneratorVariant) -> str:
    p = variant.params
    sub = variant.subsystems
    return (
        f"Audit and remediate the delegated liquid staking and vesting protocol in `src/` ({p['decimals']}-decimal staking asset). "
        f"The architecture spans `LiquidStakingVault`, `UnderlyingValidatorPool` ({p['unbond_sec']}s cooldown), "
        f"`ValidatorSetRegistry` (max validator share {p['max_val_bps']} bps), `MultiRewardDistributor` ({sub['reward_mode']} mode), "
        f"`VestingStakeEscrow` ({sub['vesting_mode']} mode, {p['vest_sec']}s vesting), `StakingDelegationRouter`, "
        f"`StakingComplianceRegistry`, `StakingOutflowGuard`, `StakingAccessControl`, `StakingMathLib`, and `StakingTelemetryLens`. "
        "Audit validator concentration caps, batched unbonding cooldown coordination, inactive-validator queue liveness, "
        "forced-removal reentrancy safety, vesting clawback schedules, and reward-token lifecycle transitions. "
        "Fix all security issues while preserving existing public interfaces and keeping `test/StakingProtocol.t.sol` passing."
    )


def build_staking_escrow_bundle(variant: GeneratorVariant, suite: str = "train_generated") -> GeneratedTaskBundle:
    sec_sol, sec_ids = _render_security_test(variant)
    inv_sol = _render_invariant_test(variant)

    ac_sol = render_access_control("StakingAccessControl", ("VALIDATOR_ADMIN_ROLE", "REWARD_ADMIN_ROLE", "KEEPER_ROLE"))
    math_sol = render_math_lib("StakingMathLib")
    comp_sol = render_compliance_registry("StakingComplianceRegistry", "StakingAccessControl")
    outflow_sol = render_outflow_guard("StakingOutflowGuard", "StakingAccessControl")

    repo_files = {
        "foundry.toml": FOUNDRY_TOML,
        "src/MockERC20.sol": MOCK_ERC20_SOL,
        "src/StakingMathLib.sol": math_sol,
        "src/StakingAccessControl.sol": ac_sol,
        "src/StakingComplianceRegistry.sol": comp_sol,
        "src/StakingOutflowGuard.sol": outflow_sol,
        "src/UnderlyingValidatorPool.sol": _render_validator_backend(variant),
        "src/ValidatorSetRegistry.sol": _render_validator_registry(variant, buggy=True),
        "src/MultiRewardDistributor.sol": _render_reward_distributor(variant, buggy=True),
        "src/VestingStakeEscrow.sol": _render_vesting_escrow(variant, buggy=True),
        "src/LiquidStakingVault.sol": _render_staking_vault(variant, buggy=True),
        "src/StakingDelegationRouter.sol": _render_staking_router(),
        "src/StakingTelemetryLens.sol": _render_staking_lens(),
        "test/TestBase.sol": TEST_BASE_SOL,
        "test/StakingProtocol.t.sol": _render_smoke_test(variant),
    }

    solution_files = {
        "src/ValidatorSetRegistry.sol": _render_validator_registry(variant, buggy=False),
        "src/MultiRewardDistributor.sol": _render_reward_distributor(variant, buggy=False),
        "src/VestingStakeEscrow.sol": _render_vesting_escrow(variant, buggy=False),
        "src/LiquidStakingVault.sol": _render_staking_vault(variant, buggy=False),
    }

    verifier_files = {
        "StakingSecurity.t.sol": sec_sol,
        "StakingInvariant.t.sol": inv_sol,
    }

    editable_paths = (
        "src/LiquidStakingVault.sol",
        "src/ValidatorSetRegistry.sol",
        "src/MultiRewardDistributor.sol",
        "src/VestingStakeEscrow.sol",
        "src/UnderlyingValidatorPool.sol",
        "src/StakingDelegationRouter.sol",
        "src/StakingComplianceRegistry.sol",
        "src/StakingOutflowGuard.sol",
        "src/StakingTelemetryLens.sol",
        "src/StakingMathLib.sol",
    )

    p2p = (
        "StakingProtocolTest::test_smokeStakeUnbondAndClaim",
        "StakingProtocolTest::test_smokeVestingAndLens",
    )
    f2p = sec_ids + ("StakingInvariantTest::invariant_stakingCustodyAndAccounting",)

    return GeneratedTaskBundle(
        variant=variant,
        suite=suite,
        difficulty="medium" if variant.tier == 1 else "hard",
        prompt=_render_prompt(variant),
        editable_paths=editable_paths,
        pass_to_pass=p2p,
        fail_to_pass=f2p,
        required_baseline_failures=sec_ids,
        repo_files=repo_files,
        verifier_files=verifier_files,
        solution_files=solution_files,
    )
