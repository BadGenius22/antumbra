// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {LendingMarket} from "./LendingMarket.sol";
import {CollateralVault} from "./CollateralVault.sol";

/// @title MarketLens
/// @notice Read-only telemetry aggregator for LendingMarket risk and accounting snapshots.
contract MarketLens {
    struct MarketSnapshot {
        uint256 borrowIndex;
        uint256 totalSupplied;
        uint256 totalScaledBorrows;
        uint256 protocolReserves;
        uint256 totalBadDebt;
        uint256 totalCollateral;
        uint256 cashBalance;
    }

    LendingMarket public immutable market;
    CollateralVault public immutable collateralVault;

    constructor(address _market) {
        require(_market != address(0), "ZERO_MARKET");
        market = LendingMarket(_market);
        collateralVault = market.collateralVault();
    }

    function snapshot() external view returns (MarketSnapshot memory snap) {
        snap = MarketSnapshot({
            borrowIndex: market.borrowIndex(),
            totalSupplied: market.totalSupplied(),
            totalScaledBorrows: market.totalScaledBorrows(),
            protocolReserves: market.protocolReserves(),
            totalBadDebt: market.totalBadDebt(),
            totalCollateral: collateralVault.totalCollateral(),
            cashBalance: market.debtToken().balanceOf(address(market))
        });
    }
}
