// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title BridgeTimelockAdmin
/// @notice Governance timelock scheduling delayed bridge quota, route-peer, and fee configuration actions.
contract BridgeTimelockAdmin {
    enum TimelockStatus {
        Unknown,
        Pending,
        Ready,
        Expired,
        Executed,
        Cancelled
    }

    struct BridgeAction {
        uint32 routeId;
        address target;
        bytes32 actionHash;
        uint256 eta;
        bool executed;
        bool cancelled;
    }

    address public admin;
    address public guardian;
    uint256 public minDelay;
    uint256 public graceWindow;
    uint256 public scheduledCount;

    mapping(bytes32 => BridgeAction) public actions;

    event BridgeActionScheduled(
        bytes32 indexed id,
        uint32 indexed routeId,
        address indexed target,
        bytes32 actionHash,
        uint256 eta
    );
    event BridgeActionExecuted(bytes32 indexed id, uint256 executedAt);
    event BridgeActionCancelled(bytes32 indexed id, address indexed canceller);
    event MinDelayUpdated(uint256 previousDelay, uint256 nextDelay);
    event GraceWindowUpdated(uint256 previousGrace, uint256 nextGrace);
    event GuardianUpdated(address indexed previousGuardian, address indexed nextGuardian);
    event AdminUpdated(address indexed previousAdmin, address indexed nextAdmin);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    modifier onlyAdminOrGuardian() {
        require(msg.sender == admin || msg.sender == guardian, "ONLY_ADMIN_OR_GUARDIAN");
        _;
    }

    constructor(uint256 _minDelay, uint256 _graceWindow, address _guardian) {
        require(_minDelay >= 30 minutes && _minDelay <= 14 days, "INVALID_DELAY");
        require(_graceWindow >= 1 hours && _graceWindow <= 14 days, "INVALID_GRACE");
        require(_guardian != address(0), "ZERO_GUARDIAN");
        admin = msg.sender;
        guardian = _guardian;
        minDelay = _minDelay;
        graceWindow = _graceWindow;
    }

    function computeId(
        uint32 routeId,
        address target,
        bytes32 actionHash,
        uint256 eta,
        uint256 salt
    ) public pure returns (bytes32) {
        return keccak256(abi.encode(routeId, target, actionHash, eta, salt));
    }

    function scheduleAction(
        uint32 routeId,
        address target,
        bytes32 actionHash,
        uint256 eta,
        uint256 salt
    ) external onlyAdmin returns (bytes32 id) {
        require(routeId != 0 && target != address(0), "INVALID_TARGET");
        require(actionHash != bytes32(0), "ZERO_HASH");
        require(eta >= block.timestamp + minDelay, "ETA_TOO_SOON");

        id = computeId(routeId, target, actionHash, eta, salt);
        require(actions[id].eta == 0, "ACTION_EXISTS");

        actions[id] = BridgeAction({
            routeId: routeId,
            target: target,
            actionHash: actionHash,
            eta: eta,
            executed: false,
            cancelled: false
        });
        scheduledCount++;
        emit BridgeActionScheduled(id, routeId, target, actionHash, eta);
    }

    function markExecuted(bytes32 id) external onlyAdmin {
        BridgeAction storage act = actions[id];
        require(act.eta != 0, "UNKNOWN_ACTION");
        require(!act.executed && !act.cancelled, "FINALIZED");
        require(block.timestamp >= act.eta, "TOO_EARLY");
        require(block.timestamp <= act.eta + graceWindow, "EXPIRED");

        act.executed = true;
        emit BridgeActionExecuted(id, block.timestamp);
    }

    function cancelAction(bytes32 id) external onlyAdminOrGuardian {
        BridgeAction storage act = actions[id];
        require(act.eta != 0, "UNKNOWN_ACTION");
        require(!act.executed && !act.cancelled, "FINALIZED");

        act.cancelled = true;
        emit BridgeActionCancelled(id, msg.sender);
    }

    function statusOf(bytes32 id) external view returns (TimelockStatus) {
        BridgeAction memory act = actions[id];
        if (act.eta == 0) return TimelockStatus.Unknown;
        if (act.cancelled) return TimelockStatus.Cancelled;
        if (act.executed) return TimelockStatus.Executed;
        if (block.timestamp < act.eta) return TimelockStatus.Pending;
        if (block.timestamp <= act.eta + graceWindow) return TimelockStatus.Ready;
        return TimelockStatus.Expired;
    }

    function setMinDelay(uint256 nextDelay) external onlyAdmin {
        require(nextDelay >= 30 minutes && nextDelay <= 14 days, "INVALID_DELAY");
        uint256 prev = minDelay;
        minDelay = nextDelay;
        emit MinDelayUpdated(prev, nextDelay);
    }

    function setGraceWindow(uint256 nextGrace) external onlyAdmin {
        require(nextGrace >= 1 hours && nextGrace <= 14 days, "INVALID_GRACE");
        uint256 prev = graceWindow;
        graceWindow = nextGrace;
        emit GraceWindowUpdated(prev, nextGrace);
    }

    function setGuardian(address nextGuardian) external onlyAdmin {
        require(nextGuardian != address(0), "ZERO_GUARDIAN");
        address prev = guardian;
        guardian = nextGuardian;
        emit GuardianUpdated(prev, nextGuardian);
    }

    function transferAdmin(address nextAdmin) external onlyAdmin {
        require(nextAdmin != address(0), "ZERO_ADMIN");
        address prev = admin;
        admin = nextAdmin;
        emit AdminUpdated(prev, nextAdmin);
    }
}
