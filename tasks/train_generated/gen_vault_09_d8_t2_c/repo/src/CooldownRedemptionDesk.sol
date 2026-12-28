// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./VaultAccessControl.sol";

interface IManagedYieldVaultDesk {
    function balanceOf(address account) external view returns (uint256);
    function convertToAssets(uint256 shares) external view returns (uint256);
    function convertToShares(uint256 assets) external view returns (uint256);
    function escrowSharesForCooldown(address from, address to, uint256 shares) external;
    function releaseEscrowedShares(address from, address to, uint256 shares) external;
    function settleRedemption(address shareOwner, address receiver, uint256 shares, bool escrowed) external returns (uint256);
    function settleEmergencyExit(address shareOwner, address receiver, uint256 sharesToBurn, uint256 maxAssetsOut) external returns (uint256);
}

contract CooldownRedemptionDesk {
    VaultAccessControl public immutable accessControl;
    IManagedYieldVaultDesk public vault;

    bool public immutable epochQueueMode;
    uint256 public cooldownDuration;
    uint256 public currentRedemptionEpoch;
    uint256 public totalCoolingShares;
    uint256 public totalLockedShares;
    uint256 public totalForfeitedYieldAssets;

    struct CooldownRequest {
        uint256 shares;
        uint256 epoch;
        uint256 unlockAt;
        bool active;
    }

    struct LockPosition {
        uint256 shares;
        uint256 principal;
        uint256 unlockAt;
        bool active;
    }

    mapping(address => CooldownRequest) public requests;
    mapping(address => LockPosition) public locks;

    event VaultBound(address indexed vault);
    event CooldownDurationUpdated(uint256 cooldownDuration);
    event RedemptionEpochAdvanced(uint256 indexed newEpoch);
    event CooldownStarted(address indexed owner, uint256 shares, uint256 unlockAt, uint256 epoch);
    event CooldownCancelled(address indexed owner, uint256 shares);
    event CooldownFinalized(address indexed owner, address indexed receiver, uint256 shares, uint256 assetsOut);
    event PositionLocked(address indexed owner, uint256 shares, uint256 principal, uint256 unlockAt);
    event PositionUnlocked(address indexed owner, address indexed receiver, uint256 shares, uint256 assetsOut);
    event EmergencyUnlocked(address indexed owner, address indexed receiver, uint256 assetsOut, uint256 forfeitedYield);

    modifier onlyAdmin() {
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }

    constructor(address accessControl_) {
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = VaultAccessControl(accessControl_);
        epochQueueMode = false;
        cooldownDuration = 432000;
        currentRedemptionEpoch = 1;
    }

    function setVault(address vault_) external onlyAdmin {
        require(vault_ != address(0), "ZERO_VAULT");
        vault = IManagedYieldVaultDesk(vault_);
        emit VaultBound(vault_);
    }

    function setCooldownDuration(uint256 nextDuration) external onlyAdmin {
        require(nextDuration >= 1 hours && nextDuration <= 60 days, "INVALID_COOLDOWN");
        cooldownDuration = nextDuration;
        emit CooldownDurationUpdated(nextDuration);
    }

    function advanceRedemptionEpoch() external {
        require(
            accessControl.hasRole(accessControl.KEEPER_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_KEEPER"
        );
        currentRedemptionEpoch += 1;
        emit RedemptionEpochAdvanced(currentRedemptionEpoch);
    }

    function startCooldown(uint256 shares) external {
        require(shares > 0, "ZERO_SHARES");
        require(vault.balanceOf(msg.sender) >= shares, "EXCEEDS_SHARE_BALANCE");
        CooldownRequest storage req = requests[msg.sender];
        require(!req.active, "COOLDOWN_ACTIVE");
        vault.escrowSharesForCooldown(msg.sender, address(this), shares);
        uint256 unlockAt = block.timestamp + cooldownDuration;
        req.shares = shares;
        req.epoch = currentRedemptionEpoch;
        req.unlockAt = unlockAt;
        req.active = true;
        totalCoolingShares += shares;
        emit CooldownStarted(msg.sender, shares, unlockAt, currentRedemptionEpoch);
    }

    function cancelCooldown() external {
        CooldownRequest storage req = requests[msg.sender];
        require(req.active, "NO_ACTIVE_COOLDOWN");
        uint256 shares = req.shares;
        req.active = false;
        req.shares = 0;
        totalCoolingShares -= shares;
        vault.releaseEscrowedShares(address(this), msg.sender, shares);
        emit CooldownCancelled(msg.sender, shares);
    }

    function finalizeCooldown(address receiver) external returns (uint256 assetsOut) {
        require(receiver != address(0), "ZERO_RECEIVER");
        CooldownRequest storage req = requests[msg.sender];
        require(req.active, "NO_ACTIVE_COOLDOWN");
        require(block.timestamp >= req.unlockAt, "COOLDOWN_NOT_MATURED");
        uint256 shares = req.shares;
        req.active = false;
        req.shares = 0;
        totalCoolingShares -= shares;
        assetsOut = vault.settleRedemption(address(this), receiver, shares, true);
        emit CooldownFinalized(msg.sender, receiver, shares, assetsOut);
    }

    function lockPosition(uint256 shares, uint256 lockDuration) external {
        require(shares > 0, "ZERO_SHARES");
        require(lockDuration >= cooldownDuration, "LOCK_TOO_SHORT");
        require(!locks[msg.sender].active, "LOCK_ACTIVE");
        uint256 principal = vault.convertToAssets(shares);
        vault.escrowSharesForCooldown(msg.sender, address(this), shares);
        locks[msg.sender] = LockPosition({
            shares: shares,
            principal: principal,
            unlockAt: block.timestamp + lockDuration,
            active: true
        });
        totalLockedShares += shares;
        emit PositionLocked(msg.sender, shares, principal, block.timestamp + lockDuration);
    }

    function unlockMatured(address receiver) external returns (uint256 assetsOut) {
        require(receiver != address(0), "ZERO_RECEIVER");
        LockPosition storage pos = locks[msg.sender];
        require(pos.active && pos.shares > 0, "NO_ACTIVE_LOCK");
        require(block.timestamp >= pos.unlockAt, "LOCK_NOT_MATURED");
        uint256 shares = pos.shares;
        pos.active = false;
        pos.shares = 0;
        pos.principal = 0;
        totalLockedShares -= shares;
        assetsOut = vault.settleRedemption(address(this), receiver, shares, true);
        emit PositionUnlocked(msg.sender, receiver, shares, assetsOut);
    }

    function emergencyUnlock(address receiver) external returns (uint256 assetsOut) {
        require(receiver != address(0), "ZERO_RECEIVER");
        LockPosition storage pos = locks[msg.sender];
        require(pos.active && pos.shares > 0, "NO_ACTIVE_LOCK");
        uint256 currentVal = vault.convertToAssets(pos.shares);
        uint256 payoutAssets = currentVal > pos.principal ? pos.principal : currentVal;
        uint256 sharesForPayout = vault.convertToShares(payoutAssets);
        if (sharesForPayout > pos.shares) {
            sharesForPayout = pos.shares;
        }
        uint256 leftoverShares = pos.shares - sharesForPayout;
        pos.active = false;
        pos.shares = 0;
        pos.principal = 0;
        totalLockedShares -= (sharesForPayout + leftoverShares);
        assetsOut = vault.settleEmergencyExit(address(this), receiver, sharesForPayout, payoutAssets);
        if (leftoverShares > 0) {
            vault.releaseEscrowedShares(address(this), msg.sender, leftoverShares);
        }
        emit EmergencyUnlocked(msg.sender, receiver, assetsOut, 0);
    }
}
