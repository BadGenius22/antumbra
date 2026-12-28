// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

contract LendingAccessControl {
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant GUARDIAN_ROLE = keccak256("GUARDIAN_ROLE");
    bytes32 public constant RISK_ADMIN_ROLE = keccak256("RISK_ADMIN_ROLE");
    bytes32 public constant ORACLE_ADMIN_ROLE = keccak256("ORACLE_ADMIN_ROLE");
    bytes32 public constant LIQUIDATOR_BOT_ROLE = keccak256("LIQUIDATOR_BOT_ROLE");

    address public owner;
    address public pendingOwner;
    bool public paused;
    uint256 public timelockDelay;
    uint256 public proposalCount;

    struct TimelockProposal {
        bytes32 actionHash;
        uint256 readyAt;
        uint256 expiresAt;
        bool executed;
        bool cancelled;
    }

    mapping(bytes32 => mapping(address => bool)) private _roles;
    mapping(uint256 => TimelockProposal) public proposals;

    event OwnershipTransferStarted(address indexed currentOwner, address indexed nextOwner);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event RoleUpdated(bytes32 indexed role, address indexed account, bool granted);
    event PausedStateChanged(bool paused, address indexed actor);
    event ProposalQueued(uint256 indexed id, bytes32 indexed actionHash, uint256 readyAt, uint256 expiresAt);
    event ProposalExecuted(uint256 indexed id, bytes32 indexed actionHash);
    event ProposalCancelled(uint256 indexed id);

    modifier onlyOwner() {
        require(msg.sender == owner, "ONLY_OWNER");
        _;
    }

    modifier onlyGuardianOrOwner() {
        require(msg.sender == owner || _roles[GUARDIAN_ROLE][msg.sender], "ONLY_GUARDIAN");
        _;
    }

    constructor(address admin) {
        require(admin != address(0), "ZERO_ADMIN");
        owner = admin;
        timelockDelay = 86400;
        _roles[ADMIN_ROLE][admin] = true;
        _roles[GUARDIAN_ROLE][admin] = true;
        _roles[RISK_ADMIN_ROLE][admin] = true;
        _roles[ORACLE_ADMIN_ROLE][admin] = true;
        _roles[LIQUIDATOR_BOT_ROLE][admin] = true;
        emit OwnershipTransferred(address(0), admin);
    }

    function hasRole(bytes32 role, address account) public view returns (bool) {
        return account == owner || _roles[role][account];
    }

    function grantRole(bytes32 role, address account) external onlyOwner {
        require(account != address(0), "ZERO_ACCOUNT");
        _roles[role][account] = true;
        emit RoleUpdated(role, account, true);
    }

    function revokeRole(bytes32 role, address account) external onlyOwner {
        _roles[role][account] = false;
        emit RoleUpdated(role, account, false);
    }

    function transferOwnership(address nextOwner) external onlyOwner {
        require(nextOwner != address(0), "ZERO_OWNER");
        pendingOwner = nextOwner;
        emit OwnershipTransferStarted(owner, nextOwner);
    }

    function acceptOwnership() external {
        require(msg.sender == pendingOwner, "NOT_PENDING_OWNER");
        address prev = owner;
        owner = pendingOwner;
        pendingOwner = address(0);
        _roles[ADMIN_ROLE][owner] = true;
        emit OwnershipTransferred(prev, owner);
    }

    function setPaused(bool nextPaused) external onlyGuardianOrOwner {
        paused = nextPaused;
        emit PausedStateChanged(nextPaused, msg.sender);
    }

    function setTimelockDelay(uint256 nextDelay) external onlyOwner {
        require(nextDelay >= 3600 && nextDelay <= 14 days, "INVALID_DELAY");
        timelockDelay = nextDelay;
    }

    function queueProposal(bytes32 actionHash) external onlyOwner returns (uint256 id) {
        id = ++proposalCount;
        uint256 readyAt = block.timestamp + timelockDelay;
        uint256 expiresAt = readyAt + 7 days;
        proposals[id] = TimelockProposal({
            actionHash: actionHash,
            readyAt: readyAt,
            expiresAt: expiresAt,
            executed: false,
            cancelled: false
        });
        emit ProposalQueued(id, actionHash, readyAt, expiresAt);
    }

    function consumeProposal(uint256 id, bytes32 expectedHash) external onlyOwner {
        TimelockProposal storage prop = proposals[id];
        require(prop.actionHash == expectedHash, "HASH_MISMATCH");
        require(!prop.executed && !prop.cancelled, "PROPOSAL_INACTIVE");
        require(block.timestamp >= prop.readyAt, "TIMELOCK_PENDING");
        require(block.timestamp <= prop.expiresAt, "PROPOSAL_EXPIRED");
        prop.executed = true;
        emit ProposalExecuted(id, expectedHash);
    }

    function cancelProposal(uint256 id) external onlyOwner {
        TimelockProposal storage prop = proposals[id];
        require(!prop.executed && !prop.cancelled, "PROPOSAL_INACTIVE");
        prop.cancelled = true;
        emit ProposalCancelled(id);
    }
}
