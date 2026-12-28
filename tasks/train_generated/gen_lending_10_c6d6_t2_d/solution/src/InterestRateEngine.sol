// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./LendingAccessControl.sol";
import "./LendingMathLib.sol";

contract InterestRateEngine {
    using LendingMathLib for uint256;

    uint256 public constant SECONDS_PER_YEAR = 365 days;

    LendingAccessControl public immutable accessControl;
    address public market;

    uint256 public baseAprBps;
    uint256 public slope1Bps;
    uint256 public slope2Bps;
    uint256 public kinkUtilizationBps;
    uint256 public reserveFactorBps;

    uint256 public borrowIndexWad;
    uint256 public supplyExchangePriceWad;
    uint256 public lastAccrualAt;
    uint256 public protocolReservesAccrued;

    event MarketBound(address indexed market);
    event RateCurveUpdated(uint256 baseAprBps, uint256 slope1Bps, uint256 slope2Bps, uint256 kinkBps);
    event InterestAccrued(uint256 elapsed, uint256 borrowRateBps, uint256 newBorrowIndexWad, uint256 newSupplyPriceWad);

    modifier onlyAdmin() {
        require(
            accessControl.hasRole(accessControl.RISK_ADMIN_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_RISK_ADMIN"
        );
        _;
    }

    modifier onlyMarket() {
        require(msg.sender == market, "ONLY_MARKET");
        _;
    }

    constructor(address accessControl_) {
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = LendingAccessControl(accessControl_);
        baseAprBps = 400;
        slope1Bps = 800;
        slope2Bps = 4_000;
        kinkUtilizationBps = 8_000;
        reserveFactorBps = 1_000;
        borrowIndexWad = LendingMathLib.WAD;
        supplyExchangePriceWad = LendingMathLib.WAD;
        lastAccrualAt = block.timestamp;
    }

    function setMarket(address market_) external onlyAdmin {
        require(market_ != address(0), "ZERO_MARKET");
        market = market_;
        emit MarketBound(market_);
    }

    function configureCurve(
        uint256 baseBps_,
        uint256 slope1Bps_,
        uint256 slope2Bps_,
        uint256 kinkBps_,
        uint256 reserveFactorBps_
    ) external onlyAdmin {
        require(kinkBps_ > 0 && kinkBps_ <= LendingMathLib.BPS, "INVALID_KINK");
        require(reserveFactorBps_ <= 5_000, "INVALID_RF");
        baseAprBps = baseBps_;
        slope1Bps = slope1Bps_;
        slope2Bps = slope2Bps_;
        kinkUtilizationBps = kinkBps_;
        reserveFactorBps = reserveFactorBps_;
        emit RateCurveUpdated(baseBps_, slope1Bps_, slope2Bps_, kinkBps_);
    }

    function currentBorrowAprBps(uint256 totalBorrows, uint256 totalLiquidity) public view returns (uint256) {
        if (totalLiquidity == 0 || totalBorrows == 0) return baseAprBps;
        uint256 utilBps = LendingMathLib.mulDivUp(totalBorrows, LendingMathLib.BPS, totalLiquidity);
        if (utilBps > LendingMathLib.BPS) utilBps = LendingMathLib.BPS;
        if (utilBps <= kinkUtilizationBps) {
            return baseAprBps + ((utilBps * slope1Bps) / kinkUtilizationBps);
        }
        uint256 excess = utilBps - kinkUtilizationBps;
        uint256 denom = LendingMathLib.BPS - kinkUtilizationBps;
        return baseAprBps + slope1Bps + (denom > 0 ? (excess * slope2Bps) / denom : 0);
    }

    function getInterestBearingRatioWad(uint256 ibShares, uint256 interestFreeAssets) public view returns (uint256) {
        uint256 ibUnderlying = LendingMathLib.wmulDown(ibShares, supplyExchangePriceWad);
        uint256 denom = ibUnderlying + interestFreeAssets;
        if (denom == 0) return LendingMathLib.WAD;
        return LendingMathLib.wdivDown(ibUnderlying, denom);
    }

    function accrue(
        uint256 totalBorrows,
        uint256 totalIbShares,
        uint256 totalIfAssets,
        uint256 idleCash
    ) external onlyMarket returns (uint256 interestEarned, uint256 ibCredited, uint256 reservesCredited) {
        uint256 elapsed = block.timestamp > lastAccrualAt ? block.timestamp - lastAccrualAt : 0;
        lastAccrualAt = block.timestamp;
        if (elapsed == 0 || totalBorrows == 0) {
            return (0, 0, 0);
        }

        uint256 aprBps = currentBorrowAprBps(totalBorrows, idleCash + totalBorrows);
        interestEarned = (totalBorrows * aprBps * elapsed) / (LendingMathLib.BPS * SECONDS_PER_YEAR);
        if (interestEarned == 0) {
            return (0, 0, 0);
        }

        uint256 factorWad = LendingMathLib.WAD + LendingMathLib.wdivDown(interestEarned, totalBorrows);
        borrowIndexWad = LendingMathLib.wmulUp(borrowIndexWad, factorWad);
        (ibCredited, reservesCredited) = _creditSuppliers(interestEarned, totalIbShares, totalIfAssets);
        emit InterestAccrued(elapsed, aprBps, borrowIndexWad, supplyExchangePriceWad);
    }

    function _creditSuppliers(
        uint256 interestEarned,
        uint256 totalIbShares,
        uint256 totalIfAssets
    ) internal returns (uint256, uint256) {
        if (interestEarned == 0 || totalIbShares == 0) return (0, 0);
        uint256 protocolCut = LendingMathLib.bpsMulDown(interestEarned, reserveFactorBps);
        uint256 distributable = interestEarned - protocolCut;
        uint256 ratioWad = getInterestBearingRatioWad(totalIbShares, totalIfAssets);
        uint256 ibCut = LendingMathLib.wmulDown(distributable, ratioWad);
        uint256 surplusToReserves = distributable - ibCut;
        uint256 deltaIndex = LendingMathLib.wdivDown(ibCut, totalIbShares);
        supplyExchangePriceWad += deltaIndex;
        protocolReservesAccrued += (protocolCut + surplusToReserves);
        return (ibCut, protocolCut + surplusToReserves);
    }
}
