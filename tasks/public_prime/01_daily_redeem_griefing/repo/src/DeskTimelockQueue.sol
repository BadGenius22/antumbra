// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title DeskTimelockQueue
/// @notice Governance timelock scheduling delayed parameter and treasury actions with grace windows.
contract DeskTimelockQueue {
    enum ActionState {
        None,
        Queued,
        Ready,
        Expired,
        Executed,
        Cancelled
    }

    struct ScheduledAction {
        address target;
        bytes32 payloadHash;
        uint256 eta;
        bool executed;
        bool cancelled;
    }

    address public admin;
    address public guardian;
    uint256 public minDelay;
    uint256 public gracePeriod;
    uint256 public actionCount;

    mapping(bytes32 => ScheduledAction) public actions;

    event ActionQueued(bytes32 indexed actionId, address indexed target, bytes32 payloadHash, uint256 eta);
    event ActionExecuted(bytes32 indexed actionId, address indexed target, uint256 executedAt);
    event ActionCancelled(bytes32 indexed actionId, address indexed canceller);
    event DelayUpdated(uint256 previousDelay, uint256 nextDelay);
    event GracePeriodUpdated(uint256 previousGrace, uint256 nextGrace);
    event AdminUpdated(address indexed previousAdmin, address indexed nextAdmin);
    event GuardianUpdated(address indexed previousGuardian, address indexed nextGuardian);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    modifier onlyAdminOrGuardian() {
        require(msg.sender == admin || msg.sender == guardian, "ONLY_ADMIN_OR_GUARDIAN");
        _;
    }

    constructor(uint256 _minDelay, uint256 _gracePeriod, address _guardian) {
        require(_minDelay >= 1 hours && _minDelay <= 30 days, "INVALID_DELAY");
        require(_gracePeriod >= 1 hours && _gracePeriod <= 30 days, "INVALID_GRACE");
        require(_guardian != address(0), "ZERO_GUARDIAN");
        admin = msg.sender;
        guardian = _guardian;
        minDelay = _minDelay;
        gracePeriod = _gracePeriod;
    }

    function computeActionId(
        address target,
        bytes32 payloadHash,
        uint256 eta,
        uint256 salt
    ) public pure returns (bytes32) {
        return keccak256(abi.encode(target, payloadHash, eta, salt));
    }

    function queueAction(
        address target,
        bytes32 payloadHash,
        uint256 eta,
        uint256 salt
    ) external onlyAdmin returns (bytes32 actionId) {
        require(target != address(0), "ZERO_TARGET");
        require(payloadHash != bytes32(0), "ZERO_PAYLOAD");
        require(eta >= block.timestamp + minDelay, "ETA_TOO_SOON");

        actionId = computeActionId(target, payloadHash, eta, salt);
        require(actions[actionId].eta == 0, "ACTION_EXISTS");

        actions[actionId] = ScheduledAction({
            target: target,
            payloadHash: payloadHash,
            eta: eta,
            executed: false,
            cancelled: false
        });
        actionCount++;
        emit ActionQueued(actionId, target, payloadHash, eta);
    }

    function markExecuted(bytes32 actionId) external onlyAdmin {
        ScheduledAction storage act = actions[actionId];
        require(act.eta != 0, "UNKNOWN_ACTION");
        require(!act.executed && !act.cancelled, "ACTION_FINALIZED");
        require(block.timestamp >= act.eta, "TOO_EARLY");
        require(block.timestamp <= act.eta + gracePeriod, "ACTION_EXPIRED");

        act.executed = true;
        emit ActionExecuted(actionId, act.target, block.timestamp);
    }

    function cancelAction(bytes32 actionId) external onlyAdminOrGuardian {
        ScheduledAction storage act = actions[actionId];
        require(act.eta != 0, "UNKNOWN_ACTION");
        require(!act.executed && !act.cancelled, "ACTION_FINALIZED");

        act.cancelled = true;
        emit ActionCancelled(actionId, msg.sender);
    }

    function actionState(bytes32 actionId) external view returns (ActionState) {
        ScheduledAction memory act = actions[actionId];
        if (act.eta == 0) return ActionState.None;
        if (act.cancelled) return ActionState.Cancelled;
        if (act.executed) return ActionState.Executed;
        if (block.timestamp < act.eta) return ActionState.Queued;
        if (block.timestamp <= act.eta + gracePeriod) return ActionState.Ready;
        return ActionState.Expired;
    }

    function setMinDelay(uint256 nextDelay) external onlyAdmin {
        require(nextDelay >= 1 hours && nextDelay <= 30 days, "INVALID_DELAY");
        uint256 prev = minDelay;
        minDelay = nextDelay;
        emit DelayUpdated(prev, nextDelay);
    }

    function setGracePeriod(uint256 nextGrace) external onlyAdmin {
        require(nextGrace >= 1 hours && nextGrace <= 30 days, "INVALID_GRACE");
        uint256 prev = gracePeriod;
        gracePeriod = nextGrace;
        emit GracePeriodUpdated(prev, nextGrace);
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
