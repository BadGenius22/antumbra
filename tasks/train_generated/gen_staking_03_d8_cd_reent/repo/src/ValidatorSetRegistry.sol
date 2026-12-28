// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./StakingAccessControl.sol";
import "./StakingMathLib.sol";

contract ValidatorSetRegistry {
    using StakingMathLib for uint256;

    struct ValidatorInfo {
        bool exists;
        bool active;
        bool slashed;
        uint256 delegatedAssets;
        uint256 commissionBps;
        address operator;
    }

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

    modifier onlyAdmin() {
        require(
            accessControl.hasRole(accessControl.VALIDATOR_ADMIN_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_VAL_ADMIN"
        );
        _;
    }

    modifier onlyVault() {
        require(msg.sender == stakingVault, "ONLY_VAULT");
        _;
    }

    constructor(address accessControl_) {
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = StakingAccessControl(accessControl_);
        maxValidatorShareBps = 4500;
    }

    function setStakingVault(address vault_) external onlyAdmin {
        require(vault_ != address(0), "ZERO_VAULT");
        stakingVault = vault_;
        emit VaultBound(vault_);
    }

    function setMaxValidatorShareBps(uint256 nextBps) external onlyAdmin {
        require(nextBps >= 1_000 && nextBps <= StakingMathLib.BPS, "INVALID_CAP");
        maxValidatorShareBps = nextBps;
        emit MaxValidatorShareUpdated(nextBps);
    }

    function addValidator(uint256 validatorId, address operator, uint256 commissionBps) external onlyAdmin {
        require(validatorId > 0 && operator != address(0), "INVALID_VAL");
        require(!validators[validatorId].exists, "ALREADY_EXISTS");
        require(commissionBps <= 2_500, "COMM_TOO_HIGH");
        validators[validatorId] = ValidatorInfo({
            exists: true,
            active: true,
            slashed: false,
            delegatedAssets: 0,
            commissionBps: commissionBps,
            operator: operator
        });
        validatorIds.push(validatorId);
        validatorCount += 1;
        emit ValidatorAdded(validatorId, operator, commissionBps);
    }

    function setValidatorActive(uint256 validatorId, bool active) external onlyAdmin {
        require(validators[validatorId].exists, "UNKNOWN_VAL");
        validators[validatorId].active = active;
        emit ValidatorActiveUpdated(validatorId, active);
    }

    function markValidatorSlashed(uint256 validatorId) external onlyAdmin {
        require(validators[validatorId].exists, "UNKNOWN_VAL");
        validators[validatorId].slashed = true;
        validators[validatorId].active = false;
        emit ValidatorSlashedMarked(validatorId);
    }

    function canAcceptDeposit(uint256 validatorId, uint256 addedAmount) public view returns (bool) {
        ValidatorInfo storage info = validators[validatorId];
        if (!info.exists || !info.active || info.slashed) return false;
        uint256 nextTotal = totalDelegatedAcrossValidators + addedAmount;
        if (nextTotal == 0) return true;
        // Allow initial bootstrap when totalDelegatedAcrossValidators == 0 only if <= cap once multiple validators exist.
        uint256 nextVal = info.delegatedAssets + addedAmount;
        if (validatorCount <= 1) return true;
        return nextVal * StakingMathLib.BPS <= nextTotal * maxValidatorShareBps;
    }

    function selectNextValidator(uint256 addedAmount) external view returns (uint256 selected) {
        uint256 bestStake = type(uint256).max;
        for (uint256 i = 0; i < validatorIds.length; i++) {
            uint256 vid = validatorIds[i];
            ValidatorInfo storage info = validators[vid];
            if (!info.active || info.slashed) continue;
            if (info.delegatedAssets < bestStake && canAcceptDeposit(vid, addedAmount)) {
                bestStake = info.delegatedAssets;
                selected = vid;
            }
        }
        // Fallback to lowest-stake active validator during initial multi-validator bootstrap.
        if (selected == 0) {
            for (uint256 i = 0; i < validatorIds.length; i++) {
                uint256 vid = validatorIds[i];
                ValidatorInfo storage info = validators[vid];
                if (!info.active || info.slashed) continue;
                if (info.delegatedAssets < bestStake) {
                    bestStake = info.delegatedAssets;
                    selected = vid;
                }
            }
        }
        require(selected != 0, "NO_ACTIVE_VALIDATOR");
    }

    function recordDelegation(uint256 validatorId, uint256 amount) external onlyVault {
        validators[validatorId].delegatedAssets += amount;
        totalDelegatedAcrossValidators += amount;
    }

    function recordUnbond(uint256 validatorId, uint256 amount) external onlyVault {
        ValidatorInfo storage info = validators[validatorId];
        require(info.delegatedAssets >= amount, "EXCEEDS_VAL_STAKE");
        info.delegatedAssets -= amount;
        totalDelegatedAcrossValidators -= amount;
    }

    function getValidator(uint256 validatorId) external view returns (ValidatorInfo memory) {
        return validators[validatorId];
    }
}
