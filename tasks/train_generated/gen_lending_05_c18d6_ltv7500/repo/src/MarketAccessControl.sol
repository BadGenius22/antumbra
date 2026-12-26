// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title MarketAccessControl
/// @notice Governance and guardian pause controls for LendingMarket.
contract MarketAccessControl {
    address public owner;
    bool public borrowPaused;
    mapping(address => bool) public isGuardian;

    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event GuardianUpdated(address indexed guardian, bool allowed);
    event BorrowPauseUpdated(bool paused);

    modifier onlyOwner() {
        require(msg.sender == owner, "ONLY_OWNER");
        _;
    }

    modifier onlyGuardian() {
        require(msg.sender == owner || isGuardian[msg.sender], "ONLY_GUARDIAN");
        _;
    }

    constructor() {
        owner = msg.sender;
        isGuardian[msg.sender] = true;
    }

    function transferOwnership(address nextOwner) external onlyOwner {
        require(nextOwner != address(0), "ZERO_OWNER");
        address prev = owner;
        owner = nextOwner;
        emit OwnershipTransferred(prev, nextOwner);
    }

    function setGuardian(address guardian, bool allowed) external onlyOwner {
        require(guardian != address(0), "ZERO_GUARDIAN");
        isGuardian[guardian] = allowed;
        emit GuardianUpdated(guardian, allowed);
    }

    function setBorrowPaused(bool paused) external onlyGuardian {
        borrowPaused = paused;
        emit BorrowPauseUpdated(paused);
    }
}
