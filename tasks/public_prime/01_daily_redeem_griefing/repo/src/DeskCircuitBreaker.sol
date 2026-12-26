// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title DeskCircuitBreaker
/// @notice Hourly outflow velocity tracker and emergency pause breaker for redemption operations.
contract DeskCircuitBreaker {
    struct HourWindow {
        uint256 outflow;
        uint256 txCount;
    }

    address public immutable admin;
    address public guardian;
    address public reporter;

    uint256 public hourlyOutflowThreshold;
    uint256 public cooldownDuration;
    uint256 public trippedUntil;
    bool public manualTrip;

    mapping(uint256 => HourWindow) public hourlyWindows;

    event OutflowRecorded(uint256 indexed hourBucket, uint256 amount, uint256 totalHourOutflow);
    event BreakerTripped(uint256 indexed hourBucket, uint256 trippedUntil, bool manual);
    event BreakerReset(address indexed operator);
    event ThresholdUpdated(uint256 previousThreshold, uint256 nextThreshold);
    event ReporterUpdated(address indexed previousReporter, address indexed nextReporter);
    event GuardianUpdated(address indexed previousGuardian, address indexed nextGuardian);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    modifier onlyGuardian() {
        require(msg.sender == admin || msg.sender == guardian, "ONLY_GUARDIAN");
        _;
    }

    modifier onlyReporter() {
        require(msg.sender == admin || msg.sender == reporter, "ONLY_REPORTER");
        _;
    }

    constructor(uint256 _hourlyOutflowThreshold, uint256 _cooldownDuration, address _guardian) {
        require(_hourlyOutflowThreshold > 0, "ZERO_THRESHOLD");
        require(_cooldownDuration >= 5 minutes && _cooldownDuration <= 7 days, "INVALID_COOLDOWN");
        require(_guardian != address(0), "ZERO_GUARDIAN");
        admin = msg.sender;
        guardian = _guardian;
        hourlyOutflowThreshold = _hourlyOutflowThreshold;
        cooldownDuration = _cooldownDuration;
    }

    function currentHour() public view returns (uint256) {
        return block.timestamp / 1 hours;
    }

    function isTripped() public view returns (bool) {
        return manualTrip || block.timestamp < trippedUntil;
    }

    function recordOutflow(uint256 amount) external onlyReporter returns (bool trippedNow) {
        require(amount > 0, "ZERO_AMOUNT");
        uint256 bucket = currentHour();
        HourWindow storage win = hourlyWindows[bucket];
        win.outflow += amount;
        win.txCount += 1;
        emit OutflowRecorded(bucket, amount, win.outflow);

        if (win.outflow >= hourlyOutflowThreshold) {
            trippedUntil = block.timestamp + cooldownDuration;
            emit BreakerTripped(bucket, trippedUntil, false);
            return true;
        }
        return false;
    }

    function tripManually() external onlyGuardian {
        manualTrip = true;
        trippedUntil = block.timestamp + cooldownDuration;
        emit BreakerTripped(currentHour(), trippedUntil, true);
    }

    function resetBreaker() external onlyAdmin {
        manualTrip = false;
        trippedUntil = 0;
        emit BreakerReset(msg.sender);
    }

    function remainingHourlyAllowance() external view returns (uint256) {
        uint256 used = hourlyWindows[currentHour()].outflow;
        if (used >= hourlyOutflowThreshold) return 0;
        return hourlyOutflowThreshold - used;
    }

    function setHourlyOutflowThreshold(uint256 nextThreshold) external onlyAdmin {
        require(nextThreshold > 0, "ZERO_THRESHOLD");
        uint256 prev = hourlyOutflowThreshold;
        hourlyOutflowThreshold = nextThreshold;
        emit ThresholdUpdated(prev, nextThreshold);
    }

    function setReporter(address nextReporter) external onlyAdmin {
        require(nextReporter != address(0), "ZERO_REPORTER");
        address prev = reporter;
        reporter = nextReporter;
        emit ReporterUpdated(prev, nextReporter);
    }

    function setGuardian(address nextGuardian) external onlyAdmin {
        require(nextGuardian != address(0), "ZERO_GUARDIAN");
        address prev = guardian;
        guardian = nextGuardian;
        emit GuardianUpdated(prev, nextGuardian);
    }
}
