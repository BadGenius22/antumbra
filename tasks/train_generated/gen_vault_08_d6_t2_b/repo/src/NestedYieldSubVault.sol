// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./VaultMathLib.sol";

contract NestedYieldSubVault {
    using VaultMathLib for uint256;

    MockERC20 public immutable asset;
    uint256 public totalSubShares;
    uint256 public totalManagedAssets;
    uint256 public cumulativeYieldAccrued;

    mapping(address => uint256) public subSharesOf;

    event SubDeposit(address indexed caller, address indexed beneficiary, uint256 assets, uint256 shares);
    event SubWithdraw(address indexed owner, address indexed receiver, uint256 assets, uint256 sharesBurned);
    event SubYieldAccrued(uint256 amount, uint256 newManagedAssets);

    constructor(address asset_) {
        require(asset_ != address(0), "ZERO_ASSET");
        asset = MockERC20(asset_);
    }

    function subSharePriceWad() public view returns (uint256) {
        if (totalSubShares == 0) return VaultMathLib.WAD;
        return VaultMathLib.wdivDown(totalManagedAssets, totalSubShares);
    }

    function previewSubDeposit(uint256 assets) public view returns (uint256) {
        if (totalSubShares == 0 || totalManagedAssets == 0) return assets;
        return VaultMathLib.mulDivDown(assets, totalSubShares, totalManagedAssets);
    }

    function previewSubRedeem(uint256 shares) public view returns (uint256) {
        if (totalSubShares == 0) return 0;
        return VaultMathLib.mulDivDown(shares, totalManagedAssets, totalSubShares);
    }

    function assetsOf(address owner) public view returns (uint256) {
        return previewSubRedeem(subSharesOf[owner]);
    }

    function deposit(uint256 assets, address receiver) external returns (uint256 shares) {
        require(receiver != address(0), "ZERO_RECEIVER");
        require(assets > 0, "ZERO_ASSETS");
        shares = previewSubDeposit(assets);
        require(asset.transferFrom(msg.sender, address(this), assets), "TRANSFER_FAIL");
        totalManagedAssets += assets;
        totalSubShares += shares;
        subSharesOf[receiver] += shares;
        emit SubDeposit(msg.sender, receiver, assets, shares);
    }

    /// @notice Permissionlessly supplies collateral/assets into the sub-vault on behalf of a target account.
    function supplyOnBehalf(address beneficiary, uint256 assets) external returns (uint256 shares) {
        require(beneficiary != address(0), "ZERO_BENEFICIARY");
        require(assets > 0, "ZERO_ASSETS");
        shares = previewSubDeposit(assets);
        require(asset.transferFrom(msg.sender, address(this), assets), "TRANSFER_FAIL");
        totalManagedAssets += assets;
        totalSubShares += shares;
        subSharesOf[beneficiary] += shares;
        emit SubDeposit(msg.sender, beneficiary, assets, shares);
    }

    function withdraw(uint256 assets, address receiver) external returns (uint256 sharesBurned) {
        require(receiver != address(0), "ZERO_RECEIVER");
        require(assets > 0, "ZERO_ASSETS");
        require(totalManagedAssets >= assets, "INSUFFICIENT_SUB_LIQ");
        sharesBurned = VaultMathLib.mulDivUp(assets, totalSubShares, totalManagedAssets);
        require(subSharesOf[msg.sender] >= sharesBurned, "INSUFFICIENT_SUB_SHARES");
        subSharesOf[msg.sender] -= sharesBurned;
        totalSubShares -= sharesBurned;
        totalManagedAssets -= assets;
        require(asset.transfer(receiver, assets), "TRANSFER_FAIL");
        emit SubWithdraw(msg.sender, receiver, assets, sharesBurned);
    }

    function redeemAll(address receiver) external returns (uint256 assetsOut) {
        require(receiver != address(0), "ZERO_RECEIVER");
        uint256 shares = subSharesOf[msg.sender];
        if (shares == 0) return 0;
        assetsOut = previewSubRedeem(shares);
        subSharesOf[msg.sender] = 0;
        totalSubShares -= shares;
        totalManagedAssets -= assetsOut;
        require(asset.transfer(receiver, assetsOut), "TRANSFER_FAIL");
        emit SubWithdraw(msg.sender, receiver, assetsOut, shares);
    }

    function accrueYield(uint256 yieldAssets) external {
        require(yieldAssets > 0, "ZERO_YIELD");
        require(asset.transferFrom(msg.sender, address(this), yieldAssets), "TRANSFER_FAIL");
        totalManagedAssets += yieldAssets;
        cumulativeYieldAccrued += yieldAssets;
        emit SubYieldAccrued(yieldAssets, totalManagedAssets);
    }
}
