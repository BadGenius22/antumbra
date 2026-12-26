// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title BridgeEmergencyBreaker
/// @notice Guardian-operated emergency pause and route-level circuit breaker with cooldown enforcement for bridge deployments.
contract BridgeEmergencyBreaker {
    struct RouteBreakerState {
        bool outboundPaused;
        bool inboundPaused;
        uint256 pausedAt;
        uint256 minCooldown;
        uint256 tripCount;
        bytes32 lastReason;
    }

    address public admin;
    bool public globalPaused;
    uint256 public globalPausedAt;
    uint256 public defaultCooldown;

    mapping(address => bool) public isGuardian;
    mapping(uint32 => RouteBreakerState) public routeBreakers;
    uint32[] private trackedRoutes;
    mapping(uint32 => bool) public isTrackedRoute;

    event AdminTransferred(address indexed previousAdmin, address indexed newAdmin);
    event GuardianUpdated(address indexed guardian, bool allowed);
    event DefaultCooldownUpdated(uint256 previousCooldown, uint256 newCooldown);
    event GlobalPauseUpdated(bool paused, address indexed actor, bytes32 reason);
    event RouteBreakerTripped(
        uint32 indexed routeId,
        bool pauseOutbound,
        bool pauseInbound,
        address indexed actor,
        bytes32 reason
    );
    event RouteBreakerCleared(uint32 indexed routeId, address indexed actor);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    modifier onlyGuardianOrAdmin() {
        require(msg.sender == admin || isGuardian[msg.sender], "ONLY_GUARDIAN");
        _;
    }

    constructor(uint256 _defaultCooldown) {
        require(_defaultCooldown <= 7 days, "COOLDOWN_TOO_LONG");
        admin = msg.sender;
        defaultCooldown = _defaultCooldown;
        isGuardian[msg.sender] = true;
    }

    function transferAdmin(address newAdmin) external onlyAdmin {
        require(newAdmin != address(0), "ZERO_ADMIN");
        address prev = admin;
        admin = newAdmin;
        emit AdminTransferred(prev, newAdmin);
    }

    function setGuardian(address guardian, bool allowed) external onlyAdmin {
        require(guardian != address(0), "ZERO_GUARDIAN");
        isGuardian[guardian] = allowed;
        emit GuardianUpdated(guardian, allowed);
    }

    function setDefaultCooldown(uint256 newCooldown) external onlyAdmin {
        require(newCooldown <= 7 days, "COOLDOWN_TOO_LONG");
        uint256 prev = defaultCooldown;
        defaultCooldown = newCooldown;
        emit DefaultCooldownUpdated(prev, newCooldown);
    }

    function configureRouteCooldown(uint32 routeId, uint256 cooldown) external onlyAdmin {
        require(routeId != 0 && cooldown <= 7 days, "INVALID_ROUTE_COOLDOWN");
        _trackRoute(routeId);
        routeBreakers[routeId].minCooldown = cooldown;
    }

    function tripGlobalPause(bytes32 reason) external onlyGuardianOrAdmin {
        if (!globalPaused) {
            globalPaused = true;
            globalPausedAt = block.timestamp;
        }
        emit GlobalPauseUpdated(true, msg.sender, reason);
    }

    function clearGlobalPause() external onlyAdmin {
        require(globalPaused, "NOT_PAUSED");
        require(block.timestamp >= globalPausedAt + defaultCooldown, "COOLDOWN_ACTIVE");
        globalPaused = false;
        emit GlobalPauseUpdated(false, msg.sender, bytes32(0));
    }

    function tripRouteBreaker(uint32 routeId, bool pauseOutbound, bool pauseInbound, bytes32 reason)
        external
        onlyGuardianOrAdmin
    {
        require(routeId != 0 && (pauseOutbound || pauseInbound), "INVALID_TRIP");
        _trackRoute(routeId);

        RouteBreakerState storage st = routeBreakers[routeId];
        if (pauseOutbound) {
            st.outboundPaused = true;
        }
        if (pauseInbound) {
            st.inboundPaused = true;
        }
        st.pausedAt = block.timestamp;
        st.tripCount += 1;
        st.lastReason = reason;

        emit RouteBreakerTripped(routeId, pauseOutbound, pauseInbound, msg.sender, reason);
    }

    function clearRouteBreaker(uint32 routeId) external onlyAdmin {
        RouteBreakerState storage st = routeBreakers[routeId];
        require(st.outboundPaused || st.inboundPaused, "ROUTE_NOT_PAUSED");
        uint256 cooldown = st.minCooldown > 0 ? st.minCooldown : defaultCooldown;
        require(block.timestamp >= st.pausedAt + cooldown, "ROUTE_COOLDOWN_ACTIVE");

        st.outboundPaused = false;
        st.inboundPaused = false;
        emit RouteBreakerCleared(routeId, msg.sender);
    }

    function isDirectionAllowed(uint32 routeId, bool isOutbound) external view returns (bool) {
        if (globalPaused) {
            return false;
        }
        RouteBreakerState storage st = routeBreakers[routeId];
        return isOutbound ? !st.outboundPaused : !st.inboundPaused;
    }

    function timeUntilRouteClearable(uint32 routeId) external view returns (uint256) {
        RouteBreakerState storage st = routeBreakers[routeId];
        if (!st.outboundPaused && !st.inboundPaused) {
            return 0;
        }
        uint256 cooldown = st.minCooldown > 0 ? st.minCooldown : defaultCooldown;
        uint256 readyAt = st.pausedAt + cooldown;
        return block.timestamp >= readyAt ? 0 : readyAt - block.timestamp;
    }

    function activePausedRouteCount() external view returns (uint256 count) {
        uint256 len = trackedRoutes.length;
        for (uint256 i = 0; i < len; i++) {
            RouteBreakerState storage st = routeBreakers[trackedRoutes[i]];
            if (st.outboundPaused || st.inboundPaused) {
                count++;
            }
        }
    }

    function trackedRouteCount() external view returns (uint256) {
        return trackedRoutes.length;
    }

    function _trackRoute(uint32 routeId) internal {
        if (!isTrackedRoute[routeId]) {
            isTrackedRoute[routeId] = true;
            trackedRoutes.push(routeId);
        }
    }
}
