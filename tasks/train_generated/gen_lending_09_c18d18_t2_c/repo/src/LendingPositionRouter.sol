// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./IsolatedLendingMarket.sol";
import "./MockERC20.sol";

contract LendingPositionRouter {
    MockERC20 public immutable collateralToken;
    MockERC20 public immutable debtToken;
    IsolatedLendingMarket public immutable market;

    uint256 public routedOperations;

    event RoutedCollateralSupply(address indexed sender, address indexed borrower, uint256 amount);
    event RoutedLiquidation(address indexed liquidator, address indexed borrower, uint256 repayAmt, uint256 seized);

    constructor(address coll_, address debt_, address market_) {
        require(coll_ != address(0) && debt_ != address(0) && market_ != address(0), "ZERO_ADDR");
        collateralToken = MockERC20(coll_);
        debtToken = MockERC20(debt_);
        market = IsolatedLendingMarket(market_);
    }

    function supplyCollateralFor(address borrower, uint256 amount) external {
        require(collateralToken.transferFrom(msg.sender, address(this), amount), "PULL_FAIL");
        collateralToken.approve(address(market), amount);
        market.supplyCollateral(borrower, amount);
        routedOperations += 1;
        emit RoutedCollateralSupply(msg.sender, borrower, amount);
    }

    function liquidateWithMinSeize(
        address borrower,
        uint256 maxRepay,
        uint256 minCollateralOut
    ) external returns (uint256 seized) {
        require(debtToken.transferFrom(msg.sender, address(this), maxRepay), "PULL_FAIL");
        uint256 beforeBal = debtToken.balanceOf(address(this));
        debtToken.approve(address(market), maxRepay);
        seized = market.liquidate(borrower, maxRepay, msg.sender);
        require(seized >= minCollateralOut, "SLIPPAGE_SEIZE");
        uint256 afterBal = debtToken.balanceOf(address(this));
        uint256 spent = beforeBal - afterBal;
        if (maxRepay > spent) {
            require(debtToken.transfer(msg.sender, maxRepay - spent), "REFUND_FAIL");
        }
        routedOperations += 1;
        emit RoutedLiquidation(msg.sender, borrower, spent, seized);
    }
}
