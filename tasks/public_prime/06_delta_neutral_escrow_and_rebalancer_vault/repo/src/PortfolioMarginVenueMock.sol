// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title PortfolioMarginVenueMock
/// @notice Simulated perpetual/portfolio-margin hedging venue exposing both supplied collateral and automatic borrow liabilities.
contract PortfolioMarginVenueMock {
    struct MarginSlot {
        uint256 suppliedAssets;
        uint256 borrowedDebt;
        uint256 lastUpdated;
    }

    mapping(address => MarginSlot) private _slots;

    event MarginSlotUpdated(address indexed account, uint256 supplied, uint256 borrowed);

    function setMarginState(address account, uint256 suppliedAssets, uint256 borrowedDebt) external {
        _slots[account] = MarginSlot({
            suppliedAssets: suppliedAssets,
            borrowedDebt: borrowedDebt,
            lastUpdated: block.timestamp
        });
        emit MarginSlotUpdated(account, suppliedAssets, borrowedDebt);
    }

    function getMarginState(address account)
        external
        view
        returns (uint256 suppliedAssets, uint256 borrowedDebt, uint256 lastUpdated)
    {
        MarginSlot memory s = _slots[account];
        return (s.suppliedAssets, s.borrowedDebt, s.lastUpdated);
    }
}
