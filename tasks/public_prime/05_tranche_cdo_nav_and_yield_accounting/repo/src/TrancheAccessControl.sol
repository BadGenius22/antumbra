// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title TrancheAccessControl
/// @notice Role-based governance and operational permission registry for the tranche CDO protocol.
contract TrancheAccessControl {
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant RISK_MANAGER_ROLE = keccak256("RISK_MANAGER_ROLE");
    bytes32 public constant SLEEVE_MANAGER_ROLE = keccak256("SLEEVE_MANAGER_ROLE");
    bytes32 public constant COMPLIANCE_ROLE = keccak256("COMPLIANCE_ROLE");
    bytes32 public constant FEE_MANAGER_ROLE = keccak256("FEE_MANAGER_ROLE");
    bytes32 public constant GUARDIAN_ROLE = keccak256("GUARDIAN_ROLE");
    bytes32 public constant KEEPER_ROLE = keccak256("KEEPER_ROLE");

    mapping(bytes32 => mapping(address => bool)) private _roles;
    mapping(bytes32 => uint256) public roleMemberCount;
    bool public globalPaused;

    event RoleGranted(bytes32 indexed role, address indexed account, address indexed sender);
    event RoleRevoked(bytes32 indexed role, address indexed account, address indexed sender);
    event GlobalPauseUpdated(bool paused, address indexed caller);

    modifier onlyAdmin() {
        require(_roles[ADMIN_ROLE][msg.sender], "NOT_ADMIN");
        _;
    }

    constructor(address initialAdmin) {
        require(initialAdmin != address(0), "ZERO_ADMIN");
        _grantRole(ADMIN_ROLE, initialAdmin);
        _grantRole(RISK_MANAGER_ROLE, initialAdmin);
        _grantRole(SLEEVE_MANAGER_ROLE, initialAdmin);
        _grantRole(COMPLIANCE_ROLE, initialAdmin);
        _grantRole(FEE_MANAGER_ROLE, initialAdmin);
        _grantRole(GUARDIAN_ROLE, initialAdmin);
        _grantRole(KEEPER_ROLE, initialAdmin);
    }

    function hasRole(bytes32 role, address account) external view returns (bool) {
        return _roles[role][account];
    }

    function grantRole(bytes32 role, address account) external onlyAdmin {
        require(account != address(0), "ZERO_ACCOUNT");
        _grantRole(role, account);
    }

    function revokeRole(bytes32 role, address account) external onlyAdmin {
        if (role == ADMIN_ROLE) {
            require(roleMemberCount[ADMIN_ROLE] > 1, "LAST_ADMIN");
        }
        if (_roles[role][account]) {
            _roles[role][account] = false;
            roleMemberCount[role] -= 1;
            emit RoleRevoked(role, account, msg.sender);
        }
    }

    function setGlobalPaused(bool paused) external {
        require(
            _roles[GUARDIAN_ROLE][msg.sender] || _roles[ADMIN_ROLE][msg.sender],
            "NOT_GUARDIAN"
        );
        globalPaused = paused;
        emit GlobalPauseUpdated(paused, msg.sender);
    }

    function _grantRole(bytes32 role, address account) internal {
        if (!_roles[role][account]) {
            _roles[role][account] = true;
            roleMemberCount[role] += 1;
            emit RoleGranted(role, account, msg.sender);
        }
    }
}
