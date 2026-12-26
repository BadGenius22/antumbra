// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {StableRedeemDesk} from "./StableRedeemDesk.sol";
import {ReserveBufferVault} from "./ReserveBufferVault.sol";
import {DeskQueueEscrow} from "./DeskQueueEscrow.sol";
import {DeskYieldAllocator} from "./DeskYieldAllocator.sol";
import {DeskAccountingLib} from "./DeskAccountingLib.sol";

/// @title DeskTreasuryReporter
/// @notice Read-only cross-contract solvency and liquidity coverage reporter across the redemption desk stack.
contract DeskTreasuryReporter {
    struct ProtocolSolvencyReport {
        uint256 stableTotalSupply;
        uint256 deskLiquidCollateral;
        uint256 bufferTotalAssets;
        uint256 escrowTotalLiability;
        uint256 escrowAccruedFees;
        uint256 allocatorManagedCollateral;
        uint256 allocatorAccruedFees;
        uint256 coverageRatioBps;
        uint256 dailyCapRemaining;
        uint256 dailyCapUtilizationBps;
    }

    MockERC20 public immutable collateral;
    MockERC20 public immutable stable;
    StableRedeemDesk public immutable redeemDesk;
    ReserveBufferVault public immutable bufferVault;
    DeskQueueEscrow public immutable queueEscrow;
    DeskYieldAllocator public immutable yieldAllocator;

    constructor(
        address _redeemDesk,
        address _bufferVault,
        address _queueEscrow,
        address _yieldAllocator
    ) {
        require(
            _redeemDesk != address(0) && _bufferVault != address(0)
                && _queueEscrow != address(0) && _yieldAllocator != address(0),
            "ZERO_ADDR"
        );
        redeemDesk = StableRedeemDesk(_redeemDesk);
        bufferVault = ReserveBufferVault(_bufferVault);
        queueEscrow = DeskQueueEscrow(_queueEscrow);
        yieldAllocator = DeskYieldAllocator(_yieldAllocator);
        collateral = redeemDesk.collateral();
        stable = redeemDesk.stable();
    }

    function buildSolvencyReport() external view returns (ProtocolSolvencyReport memory report) {
        uint256 supply = stable.totalSupply();
        uint256 deskBal = collateral.balanceOf(address(redeemDesk));
        uint256 bufAssets = bufferVault.totalAssets();
        uint256 escLiab = queueEscrow.totalEscrowed();
        uint256 escFees = queueEscrow.accruedFees();
        uint256 allocManaged = yieldAllocator.totalManagedCollateral();
        uint256 allocFees = yieldAllocator.accruedPerformanceFees();

        uint256 totalBacking = deskBal + bufAssets + allocManaged;
        uint256 day = redeemDesk.currentDay();
        uint256 usedToday = redeemDesk.instantRedeemedByDay(day);
        uint256 cap = redeemDesk.dailyInstantCap();

        report = ProtocolSolvencyReport({
            stableTotalSupply: supply,
            deskLiquidCollateral: deskBal,
            bufferTotalAssets: bufAssets,
            escrowTotalLiability: escLiab,
            escrowAccruedFees: escFees,
            allocatorManagedCollateral: allocManaged,
            allocatorAccruedFees: allocFees,
            coverageRatioBps: DeskAccountingLib.coverageRatioBps(totalBacking, supply),
            dailyCapRemaining: redeemDesk.remainingDailyInstantCap(),
            dailyCapUtilizationBps: DeskAccountingLib.capUtilizationBps(usedToday, cap)
        });
    }

    function escrowUnencumberedSurplus() external view returns (uint256) {
        return queueEscrow.unencumberedBalance();
    }

    function combinedProtocolFees() external view returns (uint256) {
        return queueEscrow.accruedFees() + yieldAllocator.accruedPerformanceFees();
    }

    function projectedShortfallForInstantOutflow(uint256 pendingQueued, uint256 outflow)
        external
        view
        returns (bool solvent, uint256 postSurplus, uint256 shortfall)
    {
        uint256 liquid = collateral.balanceOf(address(redeemDesk));
        (solvent, postSurplus) = DeskAccountingLib.projectedReserveAfterOutflow(liquid, pendingQueued, outflow);
        shortfall = DeskAccountingLib.liquidityShortfall(liquid, pendingQueued + outflow);
    }

    function isFullyBacked() external view returns (bool) {
        uint256 totalBacking = collateral.balanceOf(address(redeemDesk))
            + bufferVault.totalAssets()
            + yieldAllocator.totalManagedCollateral();
        return totalBacking >= stable.totalSupply();
    }
}
