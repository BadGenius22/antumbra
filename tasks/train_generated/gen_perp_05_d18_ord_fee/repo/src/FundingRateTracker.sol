// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./PerpAccessControl.sol";
import "./PerpMathLib.sol";

contract FundingRateTracker {
    PerpAccessControl public immutable accessControl;
    address public clearingHouse;

    // Cumulative funding per 1e18 base unit, scaled by 1e18 (signed: positive => longs pay shorts).
    int256 public cumulativeFundingWad;
    int256 public currentFundingRatePerHourWad;
    uint256 public lastFundingUpdatedAt;
    uint256 public maxHourlyFundingWad;

    event ClearingHouseBound(address indexed ch);
    event FundingRateUpdated(int256 ratePerHourWad);
    event FundingAccrued(uint256 elapsed, int256 deltaWad, int256 newCumulativeWad);

    modifier onlyAdmin() {
        require(
            accessControl.hasRole(accessControl.RISK_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_RISK"
        );
        _;
    }

    modifier onlyClearingHouse() {
        require(msg.sender == clearingHouse, "ONLY_CH");
        _;
    }

    constructor(address accessControl_) {
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = PerpAccessControl(accessControl_);
        maxHourlyFundingWad = 5e15; // 0.5% per hour cap
        lastFundingUpdatedAt = block.timestamp;
    }

    function setClearingHouse(address ch_) external onlyAdmin {
        require(ch_ != address(0), "ZERO_CH");
        clearingHouse = ch_;
        emit ClearingHouseBound(ch_);
    }

    function setFundingRatePerHour(int256 ratePerHourWad) external onlyAdmin {
        uint256 absRate = PerpMathLib.absInt256(ratePerHourWad);
        require(absRate <= maxHourlyFundingWad, "FUNDING_RATE_CAP");
        accrueFunding();
        currentFundingRatePerHourWad = ratePerHourWad;
        emit FundingRateUpdated(ratePerHourWad);
    }

    function accrueFunding() public returns (int256 newCum) {
        uint256 elapsed = block.timestamp > lastFundingUpdatedAt ? block.timestamp - lastFundingUpdatedAt : 0;
        lastFundingUpdatedAt = block.timestamp;
        if (elapsed > 0 && currentFundingRatePerHourWad != 0) {
            int256 delta = (currentFundingRatePerHourWad * int256(elapsed)) / int256(3600);
            cumulativeFundingWad += delta;
            emit FundingAccrued(elapsed, delta, cumulativeFundingWad);
        }
        return cumulativeFundingWad;
    }

    /// @notice Positive return => trader pays funding; negative return => trader receives funding (in 1e18 USD).
    function computeFundingPayment18(int256 positionSize18, int256 entryFundingWad) public view returns (int256) {
        if (positionSize18 == 0) return 0;
        int256 diff = cumulativeFundingWad - entryFundingWad;
        return (positionSize18 * diff) / int256(PerpMathLib.WAD);
    }
}
