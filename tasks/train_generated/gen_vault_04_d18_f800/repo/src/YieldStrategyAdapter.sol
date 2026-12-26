// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";

/// @title YieldStrategyAdapter
/// @notice Custodies capital deployed by ManagedYieldVault and returns principal or harvested yield.
contract YieldStrategyAdapter {
    MockERC20 public immutable asset;
    address public immutable admin;
    address public vault;

    uint256 public totalDeployed;
    uint256 public cumulativeYieldReported;

    event CapitalDeployed(uint256 amount);
    event CapitalRecalled(uint256 amount);
    event YieldForwarded(uint256 amount);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    modifier onlyVault() {
        require(msg.sender == vault, "ONLY_VAULT");
        _;
    }

    constructor(address _asset) {
        require(_asset != address(0), "ZERO_ASSET");
        asset = MockERC20(_asset);
        admin = msg.sender;
    }

    function setVault(address _vault) external onlyAdmin {
        require(_vault != address(0), "ZERO_VAULT");
        vault = _vault;
    }

    function deploy(uint256 amount) external onlyVault {
        require(amount > 0, "ZERO_AMOUNT");
        require(asset.transferFrom(vault, address(this), amount), "DEPLOY_PULL_FAILED");
        totalDeployed += amount;
        emit CapitalDeployed(amount);
    }

    function recall(uint256 amount) external onlyVault {
        require(amount > 0 && amount <= totalDeployed, "INVALID_RECALL");
        totalDeployed -= amount;
        require(asset.transfer(vault, amount), "RECALL_TRANSFER_FAILED");
        emit CapitalRecalled(amount);
    }

    function forwardYield(uint256 profit) external onlyVault {
        require(profit > 0, "ZERO_PROFIT");
        require(asset.balanceOf(address(this)) >= totalDeployed + profit, "INSUFFICIENT_SURPLUS");
        cumulativeYieldReported += profit;
        require(asset.transfer(vault, profit), "YIELD_TRANSFER_FAILED");
        emit YieldForwarded(profit);
    }
}
