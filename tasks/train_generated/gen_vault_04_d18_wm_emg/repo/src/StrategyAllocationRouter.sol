// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./NestedYieldSubVault.sol";
import "./VaultAccessControl.sol";
import "./VaultMathLib.sol";

contract StrategyAllocationRouter {
    using VaultMathLib for uint256;

    MockERC20 public immutable asset;
    VaultAccessControl public immutable accessControl;
    NestedYieldSubVault public immutable subVault;

    address public vault;
    uint256 public maxAllocationBps;
    uint256 public allocatedPrincipal;
    uint256 public trackedSubShares;
    uint256 public lastRebalanceAt;
    uint256 public totalYieldHarvested;

    event VaultBound(address indexed vault);
    event MaxAllocationUpdated(uint256 maxAllocationBps);
    event CapitalDeployed(uint256 assets, uint256 subSharesMinted, uint256 allocatedPrincipal);
    event CapitalRecalled(uint256 assets, uint256 subSharesBurned, uint256 allocatedPrincipal);
    event YieldHarvested(uint256 realizedProfit, uint256 totalYieldHarvested);

    modifier onlyAdmin() {
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }

    modifier onlyVault() {
        require(msg.sender == vault, "ONLY_VAULT");
        _;
    }

    constructor(address asset_, address accessControl_, address subVault_) {
        require(asset_ != address(0) && accessControl_ != address(0) && subVault_ != address(0), "ZERO_ADDR");
        asset = MockERC20(asset_);
        accessControl = VaultAccessControl(accessControl_);
        subVault = NestedYieldSubVault(subVault_);
        maxAllocationBps = 7000;
    }

    function setVault(address vault_) external onlyAdmin {
        require(vault_ != address(0), "ZERO_VAULT");
        vault = vault_;
        emit VaultBound(vault_);
    }

    function setMaxAllocationBps(uint256 nextBps) external onlyAdmin {
        require(nextBps <= VaultMathLib.BPS, "INVALID_CAP");
        maxAllocationBps = nextBps;
        emit MaxAllocationUpdated(nextBps);
    }

    function managedAssets() public view returns (uint256) {
        if (trackedSubShares == 0) return 0;
        uint256 ownedShares = subVault.subSharesOf(address(this));
        uint256 accountableShares = ownedShares < trackedSubShares ? ownedShares : trackedSubShares;
        return subVault.previewSubRedeem(accountableShares);
    }

    function deployToStrategy(uint256 amount, uint256 totalVaultAssets) external onlyVault returns (uint256) {
        require(amount > 0, "ZERO_AMOUNT");
        uint256 currentManaged = managedAssets();
        uint256 maxAllowed = VaultMathLib.bpsMulDown(totalVaultAssets, maxAllocationBps);
        require(currentManaged + amount <= maxAllowed, "ALLOCATION_CAP_EXCEEDED");

        require(asset.transferFrom(msg.sender, address(this), amount), "PULL_FAIL");
        asset.approve(address(subVault), amount);
        uint256 mintedSubShares = subVault.deposit(amount, address(this));
        require(mintedSubShares > 0, "ZERO_SUB_SHARES");
        uint256 creditedAssets = subVault.previewSubRedeem(mintedSubShares);
        require(creditedAssets > 0, "ZERO_CREDITED_ASSETS");
        allocatedPrincipal += creditedAssets;
        trackedSubShares += mintedSubShares;
        emit CapitalDeployed(amount, mintedSubShares, allocatedPrincipal);
        lastRebalanceAt = block.timestamp;
        return amount;
    }

    function recallFromStrategy(uint256 amount, address receiver) external onlyVault returns (uint256 recalled) {
        require(receiver != address(0), "ZERO_RECEIVER");
        if (amount == 0) return 0;
        uint256 avail = managedAssets();
        recalled = amount > avail ? avail : amount;
        if (recalled == 0) return 0;
        uint256 burned = subVault.withdraw(recalled, receiver);
        if (burned >= trackedSubShares) {
            trackedSubShares = 0;
        } else {
            trackedSubShares -= burned;
        }
        if (recalled >= allocatedPrincipal) {
            allocatedPrincipal = 0;
        } else {
            allocatedPrincipal -= recalled;
        }
        lastRebalanceAt = block.timestamp;
        emit CapitalRecalled(recalled, burned, allocatedPrincipal);
    }

    function harvestYield(address receiver) external onlyVault returns (uint256 profit) {
        uint256 liveAssets = managedAssets();
        if (liveAssets <= allocatedPrincipal) return 0;
        profit = liveAssets - allocatedPrincipal;
        uint256 burned = subVault.withdraw(profit, receiver);
        if (burned >= trackedSubShares) {
            trackedSubShares = 0;
        } else {
            trackedSubShares -= burned;
        }
        totalYieldHarvested += profit;
        lastRebalanceAt = block.timestamp;
        emit YieldHarvested(profit, totalYieldHarvested);
    }

    function emergencyWithdrawAll(address receiver) external onlyVault returns (uint256 recovered) {
        require(receiver != address(0), "ZERO_RECEIVER");
        recovered = subVault.redeemAll(receiver);
        trackedSubShares = 0;
        allocatedPrincipal = 0;
        lastRebalanceAt = block.timestamp;
    }
}
