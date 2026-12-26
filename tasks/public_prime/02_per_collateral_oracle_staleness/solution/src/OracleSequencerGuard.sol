// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IPriceFeed} from "./MockPriceFeed.sol";

/// @title OracleSequencerGuard
/// @notice L2 sequencer uptime and post-restart price-round validator protecting oracle consumers during network outages.
contract OracleSequencerGuard {
    address public immutable admin;
    IPriceFeed public sequencerFeed;
    uint256 public gracePeriod;
    bool public enforcementEnabled;

    event SequencerFeedUpdated(address indexed previousFeed, address indexed nextFeed);
    event GracePeriodUpdated(uint256 previousGracePeriod, uint256 nextGracePeriod);
    event EnforcementUpdated(bool enabled);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    constructor(address _sequencerFeed, uint256 _gracePeriod) {
        require(_sequencerFeed != address(0), "ZERO_FEED");
        require(_gracePeriod >= 5 minutes && _gracePeriod <= 24 hours, "INVALID_GRACE");
        admin = msg.sender;
        sequencerFeed = IPriceFeed(_sequencerFeed);
        gracePeriod = _gracePeriod;
        enforcementEnabled = true;
    }

    function setSequencerFeed(address nextFeed) external onlyAdmin {
        require(nextFeed != address(0), "ZERO_FEED");
        address prev = address(sequencerFeed);
        sequencerFeed = IPriceFeed(nextFeed);
        emit SequencerFeedUpdated(prev, nextFeed);
    }

    function setGracePeriod(uint256 nextGracePeriod) external onlyAdmin {
        require(nextGracePeriod >= 5 minutes && nextGracePeriod <= 24 hours, "INVALID_GRACE");
        uint256 prev = gracePeriod;
        gracePeriod = nextGracePeriod;
        emit GracePeriodUpdated(prev, nextGracePeriod);
    }

    function setEnforcementEnabled(bool enabled) external onlyAdmin {
        enforcementEnabled = enabled;
        emit EnforcementUpdated(enabled);
    }

    function assertSequencerHealthy() public view returns (uint256 startedAt) {
        if (!enforcementEnabled) return 0;
        (, int256 answer, uint256 started,,) = sequencerFeed.latestRoundData();
        require(answer == 0, "SEQUENCER_DOWN");
        require(started > 0 && started <= block.timestamp, "INVALID_STARTED_AT");
        require(block.timestamp - started >= gracePeriod, "GRACE_PERIOD_NOT_OVER");
        return started;
    }

    function validatePostRestartRound(uint256 priceUpdatedAt) external view {
        uint256 startedAt = assertSequencerHealthy();
        require(priceUpdatedAt > 0 && priceUpdatedAt <= block.timestamp, "INVALID_PRICE_TIMESTAMP");
        if (enforcementEnabled) {
            require(priceUpdatedAt >= startedAt, "PRE_RESTART_PRICE");
        }
    }

    function readValidatedPrice18(address feedAddr, uint256 maxAge) external view returns (uint256) {
        uint256 startedAt = assertSequencerHealthy();
        IPriceFeed feed = IPriceFeed(feedAddr);
        (, int256 answer,, uint256 updatedAt,) = feed.latestRoundData();
        require(answer > 0, "INVALID_PRICE");
        require(updatedAt > 0 && updatedAt <= block.timestamp, "INVALID_TIMESTAMP");
        if (enforcementEnabled) {
            require(updatedAt >= startedAt, "PRE_RESTART_PRICE");
        }
        require(block.timestamp - updatedAt <= maxAge, "STALE_PRICE");

        uint8 dec = feed.decimals();
        if (dec < 18) return uint256(answer) * (10 ** (18 - dec));
        if (dec > 18) return uint256(answer) / (10 ** (dec - 18));
        return uint256(answer);
    }

    function sequencerStatus()
        external
        view
        returns (bool isUp, uint256 restartedAt, uint256 timeSinceRestart, bool graceElapsed)
    {
        (, int256 answer, uint256 started,,) = sequencerFeed.latestRoundData();
        isUp = (answer == 0);
        restartedAt = started;
        if (started > 0 && block.timestamp >= started) {
            timeSinceRestart = block.timestamp - started;
            graceElapsed = timeSinceRestart >= gracePeriod;
        }
    }
}
