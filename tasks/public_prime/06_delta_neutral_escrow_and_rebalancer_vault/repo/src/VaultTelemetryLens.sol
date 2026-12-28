// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {DeltaNeutralVault} from "./DeltaNeutralVault.sol";
import {EscrowedRewardVault} from "./EscrowedRewardVault.sol";
import {PortfolioMarginAccountant} from "./PortfolioMarginAccountant.sol";
import {MultiProviderRebalancer} from "./MultiProviderRebalancer.sol";
import {VaultFeeController} from "./VaultFeeController.sol";

/// @title VaultTelemetryLens
/// @notice Read-only telemetry aggregator exposing vault NAV, collateral ratio, PM backing, and provider liquidity.
contract VaultTelemetryLens {
    struct VaultOverview {
        uint256 totalAssets;
        uint256 totalSupply;
        uint256 sharePriceWad;
        uint256 collateralRatioBps;
        bool redHaltActive;
        uint256 trackedOnChainAssets;
        uint256 rebalancerAssets;
        uint256 rebalancerImmediatelyWithdrawable;
        int256 portfolioMarginBackingSigned;
        uint256 highWaterMarkWad;
        uint256 totalEscrowedRewards;
        uint256 totalForfeitedRewards;
    }

    DeltaNeutralVault public immutable vault;
    EscrowedRewardVault public immutable escrowVault;
    PortfolioMarginAccountant public immutable pmAccountant;
    MultiProviderRebalancer public immutable rebalancer;

    constructor(
        address _vault,
        address _escrowVault,
        address _pmAccountant,
        address _rebalancer
    ) {
        vault = DeltaNeutralVault(_vault);
        escrowVault = EscrowedRewardVault(_escrowVault);
        pmAccountant = PortfolioMarginAccountant(_pmAccountant);
        rebalancer = MultiProviderRebalancer(_rebalancer);
    }

    function getOverview() external view returns (VaultOverview memory ov) {
        VaultFeeController fc = vault.feeController();
        ov.totalAssets = vault.totalAssets();
        ov.totalSupply = vault.totalSupply();
        ov.sharePriceWad = vault.sharePriceWad();
        ov.collateralRatioBps = vault.collateralRatioBps();
        ov.redHaltActive = vault.redHaltActive();
        ov.trackedOnChainAssets = vault.trackedOnChainAssets();
        ov.rebalancerAssets = rebalancer.totalRebalancerAssets();
        ov.rebalancerImmediatelyWithdrawable = rebalancer.totalImmediatelyWithdrawable();
        ov.portfolioMarginBackingSigned = pmAccountant.totalPortfolioMarginBackingSigned();
        ov.highWaterMarkWad = address(fc) != address(0) ? fc.highWaterMarkWad() : 0;
        ov.totalEscrowedRewards = escrowVault.totalEscrowed();
        ov.totalForfeitedRewards = escrowVault.totalForfeited();
    }

    function accountEscrowSummary(address account)
        external
        view
        returns (uint256 shareBalance, uint256 unvestedRewards, uint256 claimableRewards)
    {
        return (
            vault.balanceOf(account),
            escrowVault.unvestedOf(account),
            escrowVault.claimableOf(account)
        );
    }
}
