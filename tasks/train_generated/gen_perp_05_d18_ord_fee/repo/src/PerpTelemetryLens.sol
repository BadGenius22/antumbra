// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./BackstopLiquidityVault.sol";
import "./FundingRateTracker.sol";
import "./InsuranceFundBackstop.sol";
import "./PerpClearingHouse.sol";

contract PerpTelemetryLens {
    PerpClearingHouse public immutable ch;
    FundingRateTracker public immutable funding;
    InsuranceFundBackstop public immutable insurance;
    BackstopLiquidityVault public immutable lpVault;

    struct MarketSnapshot {
        uint256 totalTraderMargin;
        uint256 longOi18;
        uint256 shortOi18;
        int256 cumulativeFundingWad;
        uint256 insuranceReserve;
        uint256 lpNetAssets;
        uint256 lpTotalShares;
    }

    constructor(address ch_, address funding_, address insurance_, address lpVault_) {
        ch = PerpClearingHouse(ch_);
        funding = FundingRateTracker(funding_);
        insurance = InsuranceFundBackstop(insurance_);
        lpVault = BackstopLiquidityVault(lpVault_);
    }

    function getMarketSnapshot() external view returns (MarketSnapshot memory m) {
        m.totalTraderMargin = ch.totalTraderMargin();
        m.longOi18 = ch.longOpenInterest18();
        m.shortOi18 = ch.shortOpenInterest18();
        m.cumulativeFundingWad = funding.cumulativeFundingWad();
        m.insuranceReserve = insurance.insuranceReserve();
        m.lpNetAssets = lpVault.lpNetAssets();
        m.lpTotalShares = lpVault.totalLpShares();
    }
}
