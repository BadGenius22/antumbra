// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./PerpMathLib.sol";

contract MarginRiskValidator {
    uint256 public immutable initialMarginBps;
    uint256 public immutable maintenanceMarginBps;

    constructor() {
        initialMarginBps = 1200;
        maintenanceMarginBps = 600;
    }

    function unrealizedPnl18(
        int256 size18,
        uint256 entryPrice18,
        uint256 markPrice18
    ) public pure returns (int256) {
        if (size18 == 0) return 0;
        int256 priceDiff = int256(markPrice18) - int256(entryPrice18);
        return (size18 * priceDiff) / int256(PerpMathLib.WAD);
    }

    function checkInitialMargin(
        int256 currentSize18,
        int256 newSize18,
        uint256 markPrice18,
        int256 equity18
    ) external view returns (bool) {
        uint256 absChecked = PerpMathLib.absInt256(currentSize18);
        uint256 notional18 = PerpMathLib.wmulUp(absChecked, markPrice18);
        uint256 requiredIm18 = PerpMathLib.bpsMulUp(notional18, initialMarginBps);
        return equity18 >= int256(requiredIm18);
    }

    function isLiquidatable(
        int256 size18,
        uint256 markPrice18,
        int256 equity18
    ) external view returns (bool) {
        if (size18 == 0) return false;
        uint256 absSize = PerpMathLib.absInt256(size18);
        uint256 notional18 = PerpMathLib.wmulUp(absSize, markPrice18);
        uint256 requiredMm18 = PerpMathLib.bpsMulUp(notional18, maintenanceMarginBps);
        return equity18 < int256(requiredMm18);
    }
}
