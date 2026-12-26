// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title InterestRateLib
/// @notice Linear per-second borrow index accrual and WAD scaling helpers.
library InterestRateLib {
    uint256 internal constant WAD = 1e18;
    uint256 internal constant BPS = 10_000;
    uint256 internal constant SECONDS_PER_YEAR = 365 days;

    function nextBorrowIndex(uint256 currentIndex, uint256 aprBps, uint256 elapsed) internal pure returns (uint256) {
        if (elapsed == 0 || aprBps == 0) return currentIndex;
        uint256 factor = (aprBps * elapsed * WAD) / (BPS * SECONDS_PER_YEAR);
        return (currentIndex * (WAD + factor)) / WAD;
    }

    function toUnderlyingUp(uint256 scaled, uint256 index) internal pure returns (uint256) {
        if (scaled == 0) return 0;
        return (scaled * index + WAD - 1) / WAD;
    }

    function toScaledUp(uint256 amount, uint256 index) internal pure returns (uint256) {
        if (amount == 0) return 0;
        return (amount * WAD + index - 1) / index;
    }

    function toScaledDown(uint256 amount, uint256 index) internal pure returns (uint256) {
        if (amount == 0) return 0;
        return (amount * WAD) / index;
    }
}
