// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {StakingVault} from "./StakingVault.sol";

/// @title RewardDistributor
/// @notice Epoch coordinator funding StakingVault reward schedules and logging distribution history.
contract RewardDistributor {
    MockERC20 public immutable rewardToken;
    StakingVault public immutable stakingVault;
    address public immutable admin;
    uint256 public epochCount;
    uint256 public totalDistributed;

    event EpochFunded(uint256 indexed epochId, uint256 amount);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    constructor(address _rewardToken, address _stakingVault) {
        require(_rewardToken != address(0) && _stakingVault != address(0), "ZERO_ADDR");
        rewardToken = MockERC20(_rewardToken);
        stakingVault = StakingVault(_stakingVault);
        admin = msg.sender;
    }

    function fundEpoch(uint256 amount) external onlyAdmin {
        require(amount > 0, "ZERO_AMOUNT");
        require(rewardToken.transferFrom(msg.sender, address(this), amount), "FUND_PULL_FAILED");
        require(rewardToken.approve(address(stakingVault), amount), "FUND_APPROVE_FAILED");
        stakingVault.notifyRewardAmount(amount);
        epochCount++;
        totalDistributed += amount;
        emit EpochFunded(epochCount, amount);
    }
}
