// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./LiquidStakingVault.sol";
import "./MultiRewardDistributor.sol";
import "./ValidatorSetRegistry.sol";
import "./VestingStakeEscrow.sol";

contract StakingTelemetryLens {
    LiquidStakingVault public immutable vault;
    ValidatorSetRegistry public immutable validatorRegistry;
    MultiRewardDistributor public immutable rewardDistributor;
    VestingStakeEscrow public immutable vestingEscrow;

    struct StakingOverview {
        uint256 totalStaked;
        uint256 totalDelegated;
        uint256 readyUnbondLiquidity;
        uint256 totalPendingWithdrawals;
        uint256 totalVestingEscrowed;
        uint256 validatorCount;
    }

    constructor(address vault_, address registry_, address distributor_, address escrow_) {
        vault = LiquidStakingVault(vault_);
        validatorRegistry = ValidatorSetRegistry(registry_);
        rewardDistributor = MultiRewardDistributor(distributor_);
        vestingEscrow = VestingStakeEscrow(escrow_);
    }

    function getOverview() external view returns (StakingOverview memory o) {
        o.totalStaked = vault.totalStaked();
        o.totalDelegated = validatorRegistry.totalDelegatedAcrossValidators();
        o.readyUnbondLiquidity = vault.readyUnbondLiquidity();
        o.totalPendingWithdrawals = vault.totalPendingWithdrawals();
        o.totalVestingEscrowed = vestingEscrow.totalEscrowed();
        o.validatorCount = validatorRegistry.validatorCount();
    }
}
