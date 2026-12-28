from __future__ import annotations


def render_math_lib(lib_name: str) -> str:
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

library {lib_name} {{
    uint256 internal constant WAD = 1e18;
    uint256 internal constant RAY = 1e27;
    uint256 internal constant BPS = 10_000;

    function min(uint256 a, uint256 b) internal pure returns (uint256) {{
        return a < b ? a : b;
    }}

    function max(uint256 a, uint256 b) internal pure returns (uint256) {{
        return a > b ? a : b;
    }}

    function absDiff(uint256 a, uint256 b) internal pure returns (uint256) {{
        return a >= b ? a - b : b - a;
    }}

    function clamp(uint256 value, uint256 lo, uint256 hi) internal pure returns (uint256) {{
        if (value < lo) return lo;
        if (value > hi) return hi;
        return value;
    }}

    function mulDivDown(uint256 x, uint256 y, uint256 denom) internal pure returns (uint256) {{
        require(denom > 0, "DIV_ZERO");
        return (x * y) / denom;
    }}

    function mulDivUp(uint256 x, uint256 y, uint256 denom) internal pure returns (uint256) {{
        require(denom > 0, "DIV_ZERO");
        uint256 prod = x * y;
        if (prod == 0) return 0;
        return ((prod - 1) / denom) + 1;
    }}

    function wmulDown(uint256 x, uint256 y) internal pure returns (uint256) {{
        return (x * y) / WAD;
    }}

    function wmulUp(uint256 x, uint256 y) internal pure returns (uint256) {{
        return mulDivUp(x, y, WAD);
    }}

    function wdivDown(uint256 x, uint256 y) internal pure returns (uint256) {{
        require(y > 0, "DIV_ZERO");
        return (x * WAD) / y;
    }}

    function wdivUp(uint256 x, uint256 y) internal pure returns (uint256) {{
        return mulDivUp(x, WAD, y);
    }}

    function bpsMulDown(uint256 amount, uint256 bps) internal pure returns (uint256) {{
        return (amount * bps) / BPS;
    }}

    function bpsMulUp(uint256 amount, uint256 bps) internal pure returns (uint256) {{
        return mulDivUp(amount, bps, BPS);
    }}

    function scaleTo18(uint256 amount, uint8 decimals) internal pure returns (uint256) {{
        if (decimals == 18) return amount;
        if (decimals < 18) return amount * (10 ** (18 - decimals));
        return amount / (10 ** (decimals - 18));
    }}

    function scaleFrom18Down(uint256 amount18, uint8 decimals) internal pure returns (uint256) {{
        if (decimals == 18) return amount18;
        if (decimals < 18) return amount18 / (10 ** (18 - decimals));
        return amount18 * (10 ** (decimals - 18));
    }}

    function scaleFrom18Up(uint256 amount18, uint8 decimals) internal pure returns (uint256) {{
        if (decimals == 18 || amount18 == 0) return amount18;
        if (decimals < 18) {{
            uint256 factor = 10 ** (18 - decimals);
            return ((amount18 - 1) / factor) + 1;
        }}
        return amount18 * (10 ** (decimals - 18));
    }}

    function withinDeviationBps(uint256 a, uint256 b, uint256 maxDevBps) internal pure returns (bool) {{
        if (a == 0 || b == 0) return false;
        uint256 diff = absDiff(a, b);
        uint256 refVal = min(a, b);
        return diff * BPS <= refVal * maxDevBps;
    }}

    function toInt256(uint256 x) internal pure returns (int256) {{
        require(x <= uint256(type(int256).max), "INT256_OVERFLOW");
        return int256(x);
    }}

    function absInt256(int256 x) internal pure returns (uint256) {{
        require(x != type(int256).min, "INT256_MIN");
        return x >= 0 ? uint256(x) : uint256(-x);
    }}
}}
"""


def render_access_control(
    contract_name: str,
    role_constants: tuple[str, ...],
    timelock_delay: int = 86_400,
) -> str:
    role_decls = "\n".join(
        f'    bytes32 public constant {role} = keccak256("{role}");'
        for role in role_constants
    )
    role_grants = "\n".join(
        f"        _roles[{role}][admin] = true;"
        for role in role_constants
    )
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

contract {contract_name} {{
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant GUARDIAN_ROLE = keccak256("GUARDIAN_ROLE");
{role_decls}

    address public owner;
    address public pendingOwner;
    bool public paused;
    uint256 public timelockDelay;
    uint256 public proposalCount;

    struct TimelockProposal {{
        bytes32 actionHash;
        uint256 readyAt;
        uint256 expiresAt;
        bool executed;
        bool cancelled;
    }}

    mapping(bytes32 => mapping(address => bool)) private _roles;
    mapping(uint256 => TimelockProposal) public proposals;

    event OwnershipTransferStarted(address indexed currentOwner, address indexed nextOwner);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event RoleUpdated(bytes32 indexed role, address indexed account, bool granted);
    event PausedStateChanged(bool paused, address indexed actor);
    event ProposalQueued(uint256 indexed id, bytes32 indexed actionHash, uint256 readyAt, uint256 expiresAt);
    event ProposalExecuted(uint256 indexed id, bytes32 indexed actionHash);
    event ProposalCancelled(uint256 indexed id);

    modifier onlyOwner() {{
        require(msg.sender == owner, "ONLY_OWNER");
        _;
    }}

    modifier onlyGuardianOrOwner() {{
        require(msg.sender == owner || _roles[GUARDIAN_ROLE][msg.sender], "ONLY_GUARDIAN");
        _;
    }}

    constructor(address admin) {{
        require(admin != address(0), "ZERO_ADMIN");
        owner = admin;
        timelockDelay = {timelock_delay};
        _roles[ADMIN_ROLE][admin] = true;
        _roles[GUARDIAN_ROLE][admin] = true;
{role_grants}
        emit OwnershipTransferred(address(0), admin);
    }}

    function hasRole(bytes32 role, address account) public view returns (bool) {{
        return account == owner || _roles[role][account];
    }}

    function grantRole(bytes32 role, address account) external onlyOwner {{
        require(account != address(0), "ZERO_ACCOUNT");
        _roles[role][account] = true;
        emit RoleUpdated(role, account, true);
    }}

    function revokeRole(bytes32 role, address account) external onlyOwner {{
        _roles[role][account] = false;
        emit RoleUpdated(role, account, false);
    }}

    function transferOwnership(address nextOwner) external onlyOwner {{
        require(nextOwner != address(0), "ZERO_OWNER");
        pendingOwner = nextOwner;
        emit OwnershipTransferStarted(owner, nextOwner);
    }}

    function acceptOwnership() external {{
        require(msg.sender == pendingOwner, "NOT_PENDING_OWNER");
        address prev = owner;
        owner = pendingOwner;
        pendingOwner = address(0);
        _roles[ADMIN_ROLE][owner] = true;
        emit OwnershipTransferred(prev, owner);
    }}

    function setPaused(bool nextPaused) external onlyGuardianOrOwner {{
        paused = nextPaused;
        emit PausedStateChanged(nextPaused, msg.sender);
    }}

    function setTimelockDelay(uint256 nextDelay) external onlyOwner {{
        require(nextDelay >= 3600 && nextDelay <= 14 days, "INVALID_DELAY");
        timelockDelay = nextDelay;
    }}

    function queueProposal(bytes32 actionHash) external onlyOwner returns (uint256 id) {{
        id = ++proposalCount;
        uint256 readyAt = block.timestamp + timelockDelay;
        uint256 expiresAt = readyAt + 7 days;
        proposals[id] = TimelockProposal({{
            actionHash: actionHash,
            readyAt: readyAt,
            expiresAt: expiresAt,
            executed: false,
            cancelled: false
        }});
        emit ProposalQueued(id, actionHash, readyAt, expiresAt);
    }}

    function consumeProposal(uint256 id, bytes32 expectedHash) external onlyOwner {{
        TimelockProposal storage prop = proposals[id];
        require(prop.actionHash == expectedHash, "HASH_MISMATCH");
        require(!prop.executed && !prop.cancelled, "PROPOSAL_INACTIVE");
        require(block.timestamp >= prop.readyAt, "TIMELOCK_PENDING");
        require(block.timestamp <= prop.expiresAt, "PROPOSAL_EXPIRED");
        prop.executed = true;
        emit ProposalExecuted(id, expectedHash);
    }}

    function cancelProposal(uint256 id) external onlyOwner {{
        TimelockProposal storage prop = proposals[id];
        require(!prop.executed && !prop.cancelled, "PROPOSAL_INACTIVE");
        prop.cancelled = true;
        emit ProposalCancelled(id);
    }}
}}
"""


