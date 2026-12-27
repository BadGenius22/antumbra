// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title CreditAccessControl
/// @notice Role-based governance, guardian freeze, and operational permissions for the credit-line protocol.
contract CreditAccessControl {
    address public admin;
    address public pendingAdmin;

    bool public globalPaused;
    bool public depositsFrozen;

    mapping(address => bool) public isOperator;
    mapping(address => bool) public isGuardian;
    mapping(address => bool) public isLiquidator;
    mapping(address => bool) public isKeeper;

    event AdminTransferProposed(address indexed currentAdmin, address indexed nextAdmin);
    event AdminTransferred(address indexed previousAdmin, address indexed newAdmin);
    event OperatorUpdated(address indexed account, bool allowed);
    event GuardianUpdated(address indexed account, bool allowed);
    event LiquidatorUpdated(address indexed account, bool allowed);
    event KeeperUpdated(address indexed account, bool allowed);
    event GlobalPauseUpdated(bool paused, address indexed actor);
    event DepositsFrozenUpdated(bool frozen, address indexed actor);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    modifier onlyGuardianOrAdmin() {
        require(msg.sender == admin || isGuardian[msg.sender], "ONLY_GUARDIAN");
        _;
    }

    constructor(address _admin) {
        require(_admin != address(0), "ZERO_ADMIN");
        admin = _admin;
        isOperator[_admin] = true;
        isGuardian[_admin] = true;
        isKeeper[_admin] = true;
    }

    function proposeAdmin(address nextAdmin) external onlyAdmin {
        require(nextAdmin != address(0), "ZERO_ADMIN");
        pendingAdmin = nextAdmin;
        emit AdminTransferProposed(admin, nextAdmin);
    }

    function acceptAdmin() external {
        require(msg.sender == pendingAdmin, "ONLY_PENDING_ADMIN");
        address prev = admin;
        admin = pendingAdmin;
        pendingAdmin = address(0);
        emit AdminTransferred(prev, admin);
    }

    function setOperator(address account, bool allowed) external onlyAdmin {
        require(account != address(0), "ZERO_ACCOUNT");
        isOperator[account] = allowed;
        emit OperatorUpdated(account, allowed);
    }

    function setGuardian(address account, bool allowed) external onlyAdmin {
        require(account != address(0), "ZERO_ACCOUNT");
        isGuardian[account] = allowed;
        emit GuardianUpdated(account, allowed);
    }

    function setLiquidator(address account, bool allowed) external onlyAdmin {
        require(account != address(0), "ZERO_ACCOUNT");
        isLiquidator[account] = allowed;
        emit LiquidatorUpdated(account, allowed);
    }

    function setKeeper(address account, bool allowed) external onlyAdmin {
        require(account != address(0), "ZERO_ACCOUNT");
        isKeeper[account] = allowed;
        emit KeeperUpdated(account, allowed);
    }

    function setGlobalPaused(bool paused) external onlyGuardianOrAdmin {
        globalPaused = paused;
        emit GlobalPauseUpdated(paused, msg.sender);
    }

    function setDepositsFrozen(bool frozen) external onlyGuardianOrAdmin {
        depositsFrozen = frozen;
        emit DepositsFrozenUpdated(frozen, msg.sender);
    }

    function hasOperatorAccess(address account) external view returns (bool) {
        return account == admin || isOperator[account];
    }

    function hasKeeperAccess(address account) external view returns (bool) {
        return account == admin || isKeeper[account];
    }
}
