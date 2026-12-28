// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TrancheAccessControl} from "./TrancheAccessControl.sol";

/// @title TrancheTimelockController
/// @notice Governance timelock queuing and executing administrative actions with minimum delay enforcement.
contract TrancheTimelockController {
    struct QueuedOp {
        address target;
        bytes data;
        uint256 eta;
        bool executed;
        bool cancelled;
    }

    uint256 public constant MIN_DELAY = 1 hours;
    uint256 public constant MAX_DELAY = 30 days;
    uint256 public constant GRACE_PERIOD = 14 days;

    TrancheAccessControl public immutable acl;
    uint256 public delay;
    uint256 public nextOpId;
    mapping(uint256 => QueuedOp) public operations;

    event OperationQueued(uint256 indexed opId, address indexed target, bytes data, uint256 eta);
    event OperationExecuted(uint256 indexed opId, address indexed target, bytes result);
    event OperationCancelled(uint256 indexed opId);
    event DelayUpdated(uint256 oldDelay, uint256 newDelay);

    modifier onlyAdmin() {
        require(acl.hasRole(acl.ADMIN_ROLE(), msg.sender), "NOT_ADMIN");
        _;
    }

    constructor(address _acl, uint256 _initialDelay) {
        require(_acl != address(0), "ZERO_ACL");
        require(_initialDelay >= MIN_DELAY && _initialDelay <= MAX_DELAY, "BAD_DELAY");
        acl = TrancheAccessControl(_acl);
        delay = _initialDelay;
    }

    function setDelay(uint256 newDelay) external onlyAdmin {
        require(newDelay >= MIN_DELAY && newDelay <= MAX_DELAY, "BAD_DELAY");
        uint256 oldDelay = delay;
        delay = newDelay;
        emit DelayUpdated(oldDelay, newDelay);
    }

    function queueOperation(address target, bytes calldata data) external onlyAdmin returns (uint256 opId) {
        require(target != address(0), "ZERO_TARGET");
        require(data.length >= 4, "EMPTY_CALLDATA");
        opId = ++nextOpId;
        uint256 eta = block.timestamp + delay;
        operations[opId] = QueuedOp({
            target: target,
            data: data,
            eta: eta,
            executed: false,
            cancelled: false
        });
        emit OperationQueued(opId, target, data, eta);
    }

    function cancelOperation(uint256 opId) external {
        require(
            acl.hasRole(acl.ADMIN_ROLE(), msg.sender) || acl.hasRole(acl.GUARDIAN_ROLE(), msg.sender),
            "NOT_AUTHORIZED"
        );
        QueuedOp storage op = operations[opId];
        require(op.eta != 0 && !op.executed && !op.cancelled, "NOT_PENDING");
        op.cancelled = true;
        emit OperationCancelled(opId);
    }

    function executeOperation(uint256 opId) external onlyAdmin returns (bytes memory result) {
        QueuedOp storage op = operations[opId];
        require(op.eta != 0 && !op.executed && !op.cancelled, "NOT_PENDING");
        require(block.timestamp >= op.eta, "TIMELOCK_ACTIVE");
        require(block.timestamp <= op.eta + GRACE_PERIOD, "OP_EXPIRED");

        op.executed = true;
        (bool ok, bytes memory ret) = op.target.call(op.data);
        require(ok, "EXEC_FAILED");
        emit OperationExecuted(opId, op.target, ret);
        return ret;
    }

    function isExecutable(uint256 opId) external view returns (bool) {
        QueuedOp storage op = operations[opId];
        return
            op.eta != 0 &&
            !op.executed &&
            !op.cancelled &&
            block.timestamp >= op.eta &&
            block.timestamp <= op.eta + GRACE_PERIOD;
    }
}
