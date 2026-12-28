// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

library SettlementMathLib {
    uint256 internal constant WAD = 1e18;
    uint256 internal constant RAY = 1e27;
    uint256 internal constant BPS = 10_000;

    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    function max(uint256 a, uint256 b) internal pure returns (uint256) {
        return a > b ? a : b;
    }

    function absDiff(uint256 a, uint256 b) internal pure returns (uint256) {
        return a >= b ? a - b : b - a;
    }

    function clamp(uint256 value, uint256 lo, uint256 hi) internal pure returns (uint256) {
        if (value < lo) return lo;
        if (value > hi) return hi;
        return value;
    }

    function mulDivDown(uint256 x, uint256 y, uint256 denom) internal pure returns (uint256) {
        require(denom > 0, "DIV_ZERO");
        return (x * y) / denom;
    }

    function mulDivUp(uint256 x, uint256 y, uint256 denom) internal pure returns (uint256) {
        require(denom > 0, "DIV_ZERO");
        uint256 prod = x * y;
        if (prod == 0) return 0;
        return ((prod - 1) / denom) + 1;
    }

    function wmulDown(uint256 x, uint256 y) internal pure returns (uint256) {
        return (x * y) / WAD;
    }

    function wmulUp(uint256 x, uint256 y) internal pure returns (uint256) {
        return mulDivUp(x, y, WAD);
    }

    function wdivDown(uint256 x, uint256 y) internal pure returns (uint256) {
        require(y > 0, "DIV_ZERO");
        return (x * WAD) / y;
    }

    function wdivUp(uint256 x, uint256 y) internal pure returns (uint256) {
        return mulDivUp(x, WAD, y);
    }

    function bpsMulDown(uint256 amount, uint256 bps) internal pure returns (uint256) {
        return (amount * bps) / BPS;
    }

    function bpsMulUp(uint256 amount, uint256 bps) internal pure returns (uint256) {
        return mulDivUp(amount, bps, BPS);
    }

    function scaleTo18(uint256 amount, uint8 decimals) internal pure returns (uint256) {
        if (decimals == 18) return amount;
        if (decimals < 18) return amount * (10 ** (18 - decimals));
        return amount / (10 ** (decimals - 18));
    }

    function scaleFrom18Down(uint256 amount18, uint8 decimals) internal pure returns (uint256) {
        if (decimals == 18) return amount18;
        if (decimals < 18) return amount18 / (10 ** (18 - decimals));
        return amount18 * (10 ** (decimals - 18));
    }

    function scaleFrom18Up(uint256 amount18, uint8 decimals) internal pure returns (uint256) {
        if (decimals == 18 || amount18 == 0) return amount18;
        if (decimals < 18) {
            uint256 factor = 10 ** (18 - decimals);
            return ((amount18 - 1) / factor) + 1;
        }
        return amount18 * (10 ** (decimals - 18));
    }

    function withinDeviationBps(uint256 a, uint256 b, uint256 maxDevBps) internal pure returns (bool) {
        if (a == 0 || b == 0) return false;
        uint256 diff = absDiff(a, b);
        uint256 refVal = min(a, b);
        return diff * BPS <= refVal * maxDevBps;
    }

    function toInt256(uint256 x) internal pure returns (int256) {
        require(x <= uint256(type(int256).max), "INT256_OVERFLOW");
        return int256(x);
    }

    function absInt256(int256 x) internal pure returns (uint256) {
        require(x != type(int256).min, "INT256_MIN");
        return x >= 0 ? uint256(x) : uint256(-x);
    }
}
