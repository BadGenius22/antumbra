// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./StakingAccessControl.sol";
import "./StakingMathLib.sol";

contract MultiRewardDistributor {
    using StakingMathLib for uint256;

    struct RewardStream {
        bool active;
        uint256 rewardRate;
        uint256 periodFinish;
        uint256 lastUpdateTime;
        uint256 rewardPerTokenStored;
    }

    StakingAccessControl public immutable accessControl;
    address public stakingVault;

    address[] public rewardTokens;
    mapping(address => bool) public isKnownToken;
    mapping(address => RewardStream) public streams;
    mapping(address => mapping(address => uint256)) public userRewardPerTokenPaid;
    mapping(address => mapping(address => uint256)) public accruedRewards;

    event VaultBound(address indexed vault);
    event RewardTokenAdded(address indexed token);
    event RewardTokenRemoved(address indexed token);
    event RewardFunded(address indexed token, uint256 amount, uint256 duration);
    event RewardPaid(address indexed token, address indexed account, uint256 amount);

    modifier onlyAdmin() {
        require(
            accessControl.hasRole(accessControl.REWARD_ADMIN_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_REWARD_ADMIN"
        );
        _;
    }

    modifier onlyVault() {
        require(msg.sender == stakingVault, "ONLY_VAULT");
        _;
    }

    constructor(address accessControl_) {
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = StakingAccessControl(accessControl_);
    }

    function setStakingVault(address vault_) external onlyAdmin {
        require(vault_ != address(0), "ZERO_VAULT");
        stakingVault = vault_;
        emit VaultBound(vault_);
    }

    function addRewardToken(address token) external onlyAdmin {
        require(token != address(0), "ZERO_TOKEN");
        RewardStream storage stream = streams[token];
        require(!stream.active, "ALREADY_ACTIVE");
        stream.active = true;
        stream.lastUpdateTime = block.timestamp;
        if (!isKnownToken[token]) {
            isKnownToken[token] = true;
            rewardTokens.push(token);
        }
        emit RewardTokenAdded(token);
    }

    function removeRewardToken(address token, uint256 totalStaked) external onlyAdmin {
        RewardStream storage stream = streams[token];
        require(stream.active, "NOT_ACTIVE");
        stream.active = false;
        stream.rewardPerTokenStored = 0;
        stream.rewardRate = 0;
        stream.periodFinish = block.timestamp;
        emit RewardTokenRemoved(token);
    }

    function notifyRewardAmount(address token, uint256 amount, uint256 duration, uint256 totalStaked) external onlyAdmin {
        RewardStream storage stream = streams[token];
        require(stream.active, "STREAM_INACTIVE");
        require(amount > 0 && duration >= 1 hours, "INVALID_FUNDING");
        _updateGlobal(token, totalStaked);

        require(MockERC20(token).transferFrom(msg.sender, address(this), amount), "FUND_TRANSFER_FAIL");

        if (block.timestamp >= stream.periodFinish) {
            stream.rewardRate = amount / duration;
        } else {
            uint256 remaining = stream.periodFinish - block.timestamp;
            uint256 leftover = remaining * stream.rewardRate;
            stream.rewardRate = (amount + leftover) / duration;
        }
        stream.lastUpdateTime = block.timestamp;
        stream.periodFinish = block.timestamp + duration;
        emit RewardFunded(token, amount, duration);
    }

    function lastTimeRewardApplicable(address token) public view returns (uint256) {
        uint256 finish = streams[token].periodFinish;
        return block.timestamp < finish ? block.timestamp : finish;
    }

    function rewardPerToken(address token, uint256 totalStaked) public view returns (uint256) {
        RewardStream storage stream = streams[token];
        if (totalStaked == 0 || !stream.active) {
            return stream.rewardPerTokenStored;
        }
        uint256 applicable = lastTimeRewardApplicable(token);
        if (applicable <= stream.lastUpdateTime) {
            return stream.rewardPerTokenStored;
        }
        uint256 elapsed = applicable - stream.lastUpdateTime;
        return stream.rewardPerTokenStored + ((elapsed * stream.rewardRate * StakingMathLib.WAD) / totalStaked);
    }

    function earned(address token, address account, uint256 userStake, uint256 totalStaked) public view returns (uint256) {
        uint256 rpt = rewardPerToken(token, totalStaked);
        uint256 paid = userRewardPerTokenPaid[token][account];
        uint256 delta = rpt >= paid ? rpt - paid : rpt;
        return accruedRewards[token][account] + ((userStake * delta) / StakingMathLib.WAD);
    }

    function checkpointAccount(address account, uint256 userStake, uint256 totalStaked) external onlyVault {
        for (uint256 i = 0; i < rewardTokens.length; i++) {
            address token = rewardTokens[i];
            _updateGlobal(token, totalStaked);
            if (account != address(0)) {
                accruedRewards[token][account] = earned(token, account, userStake, totalStaked);
                userRewardPerTokenPaid[token][account] = streams[token].rewardPerTokenStored;
            }
        }
    }

    function claimAll(address account, address receiver, uint256 userStake, uint256 totalStaked) external onlyVault returns (uint256 totalPaid) {
        for (uint256 i = 0; i < rewardTokens.length; i++) {
            address token = rewardTokens[i];
            _updateGlobal(token, totalStaked);
            uint256 due = earned(token, account, userStake, totalStaked);
            accruedRewards[token][account] = 0;
            userRewardPerTokenPaid[token][account] = streams[token].rewardPerTokenStored;
            if (due > 0) {
                uint256 bal = MockERC20(token).balanceOf(address(this));
                uint256 payAmt = due > bal ? bal : due;
                if (payAmt > 0) {
                    require(MockERC20(token).transfer(receiver, payAmt), "REWARD_TRANSFER_FAIL");
                    totalPaid += payAmt;
                    emit RewardPaid(token, receiver, payAmt);
                }
            }
        }
    }

    function _updateGlobal(address token, uint256 totalStaked) internal {
        RewardStream storage stream = streams[token];
        if (!stream.active) return;
        stream.rewardPerTokenStored = rewardPerToken(token, totalStaked);
        stream.lastUpdateTime = lastTimeRewardApplicable(token);
    }
}
