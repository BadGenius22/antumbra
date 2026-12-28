// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./CooldownRedemptionDesk.sol";
import "./ManagedYieldVault.sol";
import "./MockERC20.sol";

contract VaultOperationsRouter {
    MockERC20 public immutable asset;
    ManagedYieldVault public immutable vault;
    CooldownRedemptionDesk public immutable desk;

    uint256 public routedDeposits;
    uint256 public routedRedemptions;

    event RoutedDeposit(address indexed sender, address indexed receiver, uint256 assets, uint256 shares);
    event RoutedRedeem(address indexed sender, address indexed receiver, uint256 shares, uint256 assetsOut);

    constructor(address asset_, address vault_, address desk_) {
        require(asset_ != address(0) && vault_ != address(0) && desk_ != address(0), "ZERO_ADDR");
        asset = MockERC20(asset_);
        vault = ManagedYieldVault(vault_);
        desk = CooldownRedemptionDesk(desk_);
    }

    function depositWithSlippage(
        uint256 assets,
        address receiver,
        uint256 minSharesOut
    ) external returns (uint256 shares) {
        require(receiver != address(0), "ZERO_RECEIVER");
        require(asset.transferFrom(msg.sender, address(this), assets), "PULL_FAIL");
        asset.approve(address(vault), assets);
        shares = vault.deposit(assets, receiver);
        require(shares >= minSharesOut, "SLIPPAGE_SHARES");
        routedDeposits += assets;
        emit RoutedDeposit(msg.sender, receiver, assets, shares);
    }

    function redeemWithSlippage(
        uint256 shares,
        address receiver,
        uint256 minAssetsOut
    ) external returns (uint256 assetsOut) {
        require(receiver != address(0), "ZERO_RECEIVER");
        require(vault.transferFrom(msg.sender, address(this), shares), "SHARE_PULL_FAIL");
        assetsOut = vault.redeem(shares, receiver);
        require(assetsOut >= minAssetsOut, "SLIPPAGE_ASSETS");
        routedRedemptions += assetsOut;
        emit RoutedRedeem(msg.sender, receiver, shares, assetsOut);
    }
}
