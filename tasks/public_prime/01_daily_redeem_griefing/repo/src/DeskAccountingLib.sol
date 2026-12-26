// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title DeskAccountingLib
/// @notice Pure reserve coverage, liquidity shortfall, and fee rounding math for the redemption desk.
library DeskAccountingLib {
    uint256 internal constant BPS = 10_000;
    uint256 internal constant WAD = 1e18;

    function coverageRatioBps(uint256 totalReserve, uint256 totalLiability) internal pure returns (uint256) {
        if (totalLiability == 0) return BPS;
        return (totalReserve * BPS) / totalLiability;
    }

    function liquidSurplus(uint256 liquidBalance, uint256 reservedLiability) internal pure returns (uint256) {
        if (liquidBalance <= reservedLiability) return 0;
        return liquidBalance - reservedLiability;
    }

    function liquidityShortfall(uint256 liquidBalance, uint256 requiredLiability) internal pure returns (uint256) {
        if (liquidBalance >= requiredLiability) return 0;
        return requiredLiability - liquidBalance;
    }

    function feeAmountUp(uint256 grossAmount, uint256 feeBps) internal pure returns (uint256) {
        if (grossAmount == 0 || feeBps == 0) return 0;
        return (grossAmount * feeBps + BPS - 1) / BPS;
    }

    function feeAmountDown(uint256 grossAmount, uint256 feeBps) internal pure returns (uint256) {
        return (grossAmount * feeBps) / BPS;
    }

    function minValue(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    function maxValue(uint256 a, uint256 b) internal pure returns (uint256) {
        return a > b ? a : b;
    }

    function utilizationWad(uint256 deployed, uint256 totalAssets) internal pure returns (uint256) {
        if (totalAssets == 0) return 0;
        return (deployed * WAD) / totalAssets;
    }

    function weightedAverageAge(
        uint256 totalAgeWeighted,
        uint256 totalWeight
    ) internal pure returns (uint256) {
        if (totalWeight == 0) return 0;
        return totalAgeWeighted / totalWeight;
    }

    function capUtilizationBps(uint256 usedToday, uint256 dailyCap) internal pure returns (uint256) {
        if (dailyCap == 0) return BPS;
        uint256 pct = (usedToday * BPS) / dailyCap;
        return pct > BPS ? BPS : pct;
    }

    function netAfterFeeUp(uint256 grossAmount, uint256 feeBps) internal pure returns (uint256 net, uint256 fee) {
        fee = feeAmountUp(grossAmount, feeBps);
        if (fee > grossAmount) {
            fee = grossAmount;
        }
        net = grossAmount - fee;
    }

    function safeSub(uint256 a, uint256 b) internal pure returns (uint256) {
        return a > b ? a - b : 0;
    }

    function bpsOf(uint256 base, uint256 bps) internal pure returns (uint256) {
        return (base * bps) / BPS;
    }

    function scaleToWad(uint256 amount, uint8 decimals) internal pure returns (uint256) {
        if (decimals == 18) return amount;
        if (decimals < 18) return amount * (10 ** (18 - decimals));
        return amount / (10 ** (decimals - 18));
    }

    function scaleFromWad(uint256 wadAmount, uint8 decimals) internal pure returns (uint256) {
        if (decimals == 18) return wadAmount;
        if (decimals < 18) return wadAmount / (10 ** (18 - decimals));
        return wadAmount * (10 ** (decimals - 18));
    }

    function projectedReserveAfterOutflow(
        uint256 currentLiquid,
        uint256 pendingQueued,
        uint256 proposedOutflow
    ) internal pure returns (bool solvent, uint256 postSurplus) {
        uint256 required = pendingQueued + proposedOutflow;
        if (currentLiquid < required) {
            return (false, 0);
        }
        return (true, currentLiquid - required);
    }
}
