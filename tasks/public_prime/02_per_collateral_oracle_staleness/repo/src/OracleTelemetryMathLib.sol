// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title OracleTelemetryMathLib
/// @notice Pure oracle math helpers for deviation spreads, median selection, and decimal scaling.
library OracleTelemetryMathLib {
    uint256 internal constant BPS = 10_000;
    uint256 internal constant WAD = 1e18;

    function absDiff(uint256 a, uint256 b) internal pure returns (uint256) {
        return a >= b ? a - b : b - a;
    }

    function deviationBps(uint256 priceA, uint256 priceB) internal pure returns (uint256) {
        if (priceB == 0) return type(uint256).max;
        return (absDiff(priceA, priceB) * BPS) / priceB;
    }

    function withinDeviationBps(uint256 priceA, uint256 priceB, uint256 maxBps) internal pure returns (bool) {
        if (priceA == 0 || priceB == 0) return false;
        return absDiff(priceA, priceB) * BPS <= priceB * maxBps;
    }

    function median3(uint256 a, uint256 b, uint256 c) internal pure returns (uint256) {
        if ((a >= b && a <= c) || (a <= b && a >= c)) return a;
        if ((b >= a && b <= c) || (b <= a && b >= c)) return b;
        return c;
    }

    function normalizeAnswer18(int256 answer, uint8 feedDecimals) internal pure returns (uint256) {
        require(answer > 0, "INVALID_PRICE");
        uint256 raw = uint256(answer);
        if (feedDecimals < 18) return raw * (10 ** (18 - feedDecimals));
        if (feedDecimals > 18) return raw / (10 ** (feedDecimals - 18));
        return raw;
    }

    function ageUtilizationBps(uint256 age, uint256 maxStaleness) internal pure returns (uint256) {
        if (maxStaleness == 0) return BPS;
        uint256 pct = (age * BPS) / maxStaleness;
        return pct > BPS ? BPS : pct;
    }

    function isWithinBounds(uint256 price18, uint256 minPrice18, uint256 maxPrice18) internal pure returns (bool) {
        if (price18 == 0) return false;
        if (minPrice18 > 0 && price18 < minPrice18) return false;
        if (maxPrice18 > 0 && price18 > maxPrice18) return false;
        return true;
    }

    function weightedPrice18(
        uint256 priceA,
        uint256 weightA,
        uint256 priceB,
        uint256 weightB
    ) internal pure returns (uint256) {
        uint256 totalWeight = weightA + weightB;
        require(totalWeight > 0, "ZERO_WEIGHT");
        return (priceA * weightA + priceB * weightB) / totalWeight;
    }

    function safeSub(uint256 a, uint256 b) internal pure returns (uint256) {
        return a > b ? a - b : 0;
    }

    function minValue(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    function maxValue(uint256 a, uint256 b) internal pure returns (uint256) {
        return a > b ? a : b;
    }

    function applyHaircutBps(uint256 price18, uint256 haircutBps) internal pure returns (uint256) {
        require(haircutBps <= BPS, "INVALID_HAIRCUT");
        return (price18 * (BPS - haircutBps)) / BPS;
    }

    function applyPremiumBps(uint256 price18, uint256 premiumBps) internal pure returns (uint256) {
        return (price18 * (BPS + premiumBps)) / BPS;
    }

    function crossRate18(uint256 basePrice18, uint256 quotePrice18) internal pure returns (uint256) {
        require(basePrice18 > 0 && quotePrice18 > 0, "ZERO_PRICE");
        return (basePrice18 * WAD) / quotePrice18;
    }

    function collateralAmountFromUsd18(
        uint256 usd18,
        uint256 price18,
        uint8 collateralDecimals
    ) internal pure returns (uint256) {
        require(price18 > 0, "ZERO_PRICE");
        return (usd18 * (10 ** collateralDecimals)) / price18;
    }

    function usd18FromCollateralAmount(
        uint256 collateralAmount,
        uint256 price18,
        uint8 collateralDecimals
    ) internal pure returns (uint256) {
        return (collateralAmount * price18) / (10 ** collateralDecimals);
    }
}
