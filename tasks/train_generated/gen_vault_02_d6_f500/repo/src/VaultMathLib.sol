// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title VaultMathLib
/// @notice Checked rounding helpers for vault share/asset conversions and fee computation.
library VaultMathLib {
    uint256 internal constant BPS = 10_000;

    function mulDivDown(uint256 x, uint256 y, uint256 denominator) internal pure returns (uint256) {
        require(denominator > 0, "ZERO_DENOM");
        return (x * y) / denominator;
    }

    function mulDivUp(uint256 x, uint256 y, uint256 denominator) internal pure returns (uint256) {
        require(denominator > 0, "ZERO_DENOM");
        uint256 prod = x * y;
        if (prod == 0) return 0;
        return (prod - 1) / denominator + 1;
    }

    function applyBpsUp(uint256 amount, uint256 bps) internal pure returns (uint256) {
        if (amount == 0 || bps == 0) return 0;
        return (amount * bps + BPS - 1) / BPS;
    }

    function applyBpsDown(uint256 amount, uint256 bps) internal pure returns (uint256) {
        return (amount * bps) / BPS;
    }
}
