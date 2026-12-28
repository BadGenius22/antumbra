// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title VaultAccessControl
/// @notice Role-based governance and operational permission registry for the delta-neutral vault system.
contract VaultAccessControl {
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant STRATEGIST_ROLE = keccak256("STRATEGIST_ROLE");
    bytes32 public constant REBALANCER_ROLE = keccak256("REBALANCER_ROLE");
    bytes32 public constant TREASURY_ROLE = keccak256("TREASURY_ROLE");
    bytes32 public constant DISTRIBUTOR_ROLE = keccak256("DISTRIBUTOR_ROLE");
    bytes32 public constant GUARDIAN_ROLE = keccak256("GUARDIAN_ROLE");

    mapping(bytes32 => mapping(address => bool)) private _roles;
    mapping(bytes32 => uint256) public roleMemberCount;
    bool public paused;

    event RoleGranted(bytes32 indexed role, address indexed account, address indexed sender);
    event RoleRevoked(bytes32 indexed role, address indexed account, address indexed sender);
    event PauseUpdated(bool paused, address indexed caller);

    modifier onlyAdmin() {
        require(_roles[ADMIN_ROLE][msg.sender], "NOT_ADMIN");
        _;
    }

    constructor(address initialAdmin) {
        require(initialAdmin != address(0), "ZERO_ADMIN");
        _grantRole(ADMIN_ROLE, initialAdmin);
        _grantRole(STRATEGIST_ROLE, initialAdmin);
        _grantRole(REBALANCER_ROLE, initialAdmin);
        _grantRole(TREASURY_ROLE, initialAdmin);
        _grantRole(DISTRIBUTOR_ROLE, initialAdmin);
        _grantRole(GUARDIAN_ROLE, initialAdmin);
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

    function setPaused(bool _paused) external {
        require(
            _roles[GUARDIAN_ROLE][msg.sender] || _roles[ADMIN_ROLE][msg.sender],
            "NOT_GUARDIAN"
        );
        paused = _paused;
        emit PauseUpdated(_paused, msg.sender);
    }

    function _grantRole(bytes32 role, address account) internal {
        if (!_roles[role][account]) {
            _roles[role][account] = true;
            roleMemberCount[role] += 1;
            emit RoleGranted(role, account, msg.sender);
        }
    }
}
