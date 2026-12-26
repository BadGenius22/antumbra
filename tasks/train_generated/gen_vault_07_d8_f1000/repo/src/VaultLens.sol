// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ManagedYieldVault} from "./ManagedYieldVault.sol";
import {YieldStrategyAdapter} from "./YieldStrategyAdapter.sol";

/// @title VaultLens
/// @notice Read-only telemetry aggregator for ManagedYieldVault state and strategy exposure.
contract VaultLens {
    struct VaultSnapshot {
        uint256 totalAssets;
        uint256 totalShares;
        uint256 trackedIdle;
        uint256 strategyDeployed;
        uint256 accruedFees;
        uint256 rawVaultBalance;
    }

    ManagedYieldVault public immutable vault;
    YieldStrategyAdapter public immutable strategy;

    constructor(address _vault) {
        require(_vault != address(0), "ZERO_VAULT");
        vault = ManagedYieldVault(_vault);
        strategy = vault.strategy();
    }

    function snapshot() external view returns (VaultSnapshot memory snap) {
        snap = VaultSnapshot({
            totalAssets: vault.totalAssets(),
            totalShares: vault.totalShares(),
            trackedIdle: vault.trackedIdle(),
            strategyDeployed: strategy.totalDeployed(),
            accruedFees: vault.accruedFees(),
            rawVaultBalance: vault.asset().balanceOf(address(vault))
        });
    }
}
