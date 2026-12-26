// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {ManagedYieldVault} from "./ManagedYieldVault.sol";

/// @title VaultRouter
/// @notice Slippage-checked deposit and redemption helper for ManagedYieldVault.
contract VaultRouter {
    ManagedYieldVault public immutable vault;
    MockERC20 public immutable asset;

    event RoutedDeposit(address indexed user, uint256 assets, uint256 shares);

    constructor(address _vault) {
        require(_vault != address(0), "ZERO_VAULT");
        vault = ManagedYieldVault(_vault);
        asset = vault.asset();
    }

    function depositWithSlippage(uint256 assets, uint256 minShares) external returns (uint256 shares) {
        require(assets > 0, "ZERO_AMOUNT");
        require(asset.transferFrom(msg.sender, address(this), assets), "PULL_FAILED");
        require(asset.approve(address(vault), assets), "APPROVE_FAILED");
        shares = vault.deposit(assets, msg.sender);
        require(shares >= minShares, "SLIPPAGE_SHARES");
        emit RoutedDeposit(msg.sender, assets, shares);
    }

    function previewDepositQuote(uint256 assets) external view returns (uint256) {
        return vault.previewDeposit(assets);
    }
}
