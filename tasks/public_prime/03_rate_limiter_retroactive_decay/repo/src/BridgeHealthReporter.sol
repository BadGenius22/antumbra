// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {QuotaRegistry} from "./QuotaRegistry.sol";
import {BridgeTokenPool} from "./BridgeTokenPool.sol";
import {BridgeMessageVerifier} from "./BridgeMessageVerifier.sol";
import {BridgeRelayerEscrow} from "./BridgeRelayerEscrow.sol";
import {BridgeAccountingLib} from "./BridgeAccountingLib.sol";

/// @title BridgeHealthReporter
/// @notice Read-only cross-contract bridge solvency, verification, and quota utilization reporter.
contract BridgeHealthReporter {
    struct BridgeSolvencySnapshot {
        uint256 poolBalance;
        uint256 poolLocked;
        uint256 poolAccruedFees;
        bool poolSolvent;
        uint256 poolCoverageBps;
        uint256 escrowBalance;
        uint256 escrowObligations;
        uint256 verifiedVolume;
        uint256 executedPackets;
    }

    QuotaRegistry public immutable quotaRegistry;
    BridgeTokenPool public immutable tokenPool;
    BridgeMessageVerifier public immutable verifier;
    BridgeRelayerEscrow public immutable relayerEscrow;

    constructor(
        address _quotaRegistry,
        address _tokenPool,
        address _verifier,
        address _relayerEscrow
    ) {
        require(
            _quotaRegistry != address(0) && _tokenPool != address(0)
                && _verifier != address(0) && _relayerEscrow != address(0),
            "ZERO_ADDR"
        );
        quotaRegistry = QuotaRegistry(_quotaRegistry);
        tokenPool = BridgeTokenPool(_tokenPool);
        verifier = BridgeMessageVerifier(_verifier);
        relayerEscrow = BridgeRelayerEscrow(_relayerEscrow);
    }

    function solvencySnapshot() external view returns (BridgeSolvencySnapshot memory snap) {
        uint256 pBal = tokenPool.token().balanceOf(address(tokenPool));
        uint256 pLocked = tokenPool.totalLocked();
        uint256 pFees = tokenPool.accruedFees();

        uint256 eBal = relayerEscrow.token().balanceOf(address(relayerEscrow));
        uint256 eObl = relayerEscrow.totalObligations();

        snap = BridgeSolvencySnapshot({
            poolBalance: pBal,
            poolLocked: pLocked,
            poolAccruedFees: pFees,
            poolSolvent: BridgeAccountingLib.isSolvent(pBal, pLocked, pFees),
            poolCoverageBps: BridgeAccountingLib.solvencyCoverageBps(pBal, pLocked + pFees),
            escrowBalance: eBal,
            escrowObligations: eObl,
            verifiedVolume: verifier.totalVerifiedVolume(),
            executedPackets: verifier.executedCount()
        });
    }

    function routeQuotaUtilizationBps(address caller, uint32 routeId, bool isOutbound)
        external
        view
        returns (uint256)
    {
        QuotaRegistry.QuotaBucket memory b = quotaRegistry.getBucket(caller, routeId, isOutbound);
        uint256 inFlight = quotaRegistry.currentInFlight(caller, routeId, isOutbound);
        return BridgeAccountingLib.utilizationBps(inFlight, b.limit);
    }

    function routeHeadroomWad(address caller, uint32 routeId, bool isOutbound) external view returns (uint256) {
        QuotaRegistry.QuotaBucket memory b = quotaRegistry.getBucket(caller, routeId, isOutbound);
        uint256 avail = quotaRegistry.availableCapacity(caller, routeId, isOutbound);
        return BridgeAccountingLib.headroomRatioWad(avail, b.limit);
    }

    function isSystemSolvent() external view returns (bool) {
        uint256 pBal = tokenPool.token().balanceOf(address(tokenPool));
        bool poolOk = BridgeAccountingLib.isSolvent(pBal, tokenPool.totalLocked(), tokenPool.accruedFees());
        uint256 eBal = relayerEscrow.token().balanceOf(address(relayerEscrow));
        bool escrowOk = eBal >= relayerEscrow.totalObligations();
        return poolOk && escrowOk;
    }

    struct RouteRiskSummary {
        uint256 routeCount;
        uint256 peakOutboundUtilBps;
        uint256 peakInboundUtilBps;
        uint256 totalOutboundAvailable;
        uint256 totalInboundAvailable;
    }

    function aggregateRouteRisk(address caller, uint32[] calldata routeIds)
        external
        view
        returns (RouteRiskSummary memory summary)
    {
        summary.routeCount = routeIds.length;
        for (uint256 i = 0; i < routeIds.length; i++) {
            uint32 routeId = routeIds[i];

            QuotaRegistry.QuotaBucket memory outB = quotaRegistry.getBucket(caller, routeId, true);
            uint256 outInFlight = quotaRegistry.currentInFlight(caller, routeId, true);
            uint256 outUtil = BridgeAccountingLib.utilizationBps(outInFlight, outB.limit);
            if (outUtil > summary.peakOutboundUtilBps) {
                summary.peakOutboundUtilBps = outUtil;
            }
            uint256 outAvail = quotaRegistry.availableCapacity(caller, routeId, true);
            if (outAvail < type(uint256).max - summary.totalOutboundAvailable) {
                summary.totalOutboundAvailable += outAvail;
            }

            QuotaRegistry.QuotaBucket memory inB = quotaRegistry.getBucket(caller, routeId, false);
            uint256 inInFlight = quotaRegistry.currentInFlight(caller, routeId, false);
            uint256 inUtil = BridgeAccountingLib.utilizationBps(inInFlight, inB.limit);
            if (inUtil > summary.peakInboundUtilBps) {
                summary.peakInboundUtilBps = inUtil;
            }
            uint256 inAvail = quotaRegistry.availableCapacity(caller, routeId, false);
            if (inAvail < type(uint256).max - summary.totalInboundAvailable) {
                summary.totalInboundAvailable += inAvail;
            }
        }
    }

    function activeRelayerCount(address[] calldata relayers) external view returns (uint256 activeCount) {
        for (uint256 i = 0; i < relayers.length; i++) {
            if (relayerEscrow.isActiveRelayer(relayers[i]) && verifier.isRelayer(relayers[i])) {
                activeCount++;
            }
        }
    }

    function configuredPeerCount(uint32[] calldata routeIds) external view returns (uint256 count) {
        for (uint256 i = 0; i < routeIds.length; i++) {
            if (verifier.isPeerConfigured(routeIds[i])) {
                count++;
            }
        }
    }
}
