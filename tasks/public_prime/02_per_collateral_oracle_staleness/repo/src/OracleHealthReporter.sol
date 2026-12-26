// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IPriceFeed} from "./MockPriceFeed.sol";
import {PriceFeedRegistry} from "./PriceFeedRegistry.sol";
import {OracleSequencerGuard} from "./OracleSequencerGuard.sol";
import {OracleDeviationCircuit} from "./OracleDeviationCircuit.sol";
import {OracleTelemetryMathLib} from "./OracleTelemetryMathLib.sol";

/// @title OracleHealthReporter
/// @notice Read-only cross-contract oracle diagnostics combining staleness, sequencer status, and dual-feed spread.
contract OracleHealthReporter {
    struct CollateralOracleHealth {
        bool supported;
        address feed;
        uint256 maxStaleness;
        uint256 age;
        uint256 ageUtilizationBps;
        uint256 normalizedPrice18;
        bool sequencerUp;
        bool sequencerGraceElapsed;
        bool deviationPolicyActive;
        uint256 deviationBps;
        bool withinDeviation;
    }

    PriceFeedRegistry public immutable registry;
    OracleSequencerGuard public immutable sequencerGuard;
    OracleDeviationCircuit public immutable deviationCircuit;

    constructor(address _registry, address _sequencerGuard, address _deviationCircuit) {
        require(
            _registry != address(0) && _sequencerGuard != address(0) && _deviationCircuit != address(0),
            "ZERO_ADDR"
        );
        registry = PriceFeedRegistry(_registry);
        sequencerGuard = OracleSequencerGuard(_sequencerGuard);
        deviationCircuit = OracleDeviationCircuit(_deviationCircuit);
    }

    function collateralHealth(address collateral) external view returns (CollateralOracleHealth memory h) {
        h.supported = registry.supportedCollateral(collateral);
        (h.sequencerUp,,, h.sequencerGraceElapsed) = sequencerGuard.sequencerStatus();
        if (!h.supported) {
            return h;
        }

        h.feed = registry.collateralFeed(collateral);
        h.maxStaleness = registry.maxStalenessFor(collateral);

        IPriceFeed feed = IPriceFeed(h.feed);
        (, int256 answer,, uint256 updatedAt,) = feed.latestRoundData();
        if (updatedAt > 0 && block.timestamp >= updatedAt) {
            h.age = block.timestamp - updatedAt;
            h.ageUtilizationBps = OracleTelemetryMathLib.ageUtilizationBps(h.age, h.maxStaleness);
        }
        if (answer > 0) {
            h.normalizedPrice18 = OracleTelemetryMathLib.normalizeAnswer18(answer, feed.decimals());
        }

        (address backupFeed, uint256 maxDevBps,, bool active) = deviationCircuit.policies(collateral);
        h.deviationPolicyActive = active;
        if (active && backupFeed != address(0) && h.normalizedPrice18 > 0) {
            IPriceFeed bFeed = IPriceFeed(backupFeed);
            (, int256 bAns,,,) = bFeed.latestRoundData();
            if (bAns > 0) {
                uint256 backup18 = OracleTelemetryMathLib.normalizeAnswer18(bAns, bFeed.decimals());
                h.deviationBps = OracleTelemetryMathLib.deviationBps(h.normalizedPrice18, backup18);
                h.withinDeviation = deviationCircuit.checkDeviation(h.normalizedPrice18, backup18, maxDevBps);
            }
        }
    }

    function batchSupportedCount(address[] calldata collaterals) external view returns (uint256 supportedCount) {
        for (uint256 i = 0; i < collaterals.length; i++) {
            if (registry.supportedCollateral(collaterals[i])) {
                supportedCount++;
            }
        }
    }

    function isSequencerOperational() external view returns (bool) {
        (bool isUp,,, bool graceElapsed) = sequencerGuard.sequencerStatus();
        return isUp && graceElapsed;
    }

    function totalDivergencesLogged() external view returns (uint256) {
        return deviationCircuit.divergenceEvents();
    }

    struct PortfolioOracleSummary {
        uint256 totalChecked;
        uint256 supportedCount;
        uint256 freshCount;
        uint256 deviationSafeCount;
        uint256 maxAgeUtilizationBps;
        bool sequencerOperational;
    }

    function portfolioSummary(address[] calldata collaterals)
        external
        view
        returns (PortfolioOracleSummary memory summary)
    {
        summary.totalChecked = collaterals.length;
        (bool isUp,,, bool graceElapsed) = sequencerGuard.sequencerStatus();
        summary.sequencerOperational = isUp && graceElapsed;

        for (uint256 i = 0; i < collaterals.length; i++) {
            address c = collaterals[i];
            if (!registry.supportedCollateral(c)) {
                continue;
            }
            summary.supportedCount++;
            (bool fresh, uint256 utilBps, bool devOk) = _inspectCollateral(c);
            if (fresh) {
                summary.freshCount++;
            }
            if (devOk) {
                summary.deviationSafeCount++;
            }
            if (utilBps > summary.maxAgeUtilizationBps) {
                summary.maxAgeUtilizationBps = utilBps;
            }
        }
    }

    function highestAgeUtilization(address[] calldata collaterals)
        external
        view
        returns (address worstCollateral, uint256 worstUtilBps)
    {
        for (uint256 i = 0; i < collaterals.length; i++) {
            address c = collaterals[i];
            if (!registry.supportedCollateral(c)) {
                continue;
            }
            (, uint256 utilBps,) = _inspectCollateral(c);
            if (utilBps >= worstUtilBps) {
                worstUtilBps = utilBps;
                worstCollateral = c;
            }
        }
    }

    function _inspectCollateral(address collateral)
        internal
        view
        returns (bool fresh, uint256 utilBps, bool devOk)
    {
        IPriceFeed feed = IPriceFeed(registry.collateralFeed(collateral));
        uint256 maxAge = registry.maxStalenessFor(collateral);
        (, int256 answer,, uint256 updatedAt,) = feed.latestRoundData();

        if (answer > 0 && updatedAt > 0 && block.timestamp >= updatedAt) {
            uint256 age = block.timestamp - updatedAt;
            utilBps = OracleTelemetryMathLib.ageUtilizationBps(age, maxAge);
            fresh = age <= maxAge;
            uint256 primary18 = OracleTelemetryMathLib.normalizeAnswer18(answer, feed.decimals());

            (address backupFeed, uint256 maxDevBps,, bool active) = deviationCircuit.policies(collateral);
            if (!active) {
                devOk = true;
            } else if (backupFeed != address(0)) {
                IPriceFeed bFeed = IPriceFeed(backupFeed);
                (, int256 bAns,,,) = bFeed.latestRoundData();
                if (bAns > 0) {
                    uint256 backup18 = OracleTelemetryMathLib.normalizeAnswer18(bAns, bFeed.decimals());
                    devOk = deviationCircuit.checkDeviation(primary18, backup18, maxDevBps);
                }
            }
        }
    }
}
