// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title OracleTimelockController
/// @notice Governance timelock scheduling delayed oracle feed reconfigurations and staleness policy changes.
contract OracleTimelockController {
    enum ProposalStatus {
        Unknown,
        Pending,
        Executable,
        Expired,
        Executed,
        Cancelled
    }

    struct OracleProposal {
        address collateral;
        address proposedFeed;
        uint256 proposedStaleness;
        uint256 eta;
        bool executed;
        bool cancelled;
    }

    address public admin;
    address public guardian;
    uint256 public minDelay;
    uint256 public graceWindow;
    uint256 public proposalCount;

    mapping(bytes32 => OracleProposal) public proposals;

    event ProposalScheduled(
        bytes32 indexed proposalId,
        address indexed collateral,
        address indexed proposedFeed,
        uint256 proposedStaleness,
        uint256 eta
    );
    event ProposalExecuted(bytes32 indexed proposalId, uint256 executedAt);
    event ProposalCancelled(bytes32 indexed proposalId, address indexed canceller);
    event DelayChanged(uint256 previousDelay, uint256 nextDelay);
    event GraceWindowChanged(uint256 previousGrace, uint256 nextGrace);
    event GuardianChanged(address indexed previousGuardian, address indexed nextGuardian);
    event AdminTransferred(address indexed previousAdmin, address indexed nextAdmin);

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

    function computeProposalId(
        address collateral,
        address proposedFeed,
        uint256 proposedStaleness,
        uint256 eta,
        uint256 nonce
    ) public pure returns (bytes32) {
        return keccak256(abi.encode(collateral, proposedFeed, proposedStaleness, eta, nonce));
    }

    function scheduleUpdate(
        address collateral,
        address proposedFeed,
        uint256 proposedStaleness,
        uint256 eta,
        uint256 nonce
    ) external onlyAdmin returns (bytes32 proposalId) {
        require(collateral != address(0) && proposedFeed != address(0), "ZERO_ADDR");
        require(eta >= block.timestamp + minDelay, "ETA_TOO_EARLY");

        proposalId = computeProposalId(collateral, proposedFeed, proposedStaleness, eta, nonce);
        require(proposals[proposalId].eta == 0, "PROPOSAL_EXISTS");

        proposals[proposalId] = OracleProposal({
            collateral: collateral,
            proposedFeed: proposedFeed,
            proposedStaleness: proposedStaleness,
            eta: eta,
            executed: false,
            cancelled: false
        });
        proposalCount++;
        emit ProposalScheduled(proposalId, collateral, proposedFeed, proposedStaleness, eta);
    }

    function markExecuted(bytes32 proposalId) external onlyAdmin {
        OracleProposal storage prop = proposals[proposalId];
        require(prop.eta != 0, "UNKNOWN_PROPOSAL");
        require(!prop.executed && !prop.cancelled, "FINALIZED");
        require(block.timestamp >= prop.eta, "NOT_READY");
        require(block.timestamp <= prop.eta + graceWindow, "EXPIRED");

        prop.executed = true;
        emit ProposalExecuted(proposalId, block.timestamp);
    }

    function cancelProposal(bytes32 proposalId) external onlyAdminOrGuardian {
        OracleProposal storage prop = proposals[proposalId];
        require(prop.eta != 0, "UNKNOWN_PROPOSAL");
        require(!prop.executed && !prop.cancelled, "FINALIZED");

        prop.cancelled = true;
        emit ProposalCancelled(proposalId, msg.sender);
    }

    function statusOf(bytes32 proposalId) external view returns (ProposalStatus) {
        OracleProposal memory prop = proposals[proposalId];
        if (prop.eta == 0) return ProposalStatus.Unknown;
        if (prop.cancelled) return ProposalStatus.Cancelled;
        if (prop.executed) return ProposalStatus.Executed;
        if (block.timestamp < prop.eta) return ProposalStatus.Pending;
        if (block.timestamp <= prop.eta + graceWindow) return ProposalStatus.Executable;
        return ProposalStatus.Expired;
    }

    function setMinDelay(uint256 nextDelay) external onlyAdmin {
        require(nextDelay >= 30 minutes && nextDelay <= 14 days, "INVALID_DELAY");
        uint256 prev = minDelay;
        minDelay = nextDelay;
        emit DelayChanged(prev, nextDelay);
    }

    function setGraceWindow(uint256 nextGrace) external onlyAdmin {
        require(nextGrace >= 1 hours && nextGrace <= 14 days, "INVALID_GRACE");
        uint256 prev = graceWindow;
        graceWindow = nextGrace;
        emit GraceWindowChanged(prev, nextGrace);
    }

    function setGuardian(address nextGuardian) external onlyAdmin {
        require(nextGuardian != address(0), "ZERO_GUARDIAN");
        address prev = guardian;
        guardian = nextGuardian;
        emit GuardianChanged(prev, nextGuardian);
    }

    function transferAdmin(address nextAdmin) external onlyAdmin {
        require(nextAdmin != address(0), "ZERO_ADMIN");
        address prev = admin;
        admin = nextAdmin;
        emit AdminTransferred(prev, nextAdmin);
    }
}
