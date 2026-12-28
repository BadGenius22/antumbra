// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title VaultMathLib
/// @notice Pure fixed-point WAD/BPS math, share conversion, and change-rate helpers.
library VaultMathLib {
    uint256 internal constant WAD = 1e18;
    uint256 internal constant BPS = 10_000;
    uint256 internal constant SECONDS_PER_YEAR = 365 days;

    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    function max(uint256 a, uint256 b) internal pure returns (uint256) {
        return a > b ? a : b;
    }

    function zeroFloorSub(uint256 a, uint256 b) internal pure returns (uint256) {
        return a > b ? a - b : 0;
    }

    function absDiff(uint256 a, uint256 b) internal pure returns (uint256) {
        return a >= b ? a - b : b - a;
    }

    function mulDivDown(uint256 x, uint256 y, uint256 denom) internal pure returns (uint256) {
        require(denom > 0, "DIV_ZERO");
        return (x * y) / denom;
    }

    function mulDivUp(uint256 x, uint256 y, uint256 denom) internal pure returns (uint256) {
        require(denom > 0, "DIV_ZERO");
        if (x == 0 || y == 0) return 0;
        return ((x * y) - 1) / denom + 1;
    }

    function convertToSharesDown(
        uint256 assets,
        uint256 totalAssets,
        uint256 totalSupply
    ) internal pure returns (uint256) {
        if (assets == 0) return 0;
        if (totalSupply == 0 || totalAssets == 0) return assets;
        return (assets * totalSupply) / totalAssets;
    }

    function convertToAssetsDown(
        uint256 shares,
        uint256 totalAssets,
        uint256 totalSupply
    ) internal pure returns (uint256) {
        if (shares == 0 || totalSupply == 0 || totalAssets == 0) return 0;
        return (shares * totalAssets) / totalSupply;
    }

    function sharePriceWad(uint256 totalAssets, uint256 totalSupply) internal pure returns (uint256) {
        if (totalSupply == 0) return WAD;
        return (totalAssets * WAD) / totalSupply;
    }

    function collateralRatioBps(uint256 totalAssets, uint256 totalSupply) internal pure returns (uint256) {
        if (totalSupply == 0) return BPS;
        return (totalAssets * BPS) / totalSupply;
    }

    function withinChangeBps(uint256 oldVal, uint256 newVal, uint256 maxChangeBps) internal pure returns (bool) {
        if (oldVal == 0) return true;
        uint256 diff = absDiff(oldVal, newVal);
        return diff * BPS <= oldVal * maxChangeBps;
    }
}
