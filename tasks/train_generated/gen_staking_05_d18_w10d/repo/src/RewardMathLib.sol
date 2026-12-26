// SPDX-License-Identifier: MIT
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
