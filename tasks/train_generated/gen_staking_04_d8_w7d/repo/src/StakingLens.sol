// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {StakingVault} from "./StakingVault.sol";

/// @title StakingLens
/// @notice Read-only telemetry aggregator for StakingVault schedules and reward solvency.
contract StakingLens {
    struct StakingSnapshot {
        uint256 totalStaked;
        uint256 rewardRate;
        uint256 periodFinish;
        uint256 committedRewards;
        uint256 rewardTokenBalance;
    }

    StakingVault public immutable vault;

    constructor(address _vault) {
        require(_vault != address(0), "ZERO_VAULT");
        vault = StakingVault(_vault);
    }

    function snapshot() external view returns (StakingSnapshot memory snap) {
        snap = StakingSnapshot({
            totalStaked: vault.totalStaked(),
            rewardRate: vault.rewardRate(),
            periodFinish: vault.periodFinish(),
            committedRewards: vault.committedRewards(),
            rewardTokenBalance: vault.rewardToken().balanceOf(address(vault))
        });
    }
}
