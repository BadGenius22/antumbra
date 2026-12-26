// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title BridgeAccountingLib
/// @notice Pure accounting helpers for bridge pool solvency, fee rounding, and quota utilization.
library BridgeAccountingLib {
    uint256 internal constant BPS = 10_000;
    uint256 internal constant WAD = 1e18;

    function feeUp(uint256 grossAmount, uint256 feeBps) internal pure returns (uint256) {
        if (grossAmount == 0 || feeBps == 0) return 0;
        return (grossAmount * feeBps + BPS - 1) / BPS;
    }

    function feeDown(uint256 grossAmount, uint256 feeBps) internal pure returns (uint256) {
        return (grossAmount * feeBps) / BPS;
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

    function utilizationBps(uint256 inFlight, uint256 limit) internal pure returns (uint256) {
        if (limit == 0) return 0;
        uint256 pct = (inFlight * BPS) / limit;
        return pct > BPS ? BPS : pct;
    }

    function solvencyCoverageBps(uint256 poolBalance, uint256 totalObligations) internal pure returns (uint256) {
        if (totalObligations == 0) return BPS;
        return (poolBalance * BPS) / totalObligations;
    }

    function surplusBalance(uint256 rawBalance, uint256 reservedAmount) internal pure returns (uint256) {
        if (rawBalance <= reservedAmount) return 0;
        return rawBalance - reservedAmount;
    }

    function headroomRatioWad(uint256 available, uint256 limit) internal pure returns (uint256) {
        if (limit == 0) return WAD;
        uint256 ratio = (available * WAD) / limit;
        return ratio > WAD ? WAD : ratio;
    }

    function splitFeeAndNetUp(uint256 grossAmount, uint256 feeBps) internal pure returns (uint256 net, uint256 fee) {
        fee = feeUp(grossAmount, feeBps);
        if (fee > grossAmount) {
            fee = grossAmount;
        }
        net = grossAmount - fee;
    }

    function bpsPortion(uint256 amount, uint256 bps) internal pure returns (uint256) {
        return (amount * bps) / BPS;
    }

    function isSolvent(uint256 rawBalance, uint256 lockedPrincipal, uint256 accruedFees) internal pure returns (bool) {
        return rawBalance >= lockedPrincipal + accruedFees;
    }
}
