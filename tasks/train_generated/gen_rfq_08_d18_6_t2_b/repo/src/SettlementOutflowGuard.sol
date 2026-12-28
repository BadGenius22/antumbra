// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./SettlementAccessControl.sol";

contract SettlementOutflowGuard {
    SettlementAccessControl public immutable accessControl;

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

    modifier onlyAdmin() {
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }

    constructor(address accessControl_) {
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = SettlementAccessControl(accessControl_);
        epochDuration = 86400;
        maxEpochOutflowBps = 2500;
        currentEpoch = block.timestamp / epochDuration;
    }

    function setAuthorizedCaller(address caller) external onlyAdmin {
        require(caller != address(0), "ZERO_CALLER");
        authorizedCaller = caller;
        emit AuthorizedCallerUpdated(caller);
    }

    function configureOutflowGuard(uint256 nextDuration, uint256 nextCapBps) external onlyAdmin {
        require(nextDuration >= 3600 && nextDuration <= 30 days, "INVALID_EPOCH");
        require(nextCapBps >= 100 && nextCapBps <= BPS, "INVALID_CAP_BPS");
        epochDuration = nextDuration;
        maxEpochOutflowBps = nextCapBps;
        emit OutflowConfigUpdated(nextDuration, nextCapBps);
    }

    function setCircuitBreaker(bool tripped) external {
        require(
            accessControl.hasRole(accessControl.GUARDIAN_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_GUARDIAN"
        );
        circuitBreakerTripped = tripped;
        emit CircuitBreakerUpdated(tripped);
    }

    function currentEpochIndex() public view returns (uint256) {
        return block.timestamp / epochDuration;
    }

    function remainingOutflowAllowance(uint256 currentTvl) public view returns (uint256) {
        if (circuitBreakerTripped) return 0;
        uint256 ep = currentEpochIndex();
        uint256 refTvl = ep > currentEpoch || epochStartTvL == 0 ? currentTvl : epochStartTvL;
        uint256 cap = (refTvl * maxEpochOutflowBps) / BPS;
        if (ep > currentEpoch) return cap;
        return cap > epochOutflowUsed ? cap - epochOutflowUsed : 0;
    }

    function consumeOutflow(uint256 amount, uint256 currentTvl) external {
        require(msg.sender == authorizedCaller, "ONLY_CALLER");
        require(!circuitBreakerTripped, "CIRCUIT_BREAKER_TRIPPED");
        uint256 ep = currentEpochIndex();
        if (ep > currentEpoch || epochStartTvL == 0) {
            currentEpoch = ep;
            epochOutflowUsed = 0;
            epochStartTvL = currentTvl;
        }
        uint256 refTvl = epochStartTvL > currentTvl ? epochStartTvL : currentTvl;
        uint256 cap = (refTvl * maxEpochOutflowBps) / BPS;
        require(epochOutflowUsed + amount <= cap, "EPOCH_OUTFLOW_CAP");
        epochOutflowUsed += amount;
        emit OutflowRecorded(ep, amount, epochOutflowUsed, cap);
    }
}
