// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title VaultAccessControl
/// @notice Role registry separating governance, strategy operators, and emergency guardians.
contract VaultAccessControl {
    address public owner;
    bool public paused;

    mapping(address => bool) public isOperator;
    mapping(address => bool) public isGuardian;

    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event OperatorUpdated(address indexed account, bool allowed);
    event GuardianUpdated(address indexed account, bool allowed);
    event PauseUpdated(bool paused);

    modifier onlyOwner() {
        require(msg.sender == owner, "ONLY_OWNER");
        _;
    }

    modifier onlyOperator() {
        require(msg.sender == owner || isOperator[msg.sender], "ONLY_OPERATOR");
        _;
    }

    modifier onlyGuardian() {
        require(msg.sender == owner || isGuardian[msg.sender], "ONLY_GUARDIAN");
        _;
    }

    constructor() {
        owner = msg.sender;
        isOperator[msg.sender] = true;
        isGuardian[msg.sender] = true;
    }

    function transferOwnership(address nextOwner) external onlyOwner {
        require(nextOwner != address(0), "ZERO_OWNER");
        address prev = owner;
        owner = nextOwner;
        emit OwnershipTransferred(prev, nextOwner);
    }

    function setOperator(address account, bool allowed) external onlyOwner {
        require(account != address(0), "ZERO_ACCOUNT");
        isOperator[account] = allowed;
        emit OperatorUpdated(account, allowed);
    }

    function setGuardian(address account, bool allowed) external onlyOwner {
        require(account != address(0), "ZERO_ACCOUNT");
        isGuardian[account] = allowed;
        emit GuardianUpdated(account, allowed);
    }

    function setPaused(bool nextPaused) external onlyGuardian {
        paused = nextPaused;
        emit PauseUpdated(nextPaused);
    }
}
