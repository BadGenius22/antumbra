// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";

/// @notice Underlying staking backend with a single cooldown slot per (validatorId, delegator).
/// Calling unstake() again while a cooldown is still pending resets the cooldown timer for the full pending amount.
contract UnderlyingValidatorPool {
    MockERC20 public immutable stakeToken;
    uint256 public immutable cooldownDuration;

    struct CooldownSlot {
        uint256 amount;
        uint256 readyAt;
    }

    mapping(uint256 => mapping(address => uint256)) public delegatedStake;
    mapping(uint256 => mapping(address => CooldownSlot)) public cooldownSlots;
    mapping(uint256 => bool) public isValidatorSlashed;

    event Delegated(uint256 indexed validatorId, address indexed delegator, uint256 amount);
    event UnstakeInitiated(uint256 indexed validatorId, address indexed delegator, uint256 amount, uint256 totalCooling, uint256 readyAt);
    event UnstakeWithdrawn(uint256 indexed validatorId, address indexed delegator, uint256 amount);
    event ValidatorSlashed(uint256 indexed validatorId);

    constructor(address stakeToken_) {
        stakeToken = MockERC20(stakeToken_);
        cooldownDuration = 1814400;
    }

    function slashValidator(uint256 validatorId) external {
        isValidatorSlashed[validatorId] = true;
        emit ValidatorSlashed(validatorId);
    }

    function delegate(uint256 validatorId, uint256 amount) external {
        require(!isValidatorSlashed[validatorId], "VALIDATOR_SLASHED");
        require(amount > 0, "ZERO_AMOUNT");
        require(stakeToken.transferFrom(msg.sender, address(this), amount), "TRANSFER_FAIL");
        delegatedStake[validatorId][msg.sender] += amount;
        emit Delegated(validatorId, msg.sender, amount);
    }

    function unstake(uint256 validatorId, uint256 amount) external {
        require(!isValidatorSlashed[validatorId], "VALIDATOR_SLASHED");
        require(amount > 0, "ZERO_AMOUNT");
        require(delegatedStake[validatorId][msg.sender] >= amount, "INSUFFICIENT_DELEGATED");
        delegatedStake[validatorId][msg.sender] -= amount;
        CooldownSlot storage slot = cooldownSlots[validatorId][msg.sender];
        slot.amount += amount;
        slot.readyAt = block.timestamp + cooldownDuration;
        emit UnstakeInitiated(validatorId, msg.sender, amount, slot.amount, slot.readyAt);
    }

    function withdrawMatured(uint256 validatorId, address receiver) external returns (uint256 outAmount) {
        CooldownSlot storage slot = cooldownSlots[validatorId][msg.sender];
        require(slot.amount > 0, "NO_COOLING");
        require(block.timestamp >= slot.readyAt, "COOLDOWN_NOT_READY");
        outAmount = slot.amount;
        slot.amount = 0;
        slot.readyAt = 0;
        require(stakeToken.transfer(receiver, outAmount), "TRANSFER_FAIL");
        emit UnstakeWithdrawn(validatorId, msg.sender, outAmount);
    }
}
