// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";

/// @title CollateralVault
/// @notice Segregated collateral escrow controlled exclusively by LendingMarket.
contract CollateralVault {
    MockERC20 public immutable collateral;
    address public immutable admin;
    address public market;

    uint256 public totalCollateral;
    mapping(address => uint256) public collateralOf;

    event CollateralDeposited(address indexed user, uint256 amount);
    event CollateralWithdrawn(address indexed user, address indexed to, uint256 amount);
    event CollateralSeized(address indexed borrower, address indexed liquidator, uint256 amount);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    modifier onlyMarket() {
        require(msg.sender == market, "ONLY_MARKET");
        _;
    }

    constructor(address _collateral) {
        require(_collateral != address(0), "ZERO_COL");
        collateral = MockERC20(_collateral);
        admin = msg.sender;
    }

    function setMarket(address _market) external onlyAdmin {
        require(_market != address(0), "ZERO_MARKET");
        market = _market;
    }

    function depositFor(address payer, address user, uint256 amount) external onlyMarket {
        require(amount > 0, "ZERO_AMOUNT");
        require(collateral.transferFrom(payer, address(this), amount), "COL_PULL_FAILED");
        collateralOf[user] += amount;
        totalCollateral += amount;
        emit CollateralDeposited(user, amount);
    }

    function withdrawFor(address user, address to, uint256 amount) external onlyMarket {
        require(amount > 0 && collateralOf[user] >= amount, "INSUFFICIENT_COL");
        collateralOf[user] -= amount;
        totalCollateral -= amount;
        require(collateral.transfer(to, amount), "COL_SEND_FAILED");
        emit CollateralWithdrawn(user, to, amount);
    }

    function seize(address borrower, address liquidator, uint256 amount) external onlyMarket {
        require(amount > 0 && collateralOf[borrower] >= amount, "INSUFFICIENT_COL_TO_SEIZE");
        collateralOf[borrower] -= amount;
        totalCollateral -= amount;
        require(collateral.transfer(liquidator, amount), "COL_SEIZE_FAILED");
        emit CollateralSeized(borrower, liquidator, amount);
    }
}
