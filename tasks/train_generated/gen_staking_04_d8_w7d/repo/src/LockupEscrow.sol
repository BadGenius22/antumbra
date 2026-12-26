// SPDX-License-Identifier: MIT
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
