// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";

/// @title VaultFeeCollector
/// @notice Treasury receiver tracking protocol fee receipts swept from ManagedYieldVault.
contract VaultFeeCollector {
    MockERC20 public immutable asset;
    address public immutable treasury;
    uint256 public totalReceived;

    event FeesLogged(address indexed caller, uint256 amount);

    constructor(address _asset, address _treasury) {
        require(_asset != address(0) && _treasury != address(0), "ZERO_ADDR");
        asset = MockERC20(_asset);
        treasury = _treasury;
    }

    function notifyReceipt(uint256 amount) external {
        require(amount > 0, "ZERO_AMOUNT");
        totalReceived += amount;
        emit FeesLogged(msg.sender, amount);
    }

    function collectorBalance() external view returns (uint256) {
        return asset.balanceOf(address(this));
    }
}
