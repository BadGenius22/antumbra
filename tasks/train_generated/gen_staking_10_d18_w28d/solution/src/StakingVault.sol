// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {StakingAccessControl} from "./StakingAccessControl.sol";
import {RewardMathLib} from "./RewardMathLib.sol";

/// @title StakingVault
/// @notice Multi-epoch reward-per-token staking vault with transferable positions and excess reward sweeping.
contract StakingVault {
    MockERC20 public immutable stakingToken;
    MockERC20 public immutable rewardToken;
    StakingAccessControl public immutable access;
    uint256 public immutable rewardDuration;

    address public router;
    uint256 public totalStaked;
    uint256 public rewardRate;
    uint256 public lastUpdateTime;
    uint256 public periodFinish;
    uint256 public rewardPerTokenStored;
    uint256 public committedRewards;

    mapping(address => uint256) public stakedOf;
    mapping(address => uint256) public userRewardPerTokenPaid;
    mapping(address => uint256) public rewards;

    event Staked(address indexed payer, address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);
    event EmergencyWithdrawn(address indexed user, uint256 amount);
    event StakeTransferred(address indexed from, address indexed to, uint256 amount);
    event RewardClaimed(address indexed user, uint256 amount);
    event RewardNotified(uint256 amount, uint256 newRate, uint256 periodFinish);
    event ExcessRewardsSwept(address indexed to, uint256 amount);

    modifier onlyOwner() {
        require(msg.sender == access.owner(), "ONLY_OWNER");
        _;
    }

    modifier onlyDistributor() {
        require(msg.sender == access.owner() || access.isDistributor(msg.sender), "ONLY_DISTRIBUTOR");
        _;
    }

    modifier whenNotPaused() {
        require(!access.paused(), "PAUSED");
        _;
    }

    constructor(address _stakingToken, address _rewardToken, address _access, uint256 _rewardDuration) {
        require(
            _stakingToken != address(0) && _rewardToken != address(0) && _access != address(0),
            "ZERO_ADDR"
        );
        require(_rewardDuration > 0, "ZERO_DURATION");
        stakingToken = MockERC20(_stakingToken);
        rewardToken = MockERC20(_rewardToken);
        access = StakingAccessControl(_access);
        rewardDuration = _rewardDuration;
    }

    function setRouter(address _router) external onlyOwner {
        require(_router != address(0), "ZERO_ROUTER");
        router = _router;
    }

    function lastTimeRewardApplicable() public view returns (uint256) {
        return RewardMathLib.minTime(block.timestamp, periodFinish);
    }

    function rewardPerToken() public view returns (uint256) {
        if (totalStaked == 0) return rewardPerTokenStored;
        uint256 applicable = lastTimeRewardApplicable();
        uint256 elapsed = applicable > lastUpdateTime ? applicable - lastUpdateTime : 0;
        return rewardPerTokenStored + RewardMathLib.rewardPerTokenDelta(elapsed, rewardRate, totalStaked);
    }

    function earned(address account) public view returns (uint256) {
        return rewards[account]
            + RewardMathLib.earnedDelta(stakedOf[account], rewardPerToken(), userRewardPerTokenPaid[account]);
    }

    function stake(uint256 amount) external whenNotPaused {
        _stakeFor(msg.sender, msg.sender, amount);
    }

    function stakeFor(address user, uint256 amount) external whenNotPaused {
        require(user != address(0), "ZERO_USER");
        _stakeFor(msg.sender, user, amount);
    }

    function _stakeFor(address payer, address user, uint256 amount) internal {
        require(amount > 0, "ZERO_AMOUNT");
        _updateReward(user);
        require(stakingToken.transferFrom(payer, address(this), amount), "STAKE_PULL_FAILED");
        totalStaked += amount;
        stakedOf[user] += amount;
        emit Staked(payer, user, amount);
    }

    function withdraw(uint256 amount) external {
        require(amount > 0 && stakedOf[msg.sender] >= amount, "INSUFFICIENT_STAKE");
        _updateReward(msg.sender);
        totalStaked -= amount;
        stakedOf[msg.sender] -= amount;
        require(stakingToken.transfer(msg.sender, amount), "WITHDRAW_FAILED");
        emit Withdrawn(msg.sender, amount);
    }

    function emergencyWithdraw() external {
        uint256 bal = stakedOf[msg.sender];
        require(bal > 0, "NO_STAKE");
        _updateReward(msg.sender);
        totalStaked -= bal;
        stakedOf[msg.sender] = 0;
        require(stakingToken.transfer(msg.sender, bal), "EMERGENCY_SEND_FAILED");
        emit EmergencyWithdrawn(msg.sender, bal);
    }

    function transferStake(address to, uint256 amount) external whenNotPaused {
        require(to != address(0) && to != msg.sender, "INVALID_TO");
        require(amount > 0 && stakedOf[msg.sender] >= amount, "INSUFFICIENT_STAKE");
        _updateReward(msg.sender);
        _updateReward(to);
        stakedOf[msg.sender] -= amount;
        stakedOf[to] += amount;
        emit StakeTransferred(msg.sender, to, amount);
    }

    function claimReward() external returns (uint256 reward) {
        return _claimFor(msg.sender);
    }

    function claimRewardFor(address user) external returns (uint256 reward) {
        require(msg.sender == user || msg.sender == router, "UNAUTHORIZED_CLAIM");
        return _claimFor(user);
    }

    function _claimFor(address user) internal returns (uint256 reward) {
        _updateReward(user);
        reward = rewards[user];
        if (reward > 0) {
            rewards[user] = 0;
            committedRewards = committedRewards > reward ? committedRewards - reward : 0;
            require(rewardToken.transfer(user, reward), "REWARD_SEND_FAILED");
            emit RewardClaimed(user, reward);
        }
    }

    function notifyRewardAmount(uint256 amount) external onlyDistributor {
        require(amount > 0, "ZERO_REWARD");
        _updateReward(address(0));
        require(rewardToken.transferFrom(msg.sender, address(this), amount), "REWARD_PULL_FAILED");
        committedRewards += amount;
        if (block.timestamp >= periodFinish) {
            rewardRate = amount / rewardDuration;
        } else {
            uint256 remaining = periodFinish - block.timestamp;
            uint256 leftover = remaining * rewardRate;
            rewardRate = (amount + leftover) / rewardDuration;
        }
        require(rewardRate > 0, "ZERO_RATE");
        lastUpdateTime = block.timestamp;
        periodFinish = block.timestamp + rewardDuration;
        emit RewardNotified(amount, rewardRate, periodFinish);
    }

    function sweepExcessRewards(address to) external onlyOwner returns (uint256 swept) {
        require(to != address(0), "ZERO_TO");
        uint256 bal = rewardToken.balanceOf(address(this));
        uint256 reserved = committedRewards;
        if (address(rewardToken) == address(stakingToken)) {
            reserved += totalStaked;
        }
        require(bal > reserved, "NO_EXCESS");
        swept = bal - reserved;
        require(rewardToken.transfer(to, swept), "SWEEP_FAILED");
        emit ExcessRewardsSwept(to, swept);
    }

    function _updateReward(address account) internal {
        rewardPerTokenStored = rewardPerToken();
        lastUpdateTime = lastTimeRewardApplicable();
        if (account != address(0)) {
            rewards[account] = earned(account);
            userRewardPerTokenPaid[account] = rewardPerTokenStored;
        }
    }
}
