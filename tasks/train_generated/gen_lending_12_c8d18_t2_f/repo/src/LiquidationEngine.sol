// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./LendingMathLib.sol";

contract LiquidationEngine {
    using LendingMathLib for uint256;

    uint256 public constant MAX_SAFE_DEBT_PER_COLL_WAD = 15e17;

    struct LiquidationParams {
        uint256 borrowerDebt;
        uint256 borrowerColl;
        uint256 requestedRepay;
        uint256 collPrice18;
        uint256 debtPrice18;
        uint8 collDec;
        uint8 debtDec;
        uint256 liqThresholdBps;
        uint256 liqBonusBps;
        uint256 closeFactorBps;
    }

    struct LiquidationQuote {
        uint256 actualRepayDebt;
        uint256 seizedCollateral;
        uint256 badDebtToWriteOff;
    }

    function quoteLiquidation(LiquidationParams calldata p) external pure returns (LiquidationQuote memory q) {
        require(p.borrowerDebt > 0, "NO_DEBT");
        uint256 collUsd18 = LendingMathLib.wmulDown(LendingMathLib.scaleTo18(p.borrowerColl, p.collDec), p.collPrice18);
        uint256 debtUsd18 = LendingMathLib.wmulUp(LendingMathLib.scaleTo18(p.borrowerDebt, p.debtDec), p.debtPrice18);
        uint256 liqLimitUsd18 = LendingMathLib.bpsMulDown(collUsd18, p.liqThresholdBps);
        require(debtUsd18 > liqLimitUsd18, "POSITION_HEALTHY");

        uint256 debtPerCollWad = collUsd18 > 0 ? LendingMathLib.wdivUp(debtUsd18, collUsd18) : type(uint256).max;
        require(debtPerCollWad <= MAX_SAFE_DEBT_PER_COLL_WAD, "SAFETY_CAP_EXCEEDED");

        uint256 repayAmt = _computeRepayAmount(p.borrowerDebt, p.requestedRepay, p.closeFactorBps, debtUsd18 >= collUsd18);
        uint256 seizeColl = _computeSeizeCollateral(repayAmt, p.collPrice18, p.debtPrice18, p.collDec, p.debtDec, p.liqBonusBps);

        if (seizeColl >= p.borrowerColl) {
            q.seizedCollateral = p.borrowerColl;
            uint256 maxCoveredUsd18 = LendingMathLib.mulDivDown(collUsd18, LendingMathLib.BPS, LendingMathLib.BPS + p.liqBonusBps);
            uint256 coveredDebt = LendingMathLib.scaleFrom18Down(LendingMathLib.wdivDown(maxCoveredUsd18, p.debtPrice18), p.debtDec);
            q.actualRepayDebt = coveredDebt < repayAmt ? coveredDebt : repayAmt;
            q.badDebtToWriteOff = p.borrowerDebt - q.actualRepayDebt;
        } else {
            q.actualRepayDebt = repayAmt;
            q.seizedCollateral = seizeColl;
            q.badDebtToWriteOff = 0;
        }
    }

    function _computeRepayAmount(
        uint256 borrowerDebt,
        uint256 requestedRepay,
        uint256 closeFactorBps,
        bool underwater
    ) internal pure returns (uint256 repayAmt) {
        uint256 maxRepay = underwater ? borrowerDebt : LendingMathLib.bpsMulUp(borrowerDebt, closeFactorBps);
        if (maxRepay == 0) maxRepay = borrowerDebt;
        repayAmt = requestedRepay > maxRepay ? maxRepay : requestedRepay;
        if (repayAmt > borrowerDebt) repayAmt = borrowerDebt;
        require(repayAmt > 0, "ZERO_REPAY");
    }

    function _computeSeizeCollateral(
        uint256 repayAmt,
        uint256 collPrice18,
        uint256 debtPrice18,
        uint8 collDec,
        uint8 debtDec,
        uint256 liqBonusBps
    ) internal pure returns (uint256) {
        uint256 repayUsd18 = LendingMathLib.wmulUp(LendingMathLib.scaleTo18(repayAmt, debtDec), debtPrice18);
        uint256 seizeUsd18 = LendingMathLib.bpsMulUp(repayUsd18, LendingMathLib.BPS + liqBonusBps);
        uint256 rawSeize18 = LendingMathLib.wdivDown(seizeUsd18, collPrice18);
        return LendingMathLib.scaleFrom18Down(rawSeize18, collDec);
    }
}
