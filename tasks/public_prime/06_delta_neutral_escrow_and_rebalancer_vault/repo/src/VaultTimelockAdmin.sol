// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {VaultAccessControl} from "./VaultAccessControl.sol";

/// @title VaultTimelockAdmin
/// @notice Timelocked governance executor for sensitive vault configuration updates.
contract VaultTimelockAdmin {
    struct ScheduledAction {
        address target;
        bytes payload;
        uint256 readyAt;
        bool executed;
        bool cancelled;
    }

    uint256 public constant MIN_DELAY = 1 hours;
    uint256 public constant MAX_DELAY = 30 days;
    uint256 public constant EXPIRY_WINDOW = 14 days;

    VaultAccessControl public immutable acl;
    uint256 public delay;
    uint256 public nextActionId;
    mapping(uint256 => ScheduledAction) public actions;

    event ActionScheduled(uint256 indexed actionId, address indexed target, bytes payload, uint256 readyAt);
    event ActionExecuted(uint256 indexed actionId, address indexed target, bytes result);
    event ActionCancelled(uint256 indexed actionId);
    event DelayChanged(uint256 oldDelay, uint256 newDelay);

    modifier onlyAdmin() {
        require(acl.hasRole(acl.ADMIN_ROLE(), msg.sender), "NOT_ADMIN");
        _;
    }

    constructor(address _acl, uint256 _delay) {
        require(_acl != address(0), "ZERO_ACL");
        require(_delay >= MIN_DELAY && _delay <= MAX_DELAY, "BAD_DELAY");
        acl = VaultAccessControl(_acl);
        delay = _delay;
    }

    function setDelay(uint256 newDelay) external onlyAdmin {
        require(newDelay >= MIN_DELAY && newDelay <= MAX_DELAY, "BAD_DELAY");
        uint256 oldDelay = delay;
        delay = newDelay;
        emit DelayChanged(oldDelay, newDelay);
    }

    function schedule(address target, bytes calldata payload) external onlyAdmin returns (uint256 actionId) {
        require(target != address(0), "ZERO_TARGET");
        require(payload.length >= 4, "EMPTY_PAYLOAD");
        actionId = ++nextActionId;
        uint256 readyAt = block.timestamp + delay;
        actions[actionId] = ScheduledAction({
            target: target,
            payload: payload,
            readyAt: readyAt,
            executed: false,
            cancelled: false
        });
        emit ActionScheduled(actionId, target, payload, readyAt);
    }

    function cancel(uint256 actionId) external {
        require(
            acl.hasRole(acl.ADMIN_ROLE(), msg.sender) || acl.hasRole(acl.GUARDIAN_ROLE(), msg.sender),
            "NOT_AUTHORIZED"
        );
        ScheduledAction storage act = actions[actionId];
        require(act.readyAt != 0 && !act.executed && !act.cancelled, "NOT_PENDING");
        act.cancelled = true;
        emit ActionCancelled(actionId);
    }

    function execute(uint256 actionId) external onlyAdmin returns (bytes memory result) {
        ScheduledAction storage act = actions[actionId];
        require(act.readyAt != 0 && !act.executed && !act.cancelled, "NOT_PENDING");
        require(block.timestamp >= act.readyAt, "DELAY_ACTIVE");
        require(block.timestamp <= act.readyAt + EXPIRY_WINDOW, "ACTION_EXPIRED");

        act.executed = true;
        (bool ok, bytes memory ret) = act.target.call(act.payload);
        require(ok, "CALL_FAILED");
        emit ActionExecuted(actionId, act.target, ret);
        return ret;
    }
}
