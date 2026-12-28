// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./InterestRateEngine.sol";
import "./IsolatedLendingMarket.sol";
import "./LendingMathLib.sol";
import "./MarketConfigRegistry.sol";
import "./OracleHeartbeatAdapter.sol";

contract LendingRiskLens {
    IsolatedLendingMarket public immutable market;
    MarketConfigRegistry public immutable configRegistry;
    OracleHeartbeatAdapter public immutable oracleAdapter;
    InterestRateEngine public immutable rateEngine;

    struct MarketTelemetry {
        uint256 totalCollateral;
        uint256 idleDebtLiquidity;
        uint256 totalBorrows;
        uint256 totalSupplierLiabilities;
        uint256 supplyExchangePriceWad;
        uint256 borrowAprBps;
        uint256 collPriceAge;
        MarketConfigRegistry.ReserveStatus status;
    }

    constructor(address market_, address config_, address oracle_, address rateEngine_) {
        market = IsolatedLendingMarket(market_);
        configRegistry = MarketConfigRegistry(config_);
        oracleAdapter = OracleHeartbeatAdapter(oracle_);
        rateEngine = InterestRateEngine(rateEngine_);
    }

    function getTelemetry() external view returns (MarketTelemetry memory t) {
        t.totalCollateral = market.totalCollateral();
        t.idleDebtLiquidity = market.idleDebtLiquidity();
        t.totalBorrows = market.totalBorrows();
        t.totalSupplierLiabilities = market.totalSupplierLiabilities();
        t.supplyExchangePriceWad = rateEngine.supplyExchangePriceWad();
        t.borrowAprBps = rateEngine.currentBorrowAprBps(t.totalBorrows, t.idleDebtLiquidity + t.totalBorrows);
        (, uint256 ts) = oracleAdapter.getPriceWithTimestamp(address(market.collateralToken()));
        t.collPriceAge = block.timestamp >= ts ? block.timestamp - ts : 0;
        t.status = configRegistry.getReserve(1).status;
    }
}
