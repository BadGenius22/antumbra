// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title CreditTimelockAdmin
/// @notice Timelocked governance queue for parameter changes, minter ceiling adjustments, and collateral onboarding.
contract CreditTimelockAdmin {
    struct QueuedOp {
        address target;
        bytes32 dataHash;
        uint256 eta;
        bool queued;
        bool executed;
        bool cancelled;
    }

    uint256 public constant MIN_ALLOWED_DELAY = 1 hours;
    uint256 public constant MAX_ALLOWED_DELAY = 14 days;
    uint256 public constant GRACE_PERIOD = 3 days;

    address public admin;
    uint256 public minDelay;
    uint256 public nextNonce;

    mapping(address => bool) public isProposer;
    mapping(address => bool) public isExecutor;
    mapping(bytes32 => QueuedOp) public operations;

    event AdminTransferred(address indexed previousAdmin, address indexed nextAdmin);
    event MinDelayUpdated(uint256 previousDelay, uint256 nextDelay);
    event ProposerUpdated(address indexed proposer, bool allowed);
    event ExecutorUpdated(address indexed executor, bool allowed);
    event OperationQueued(bytes32 indexed opId, address indexed target, uint256 eta, uint256 nonce);
    event OperationCancelled(bytes32 indexed opId, address indexed actor);
    event OperationExecuted(bytes32 indexed opId, address indexed target, address indexed actor);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    modifier onlyProposer() {
        require(msg.sender == admin || isProposer[msg.sender], "ONLY_PROPOSER");
        _;
    }

    modifier onlyExecutor() {
        require(msg.sender == admin || isExecutor[msg.sender], "ONLY_EXECUTOR");
        _;
    }

    constructor(uint256 _minDelay) {
        require(_minDelay >= MIN_ALLOWED_DELAY && _minDelay <= MAX_ALLOWED_DELAY, "INVALID_DELAY");
        admin = msg.sender;
        minDelay = _minDelay;
        isProposer[msg.sender] = true;
        isExecutor[msg.sender] = true;
    }

    function transferAdmin(address nextAdmin) external onlyAdmin {
        require(nextAdmin != address(0), "ZERO_ADMIN");
        address prev = admin;
        admin = nextAdmin;
        emit AdminTransferred(prev, nextAdmin);
    }

    function setMinDelay(uint256 nextDelay) external onlyAdmin {
        require(nextDelay >= MIN_ALLOWED_DELAY && nextDelay <= MAX_ALLOWED_DELAY, "INVALID_DELAY");
        uint256 prev = minDelay;
        minDelay = nextDelay;
        emit MinDelayUpdated(prev, nextDelay);
    }

    function setProposer(address proposer, bool allowed) external onlyAdmin {
        require(proposer != address(0), "ZERO_PROPOSER");
        isProposer[proposer] = allowed;
        emit ProposerUpdated(proposer, allowed);
    }

    function setExecutor(address executor, bool allowed) external onlyAdmin {
        require(executor != address(0), "ZERO_EXECUTOR");
        isExecutor[executor] = allowed;
        emit ExecutorUpdated(executor, allowed);
    }

    function computeOpId(address target, bytes calldata data, uint256 eta, uint256 nonce)
        public
        pure
        returns (bytes32)
    {
        return keccak256(abi.encode(target, keccak256(data), eta, nonce));
    }

    function queueOperation(address target, bytes calldata data, uint256 delay)
        external
        onlyProposer
        returns (bytes32 opId, uint256 eta, uint256 nonce)
    {
        require(target != address(0), "ZERO_TARGET");
        require(delay >= minDelay && delay <= MAX_ALLOWED_DELAY, "DELAY_OUT_OF_RANGE");

        eta = block.timestamp + delay;
        nonce = ++nextNonce;
        opId = computeOpId(target, data, eta, nonce);
        require(!operations[opId].queued, "OP_EXISTS");

        operations[opId] = QueuedOp({
            target: target,
            dataHash: keccak256(data),
            eta: eta,
            queued: true,
            executed: false,
            cancelled: false
        });
        emit OperationQueued(opId, target, eta, nonce);
    }

    function cancelOperation(bytes32 opId) external onlyAdmin {
        QueuedOp storage op = operations[opId];
        require(op.queued && !op.executed && !op.cancelled, "INVALID_OP_STATE");
        op.cancelled = true;
        emit OperationCancelled(opId, msg.sender);
    }

    function executeOperation(address target, bytes calldata data, uint256 eta, uint256 nonce)
        external
        onlyExecutor
        returns (bytes memory ret)
    {
        bytes32 opId = computeOpId(target, data, eta, nonce);
        QueuedOp storage op = operations[opId];
        require(op.queued && !op.executed && !op.cancelled, "OP_NOT_ACTIVE");
        require(op.target == target && op.dataHash == keccak256(data), "OP_MISMATCH");
        require(block.timestamp >= op.eta, "OP_NOT_READY");
        require(block.timestamp <= op.eta + GRACE_PERIOD, "OP_EXPIRED");

        op.executed = true;
        bool ok;
        (ok, ret) = target.call(data);
        require(ok, "OP_EXEC_FAILED");
        emit OperationExecuted(opId, target, msg.sender);
    }

    function isExecutable(bytes32 opId) external view returns (bool) {
        QueuedOp memory op = operations[opId];
        if (!op.queued || op.executed || op.cancelled) {
            return false;
        }
        return block.timestamp >= op.eta && block.timestamp <= op.eta + GRACE_PERIOD;
    }
}
