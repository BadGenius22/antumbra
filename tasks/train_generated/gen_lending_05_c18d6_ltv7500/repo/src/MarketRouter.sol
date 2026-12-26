// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {LendingMarket} from "./LendingMarket.sol";

/// @title MarketRouter
/// @notice Peripheral helper batching collateral deposits and repayments into LendingMarket.
contract MarketRouter {
    LendingMarket public immutable market;
    MockERC20 public immutable collateral;
    MockERC20 public immutable debtToken;

    event RoutedCollateralDeposit(address indexed user, uint256 amount);
    event RoutedRepay(address indexed payer, address indexed borrower, uint256 actualRepay);

    constructor(address _market) {
        require(_market != address(0), "ZERO_MARKET");
        market = LendingMarket(_market);
        collateral = market.collateral();
        debtToken = market.debtToken();
    }

    function depositCollateralViaRouter(uint256 amount) external {
        require(amount > 0, "ZERO_AMOUNT");
        require(collateral.transferFrom(msg.sender, address(this), amount), "PULL_COL_FAILED");
        require(collateral.approve(address(market.collateralVault()), amount), "APPROVE_COL_FAILED");
        market.depositCollateralFor(msg.sender, amount);
        emit RoutedCollateralDeposit(msg.sender, amount);
    }

    function repayViaRouter(address borrower, uint256 amount) external returns (uint256 actualRepay) {
        require(amount > 0, "ZERO_AMOUNT");
        require(debtToken.transferFrom(msg.sender, address(this), amount), "PULL_DEBT_FAILED");
        require(debtToken.approve(address(market), amount), "APPROVE_DEBT_FAILED");
        actualRepay = market.repay(borrower, amount);
        uint256 refund = amount - actualRepay;
        if (refund > 0) {
            require(debtToken.transfer(msg.sender, refund), "REFUND_FAILED");
        }
        emit RoutedRepay(msg.sender, borrower, actualRepay);
    }
}
