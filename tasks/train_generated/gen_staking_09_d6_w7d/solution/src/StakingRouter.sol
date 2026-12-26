// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {StakingVault} from "./StakingVault.sol";

/// @title StakingRouter
/// @notice Peripheral user entrypoint routing stakes and reward claims into StakingVault.
contract StakingRouter {
    StakingVault public immutable vault;
    MockERC20 public immutable stakingToken;

    event RoutedStake(address indexed user, uint256 amount);
    event RoutedClaim(address indexed user, uint256 amount);

    constructor(address _vault) {
        require(_vault != address(0), "ZERO_VAULT");
        vault = StakingVault(_vault);
        stakingToken = vault.stakingToken();
    }

    function stakeViaRouter(uint256 amount) external {
        require(amount > 0, "ZERO_AMOUNT");
        require(stakingToken.transferFrom(msg.sender, address(this), amount), "PULL_FAILED");
        require(stakingToken.approve(address(vault), amount), "APPROVE_FAILED");
        vault.stakeFor(msg.sender, amount);
        emit RoutedStake(msg.sender, amount);
    }

    function claimViaRouter() external returns (uint256 claimed) {
        claimed = vault.claimRewardFor(msg.sender);
        emit RoutedClaim(msg.sender, claimed);
    }
}
