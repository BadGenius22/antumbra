// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title CreditMathLib
/// @notice Deterministic fixed-point, basis-point, and virtual-share rounding arithmetic for credit markets.
library CreditMathLib {
    uint256 internal constant WAD = 1e18;
    uint256 internal constant BPS = 10_000;
    uint256 internal constant VIRTUAL_SHARES = 1_000_000;
    uint256 internal constant VIRTUAL_ASSETS = 1;

    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    function max(uint256 a, uint256 b) internal pure returns (uint256) {
        return a > b ? a : b;
    }

    function mulDivDown(uint256 x, uint256 y, uint256 denominator) internal pure returns (uint256) {
        require(denominator > 0, "DIV_BY_ZERO");
        return (x * y) / denominator;
    }

    function mulDivUp(uint256 x, uint256 y, uint256 denominator) internal pure returns (uint256) {
        require(denominator > 0, "DIV_BY_ZERO");
        uint256 prod = x * y;
        if (prod == 0) {
            return 0;
        }
        return (prod - 1) / denominator + 1;
    }

    function convertToDebtSharesUp(uint256 assets, uint256 totalAssets, uint256 totalShares)
        internal
        pure
        returns (uint256)
    {
        return mulDivUp(assets, totalShares + VIRTUAL_SHARES, totalAssets + VIRTUAL_ASSETS);
    }

    function convertToDebtSharesDown(uint256 assets, uint256 totalAssets, uint256 totalShares)
        internal
        pure
        returns (uint256)
    {
        return mulDivDown(assets, totalShares + VIRTUAL_SHARES, totalAssets + VIRTUAL_ASSETS);
    }

    function convertToDebtAssetsUp(uint256 shares, uint256 totalAssets, uint256 totalShares)
        internal
        pure
        returns (uint256)
    {
        return mulDivUp(shares, totalAssets + VIRTUAL_ASSETS, totalShares + VIRTUAL_SHARES);
    }

    function convertToDebtAssetsDown(uint256 shares, uint256 totalAssets, uint256 totalShares)
        internal
        pure
        returns (uint256)
    {
        return mulDivDown(shares, totalAssets + VIRTUAL_ASSETS, totalShares + VIRTUAL_SHARES);
    }

    function toValue18Down(uint256 amount, uint256 price18, uint8 tokenDecimals) internal pure returns (uint256) {
        require(tokenDecimals <= 18, "DECIMALS_TOO_HIGH");
        uint256 scale = 10 ** tokenDecimals;
        return mulDivDown(amount, price18, scale);
    }

    function fromValue18Down(uint256 value18, uint256 price18, uint8 tokenDecimals) internal pure returns (uint256) {
        require(price18 > 0 && tokenDecimals <= 18, "INVALID_PRICE_OR_DEC");
        uint256 scale = 10 ** tokenDecimals;
        return mulDivDown(value18, scale, price18);
    }

    function fromValue18Up(uint256 value18, uint256 price18, uint8 tokenDecimals) internal pure returns (uint256) {
        require(price18 > 0 && tokenDecimals <= 18, "INVALID_PRICE_OR_DEC");
        uint256 scale = 10 ** tokenDecimals;
        return mulDivUp(value18, scale, price18);
    }

    function healthFactorWad(uint256 collateralValue18, uint256 thresholdBps, uint256 debtValue18)
        internal
        pure
        returns (uint256)
    {
        if (debtValue18 == 0) {
            return type(uint256).max;
        }
        uint256 weightedCollateral = mulDivDown(collateralValue18, thresholdBps, BPS);
        return mulDivDown(weightedCollateral, WAD, debtValue18);
    }

    function utilizationBps(uint256 borrowed, uint256 limit) internal pure returns (uint256) {
        if (limit == 0) {
            return 0;
        }
        uint256 util = mulDivDown(borrowed, BPS, limit);
        return util > BPS ? BPS : util;
    }
}
