// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IPriceFeed} from "./MockPriceFeed.sol";
import {PriceFeedRegistry} from "./PriceFeedRegistry.sol";
import {OracleTelemetryMathLib} from "./OracleTelemetryMathLib.sol";

/// @title OracleDeviationCircuit
/// @notice Dual-feed deviation circuit comparing primary collateral feeds against backup reference feeds.
contract OracleDeviationCircuit {
    struct DeviationPolicy {
        address backupFeed;
        uint256 maxDeviationBps;
        uint256 backupMaxStaleness;
        bool active;
    }

    uint256 public constant BPS = 10_000;
    uint256 public constant MAX_DEVIATION_CAP_BPS = 2_500;

    address public immutable admin;
    PriceFeedRegistry public immutable registry;
    uint256 public divergenceEvents;

    mapping(address => DeviationPolicy) public policies;

    event DeviationPolicySet(
        address indexed collateral,
        address indexed backupFeed,
        uint256 maxDeviationBps,
        uint256 backupMaxStaleness,
        bool active
    );
    event DivergenceRecorded(address indexed collateral, uint256 primary18, uint256 backup18);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    constructor(address _registry) {
        require(_registry != address(0), "ZERO_REGISTRY");
        admin = msg.sender;
        registry = PriceFeedRegistry(_registry);
    }

    function setDeviationPolicy(
        address collateral,
        address backupFeed,
        uint256 maxDeviationBps,
        uint256 backupMaxStaleness,
        bool active
    ) external onlyAdmin {
        require(registry.supportedCollateral(collateral), "UNSUPPORTED_COLLATERAL");
        require(backupFeed != address(0), "ZERO_BACKUP_FEED");
        require(maxDeviationBps > 0 && maxDeviationBps <= MAX_DEVIATION_CAP_BPS, "INVALID_DEV_BPS");
        require(backupMaxStaleness > 0, "ZERO_STALENESS");

        policies[collateral] = DeviationPolicy({
            backupFeed: backupFeed,
            maxDeviationBps: maxDeviationBps,
            backupMaxStaleness: backupMaxStaleness,
            active: active
        });
        emit DeviationPolicySet(collateral, backupFeed, maxDeviationBps, backupMaxStaleness, active);
    }

    function checkDeviation(uint256 primary18, uint256 backup18, uint256 maxDeviationBps) public pure returns (bool) {
        if (primary18 == 0) return false;
        if (backup18 == 0) return true;
        uint256 diff = primary18 > backup18 ? primary18 - backup18 : 0;
        return diff * BPS <= backup18 * maxDeviationBps;
    }

    function validateCollateralPrice(address collateral) external view returns (uint256 primary18, uint256 backup18) {
        require(registry.supportedCollateral(collateral), "UNSUPPORTED_COLLATERAL");
        primary18 = _readFeed18(registry.collateralFeed(collateral), registry.maxStalenessFor(collateral));

        DeviationPolicy memory pol = policies[collateral];
        if (!pol.active) {
            return (primary18, 0);
        }

        backup18 = _readFeed18(pol.backupFeed, pol.backupMaxStaleness);
        require(checkDeviation(primary18, backup18, pol.maxDeviationBps), "DEVIATION_EXCEEDED");
    }

    function recordDivergence(address collateral) external returns (bool diverged) {
        DeviationPolicy memory pol = policies[collateral];
        require(pol.active && pol.backupFeed != address(0), "POLICY_INACTIVE");
        uint256 primary18 = _readFeed18(registry.collateralFeed(collateral), registry.maxStalenessFor(collateral));
        uint256 backup18 = _readFeed18(pol.backupFeed, pol.backupMaxStaleness);
        diverged = !checkDeviation(primary18, backup18, pol.maxDeviationBps);
        if (diverged) {
            divergenceEvents++;
            emit DivergenceRecorded(collateral, primary18, backup18);
        }
    }

    function _readFeed18(address feedAddr, uint256 maxAge) internal view returns (uint256) {
        IPriceFeed feed = IPriceFeed(feedAddr);
        (, int256 answer,, uint256 updatedAt,) = feed.latestRoundData();
        require(answer > 0, "INVALID_PRICE");
        require(updatedAt > 0 && updatedAt <= block.timestamp, "INVALID_TIMESTAMP");
        require(block.timestamp - updatedAt <= maxAge, "STALE_PRICE");
        return OracleTelemetryMathLib.normalizeAnswer18(answer, feed.decimals());
    }
}
