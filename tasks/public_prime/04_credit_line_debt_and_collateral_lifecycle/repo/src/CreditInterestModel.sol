// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {CreditMathLib} from "./CreditMathLib.sol";

/// @title CreditInterestModel
/// @notice Annualized borrow interest and carryover grace-fee rate model for isolated credit lines.
contract CreditInterestModel {
    uint256 public constant YEAR = 365 days;
    uint256 public constant BPS = 10_000;
    uint256 public constant MAX_ANNUAL_RATE_BPS = 5_000; // 50%
    uint256 public constant MAX_CARRYOVER_RATE_BPS = 500; // 5%

    address public immutable admin;

    uint256 public baseRateBps;
    uint256 public slope1Bps;
    uint256 public slope2Bps;
    uint256 public kinkUtilizationBps;
    uint256 public carryoverRateBps;

    event RateParametersUpdated(
        uint256 baseRateBps,
        uint256 slope1Bps,
        uint256 slope2Bps,
        uint256 kinkUtilizationBps,
        uint256 carryoverRateBps
    );

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    constructor(
        uint256 _baseRateBps,
        uint256 _slope1Bps,
        uint256 _slope2Bps,
        uint256 _kinkUtilizationBps,
        uint256 _carryoverRateBps
    ) {
        require(_kinkUtilizationBps > 0 && _kinkUtilizationBps <= BPS, "INVALID_KINK");
        require(_baseRateBps + _slope1Bps + _slope2Bps <= MAX_ANNUAL_RATE_BPS, "RATE_TOO_HIGH");
        require(_carryoverRateBps <= MAX_CARRYOVER_RATE_BPS, "CARRYOVER_TOO_HIGH");

        admin = msg.sender;
        baseRateBps = _baseRateBps;
        slope1Bps = _slope1Bps;
        slope2Bps = _slope2Bps;
        kinkUtilizationBps = _kinkUtilizationBps;
        carryoverRateBps = _carryoverRateBps;
    }

    function updateRates(
        uint256 _baseRateBps,
        uint256 _slope1Bps,
        uint256 _slope2Bps,
        uint256 _kinkUtilizationBps,
        uint256 _carryoverRateBps
    ) external onlyAdmin {
        require(_kinkUtilizationBps > 0 && _kinkUtilizationBps <= BPS, "INVALID_KINK");
        require(_baseRateBps + _slope1Bps + _slope2Bps <= MAX_ANNUAL_RATE_BPS, "RATE_TOO_HIGH");
        require(_carryoverRateBps <= MAX_CARRYOVER_RATE_BPS, "CARRYOVER_TOO_HIGH");

        baseRateBps = _baseRateBps;
        slope1Bps = _slope1Bps;
        slope2Bps = _slope2Bps;
        kinkUtilizationBps = _kinkUtilizationBps;
        carryoverRateBps = _carryoverRateBps;

        emit RateParametersUpdated(
            _baseRateBps,
            _slope1Bps,
            _slope2Bps,
            _kinkUtilizationBps,
            _carryoverRateBps
        );
    }

    function currentAnnualRateBps(uint256 utilBps) public view returns (uint256) {
        if (utilBps <= kinkUtilizationBps) {
            return baseRateBps + CreditMathLib.mulDivDown(slope1Bps, utilBps, kinkUtilizationBps);
        }
        uint256 excess = utilBps - kinkUtilizationBps;
        uint256 denom = BPS - kinkUtilizationBps;
        if (denom == 0) {
            return baseRateBps + slope1Bps;
        }
        return baseRateBps + slope1Bps + CreditMathLib.mulDivDown(slope2Bps, excess, denom);
    }

    function computeAccruedInterest(uint256 principal, uint256 elapsed, uint256 utilBps)
        external
        view
        returns (uint256)
    {
        if (principal == 0 || elapsed == 0) {
            return 0;
        }
        uint256 rateBps = currentAnnualRateBps(utilBps);
        if (rateBps == 0) {
            return 0;
        }
        return CreditMathLib.mulDivDown(principal * rateBps, elapsed, BPS * YEAR);
    }

    function computeCarryoverFeeUp(uint256 principal, uint256 elapsed) external view returns (uint256) {
        if (principal == 0 || elapsed == 0 || carryoverRateBps == 0) {
            return 0;
        }
        return CreditMathLib.mulDivUp(principal * carryoverRateBps, elapsed, BPS * YEAR);
    }
}
