// SPDX-License-Identifier: MIT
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
