// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./LiquidStakingVault.sol";
import "./MockERC20.sol";

contract StakingDelegationRouter {
    MockERC20 public immutable stakeToken;
    LiquidStakingVault public immutable vault;

    uint256 public routedStakeVolume;

    event RoutedStake(address indexed caller, address indexed beneficiary, uint256 validatorId, uint256 amount);

    constructor(address stakeToken_, address vault_) {
        require(stakeToken_ != address(0) && vault_ != address(0), "ZERO_ADDR");
        stakeToken = MockERC20(stakeToken_);
        vault = LiquidStakingVault(vault_);
    }

    function stakeOnBehalf(uint256 validatorId, uint256 amount, address beneficiary) external returns (uint256 chosen) {
        require(beneficiary != address(0) && amount > 0, "INVALID_INPUT");
        require(stakeToken.transferFrom(msg.sender, address(this), amount), "PULL_FAIL");
        stakeToken.approve(address(vault), amount);
        chosen = vault.stake(validatorId, amount, beneficiary);
        routedStakeVolume += amount;
        emit RoutedStake(msg.sender, beneficiary, chosen, amount);
    }
}