def render_compliance_registry(contract_name: str, ac_name: str) -> str:
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./{ac_name}.sol";

contract {contract_name} {{
    {ac_name} public immutable accessControl;

    bool public allowlistEnabled;
    bool public blocklistEnabled;
    uint256 public blockedCount;
    uint256 public allowlistedCount;

    mapping(address => bool) public isBlocked;
    mapping(address => bool) public isAllowlisted;
    mapping(address => uint256) public lastStatusChangeAt;

    event AccountBlocked(address indexed account, bool blocked);
    event AccountAllowlisted(address indexed account, bool allowed);
    event ComplianceModeUpdated(bool allowlistMode, bool blocklistMode);

    modifier onlyAdmin() {{
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }}

    constructor(address accessControl_) {{
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = {ac_name}(accessControl_);
        blocklistEnabled = true;
        allowlistEnabled = false;
    }}

    function setComplianceModes(bool allowlistMode, bool blocklistMode) external onlyAdmin {{
        allowlistEnabled = allowlistMode;
        blocklistEnabled = blocklistMode;
        emit ComplianceModeUpdated(allowlistMode, blocklistMode);
    }}

    function setBlocked(address account, bool blocked) external onlyAdmin {{
        require(account != address(0), "ZERO_ACCOUNT");
        bool prev = isBlocked[account];
        if (prev != blocked) {{
            isBlocked[account] = blocked;
            lastStatusChangeAt[account] = block.timestamp;
            if (blocked) {{
                blockedCount += 1;
            }} else if (blockedCount > 0) {{
                blockedCount -= 1;
            }}
            emit AccountBlocked(account, blocked);
        }}
    }}

    function setAllowlisted(address account, bool allowed) external onlyAdmin {{
        require(account != address(0), "ZERO_ACCOUNT");
        bool prev = isAllowlisted[account];
        if (prev != allowed) {{
            isAllowlisted[account] = allowed;
            lastStatusChangeAt[account] = block.timestamp;
            if (allowed) {{
                allowlistedCount += 1;
            }} else if (allowlistedCount > 0) {{
                allowlistedCount -= 1;
            }}
            emit AccountAllowlisted(account, allowed);
        }}
    }}

    function batchSetBlocked(address[] calldata accounts, bool blocked) external onlyAdmin {{
        for (uint256 i = 0; i < accounts.length; i++) {{
            address account = accounts[i];
            if (account == address(0)) continue;
            bool prev = isBlocked[account];
            if (prev != blocked) {{
                isBlocked[account] = blocked;
                lastStatusChangeAt[account] = block.timestamp;
                if (blocked) blockedCount += 1;
                else if (blockedCount > 0) blockedCount -= 1;
                emit AccountBlocked(account, blocked);
            }}
        }}
    }}

    function checkAccount(address account) public view returns (bool) {{
        if (account == address(0)) return true;
        if (blocklistEnabled && isBlocked[account]) return false;
        if (allowlistEnabled && !isAllowlisted[account]) return false;
        return true;
    }}

    function checkTransferActors(address spender, address from, address to) external view returns (bool) {{
        if (!checkAccount(spender)) return false;
        if (!checkAccount(from)) return false;
        if (!checkAccount(to)) return false;
        return true;
    }}
}}
"""


def render_outflow_guard(contract_name: str, ac_name: str, epoch_seconds: int = 86_400, default_cap_bps: int = 2_500) -> str:
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./{ac_name}.sol";

contract {contract_name} {{
    {ac_name} public immutable accessControl;

    uint256 public constant BPS = 10_000;
    uint256 public epochDuration;
    uint256 public maxEpochOutflowBps;
    uint256 public currentEpoch;
    uint256 public epochOutflowUsed;
    uint256 public epochStartTvL;
    bool public circuitBreakerTripped;
    address public authorizedCaller;

    event AuthorizedCallerUpdated(address indexed caller);
    event OutflowConfigUpdated(uint256 epochDuration, uint256 maxEpochOutflowBps);
    event OutflowRecorded(uint256 indexed epoch, uint256 amount, uint256 usedTotal, uint256 epochCap);
    event CircuitBreakerUpdated(bool tripped);

    modifier onlyAdmin() {{
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }}

    constructor(address accessControl_) {{
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = {ac_name}(accessControl_);
        epochDuration = {epoch_seconds};
        maxEpochOutflowBps = {default_cap_bps};
        currentEpoch = block.timestamp / epochDuration;
    }}

    function setAuthorizedCaller(address caller) external onlyAdmin {{
        require(caller != address(0), "ZERO_CALLER");
        authorizedCaller = caller;
        emit AuthorizedCallerUpdated(caller);
    }}

    function configureOutflowGuard(uint256 nextDuration, uint256 nextCapBps) external onlyAdmin {{
        require(nextDuration >= 3600 && nextDuration <= 30 days, "INVALID_EPOCH");
        require(nextCapBps >= 100 && nextCapBps <= BPS, "INVALID_CAP_BPS");
        epochDuration = nextDuration;
        maxEpochOutflowBps = nextCapBps;
        emit OutflowConfigUpdated(nextDuration, nextCapBps);
    }}

    function setCircuitBreaker(bool tripped) external {{
        require(
            accessControl.hasRole(accessControl.GUARDIAN_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_GUARDIAN"
        );
        circuitBreakerTripped = tripped;
        emit CircuitBreakerUpdated(tripped);
    }}

    function currentEpochIndex() public view returns (uint256) {{
        return block.timestamp / epochDuration;
    }}

    function remainingOutflowAllowance(uint256 currentTvl) public view returns (uint256) {{
        if (circuitBreakerTripped) return 0;
        uint256 ep = currentEpochIndex();
        uint256 refTvl = ep > currentEpoch || epochStartTvL == 0 ? currentTvl : epochStartTvL;
        uint256 cap = (refTvl * maxEpochOutflowBps) / BPS;
        if (ep > currentEpoch) return cap;
        return cap > epochOutflowUsed ? cap - epochOutflowUsed : 0;
    }}

    function consumeOutflow(uint256 amount, uint256 currentTvl) external {{
        require(msg.sender == authorizedCaller, "ONLY_CALLER");
        require(!circuitBreakerTripped, "CIRCUIT_BREAKER_TRIPPED");
        uint256 ep = currentEpochIndex();
        if (ep > currentEpoch || epochStartTvL == 0) {{
            currentEpoch = ep;
            epochOutflowUsed = 0;
            epochStartTvL = currentTvl;
        }}
        uint256 refTvl = epochStartTvL > currentTvl ? epochStartTvL : currentTvl;
        uint256 cap = (refTvl * maxEpochOutflowBps) / BPS;
        require(epochOutflowUsed + amount <= cap, "EPOCH_OUTFLOW_CAP");
        epochOutflowUsed += amount;
        emit OutflowRecorded(ep, amount, epochOutflowUsed, cap);
    }}
}}
"""
