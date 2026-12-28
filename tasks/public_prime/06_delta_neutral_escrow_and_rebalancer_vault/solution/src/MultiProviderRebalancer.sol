// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockUnderlyingToken} from "./MockUnderlyingToken.sol";
import {VaultAccessControl} from "./VaultAccessControl.sol";
import {YieldProviderMock} from "./YieldProviderMock.sol";
import {VaultMathLib} from "./VaultMathLib.sol";

/// @title MultiProviderRebalancer
/// @notice Allocates vault reserves across ordered lending yield providers and sources liquidity for redemptions.
contract MultiProviderRebalancer {
    MockUnderlyingToken public immutable asset;
    VaultAccessControl public immutable acl;
    address public vault;

    YieldProviderMock[] public providers;
    mapping(address => bool) public isRegisteredProvider;

    event VaultConfigured(address indexed vault);
    event ProviderAdded(address indexed provider, uint256 index);
    event RebalancedToProvider(uint256 indexed providerIndex, uint256 amount);
    event RebalancedBetweenProviders(uint256 indexed fromIndex, uint256 indexed toIndex, uint256 amount);
    event WithdrawnForVault(address indexed receiver, uint256 requested, uint256 received);

    modifier onlyVault() {
        require(msg.sender == vault, "ONLY_VAULT");
        _;
    }

    modifier onlyRebalancer() {
        require(
            acl.hasRole(acl.REBALANCER_ROLE(), msg.sender) || acl.hasRole(acl.ADMIN_ROLE(), msg.sender),
            "NOT_REBALANCER"
        );
        _;
    }

    modifier onlyAdmin() {
        require(acl.hasRole(acl.ADMIN_ROLE(), msg.sender), "NOT_ADMIN");
        _;
    }

    constructor(address _asset, address _acl) {
        require(_asset != address(0) && _acl != address(0), "ZERO_ADDR");
        asset = MockUnderlyingToken(_asset);
        acl = VaultAccessControl(_acl);
    }

    function setVault(address _vault) external onlyAdmin {
        require(_vault != address(0), "ZERO_VAULT");
        require(vault == address(0), "VAULT_SET");
        vault = _vault;
        emit VaultConfigured(_vault);
    }

    function addProvider(address provider) external onlyAdmin returns (uint256 index) {
        require(provider != address(0), "ZERO_PROVIDER");
        require(!isRegisteredProvider[provider], "ALREADY_REGISTERED");
        YieldProviderMock p = YieldProviderMock(provider);
        require(address(p.asset()) == address(asset), "ASSET_MISMATCH");

        isRegisteredProvider[provider] = true;
        providers.push(p);
        index = providers.length - 1;
        emit ProviderAdded(provider, index);
    }

    function depositToProvider(uint256 providerIndex, uint256 amount) external onlyRebalancer {
        require(providerIndex < providers.length, "BAD_PROVIDER");
        require(amount > 0, "ZERO_AMOUNT");
        require(asset.transferFrom(msg.sender, address(this), amount), "TRANSFER_FAIL");
        YieldProviderMock p = providers[providerIndex];
        require(asset.approve(address(p), amount), "APPROVE_FAIL");
        p.deposit(amount);
        emit RebalancedToProvider(providerIndex, amount);
    }

    function depositFromVault(uint256 providerIndex, uint256 amount) external onlyVault {
        require(providerIndex < providers.length, "BAD_PROVIDER");
        if (amount == 0) return;
        require(asset.transferFrom(msg.sender, address(this), amount), "TRANSFER_FAIL");
        YieldProviderMock p = providers[providerIndex];
        require(asset.approve(address(p), amount), "APPROVE_FAIL");
        p.deposit(amount);
        emit RebalancedToProvider(providerIndex, amount);
    }

    function rebalance(uint256 fromIndex, uint256 toIndex, uint256 amount) external onlyRebalancer {
        require(fromIndex < providers.length && toIndex < providers.length, "BAD_PROVIDER");
        require(fromIndex != toIndex, "SAME_PROVIDER");
        require(amount > 0, "ZERO_AMOUNT");

        uint256 balBefore = asset.balanceOf(address(this));
        providers[fromIndex].withdraw(amount, address(this));
        uint256 received = asset.balanceOf(address(this)) - balBefore;
        require(received > 0, "ZERO_RECEIVED");

        require(asset.approve(address(providers[toIndex]), received), "APPROVE_FAIL");
        providers[toIndex].deposit(received);
        emit RebalancedBetweenProviders(fromIndex, toIndex, received);
    }

    /// @notice Withdraws requested liquidity using immediately withdrawable amounts with isolated provider fallback.
    function withdrawForVault(uint256 amount, address receiver) external onlyVault returns (uint256 withdrawn) {
        require(receiver != address(0), "ZERO_RECEIVER");
        if (amount == 0) return 0;

        uint256 remaining = amount;
        uint256 len = providers.length;
        for (uint256 i = 0; i < len && remaining > 0; ++i) {
            YieldProviderMock p = providers[i];
            uint256 avail;
            try p.maxWithdrawable(address(this)) returns (uint256 m) {
                avail = m;
            } catch {
                continue;
            }
            if (avail == 0) continue;

            uint256 toPull = VaultMathLib.min(remaining, avail);
            uint256 balBefore = asset.balanceOf(receiver);
            try p.withdraw(toPull, receiver) {} catch {
                continue;
            }
            uint256 received = asset.balanceOf(receiver) - balBefore;
            uint256 applied = VaultMathLib.min(received, remaining);
            remaining -= applied;
            withdrawn += received;
        }

        require(remaining == 0, "INSUFFICIENT_PROVIDER_LIQUIDITY");
        emit WithdrawnForVault(receiver, amount, withdrawn);
    }

    /// @notice Returns the true recoverable position balance excluding persistent lostAssets bad debt.
    function providerBalance(uint256 providerIndex) public view returns (uint256) {
        require(providerIndex < providers.length, "BAD_PROVIDER");
        return providers[providerIndex].getRecoverableBalance(address(this));
    }

    /// @notice Aggregates true recoverable balances across all registered yield providers.
    function totalRebalancerAssets() external view returns (uint256 total) {
        uint256 len = providers.length;
        for (uint256 i = 0; i < len; ++i) {
            total += providers[i].getRecoverableBalance(address(this));
        }
    }

    function totalImmediatelyWithdrawable() external view returns (uint256 total) {
        uint256 len = providers.length;
        for (uint256 i = 0; i < len; ++i) {
            total += providers[i].maxWithdrawable(address(this));
        }
    }

    function providerCount() external view returns (uint256) {
        return providers.length;
    }
}
