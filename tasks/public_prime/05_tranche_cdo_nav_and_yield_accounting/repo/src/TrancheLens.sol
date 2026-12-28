// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {YieldSleeveAllocator} from "./YieldSleeveAllocator.sol";
import {SeniorTrancheVault} from "./SeniorTrancheVault.sol";
import {JuniorTrancheVault} from "./JuniorTrancheVault.sol";
import {TrancheFeeCollector} from "./TrancheFeeCollector.sol";
import {TrancheAccountant} from "./TrancheAccountant.sol";
import {TrancheKernel} from "./TrancheKernel.sol";
import {TrancheRedemptionRouter} from "./TrancheRedemptionRouter.sol";
import {TrancheMathLib} from "./TrancheMathLib.sol";

/// @title TrancheLens
/// @notice Read-only telemetry and pricing view contract for the structured tranche CDO protocol.
contract TrancheLens {
    struct ProtocolSnapshot {
        uint256 stRawNav;
        uint256 jtRawNav;
        uint256 stEffectiveNav;
        uint256 jtEffectiveNav;
        uint256 stSharePriceWad;
        uint256 jtSharePriceWad;
        uint256 ltvWad;
        uint256 utilizationWad;
        uint256 stImpermanentLoss;
        uint256 jtCoverageLoss;
        uint256 jtSelfLoss;
        uint256 pendingSeniorFeeAssets;
        uint256 pendingJuniorFeeAssets;
        TrancheAccountant.MarketState marketState;
    }

    YieldSleeveAllocator public immutable allocator;
    SeniorTrancheVault public immutable seniorVault;
    JuniorTrancheVault public immutable juniorVault;
    TrancheFeeCollector public immutable feeCollector;
    TrancheAccountant public immutable accountant;
    TrancheKernel public immutable kernel;
    TrancheRedemptionRouter public immutable router;

    constructor(
        address _allocator,
        address _seniorVault,
        address _juniorVault,
        address _feeCollector,
        address _accountant,
        address _kernel,
        address _router
    ) {
        allocator = YieldSleeveAllocator(_allocator);
        seniorVault = SeniorTrancheVault(_seniorVault);
        juniorVault = JuniorTrancheVault(_juniorVault);
        feeCollector = TrancheFeeCollector(_feeCollector);
        accountant = TrancheAccountant(_accountant);
        kernel = TrancheKernel(_kernel);
        router = TrancheRedemptionRouter(_router);
    }

    function getSnapshot() external view returns (ProtocolSnapshot memory snap) {
        uint256 stRaw = allocator.poolRawNav(true);
        uint256 jtRaw = allocator.poolRawNav(false);
        uint256 stSupply = seniorVault.totalSupply();
        uint256 jtSupply = juniorVault.totalSupply();

        TrancheAccountant.SyncPreview memory p = accountant.previewSync(stRaw, jtRaw, stSupply, jtSupply);

        snap.stRawNav = stRaw;
        snap.jtRawNav = jtRaw;
        snap.stEffectiveNav = p.newStEffectiveNav;
        snap.jtEffectiveNav = p.newJtEffectiveNav;
        snap.stSharePriceWad = stSupply == 0
            ? TrancheMathLib.WAD
            : (p.newStEffectiveNav * TrancheMathLib.WAD) / stSupply;
        snap.jtSharePriceWad = jtSupply == 0
            ? TrancheMathLib.WAD
            : (p.newJtEffectiveNav * TrancheMathLib.WAD) / jtSupply;
        snap.ltvWad = TrancheMathLib.computeLtvWad(p.newStEffectiveNav, p.newJtEffectiveNav);
        snap.utilizationWad = TrancheMathLib.computeUtilizationWad(
            stRaw,
            p.newJtEffectiveNav,
            accountant.coverageWad()
        );
        snap.stImpermanentLoss = p.newStImpermanentLoss;
        snap.jtCoverageLoss = p.newJtCoverageImpermanentLoss;
        snap.jtSelfLoss = p.newJtSelfImpermanentLoss;
        snap.pendingSeniorFeeAssets = feeCollector.seniorFeeAccrued() + p.stFeeAssets;
        snap.pendingJuniorFeeAssets = feeCollector.juniorFeeAccrued() + p.jtFeeAssets;
        snap.marketState = p.newMarketState;
    }

    function queueCounts()
        external
        view
        returns (uint256 seniorRedeems, uint256 juniorRedeems, uint256 deposits)
    {
        return (
            router.pendingSeniorRedeemCount(),
            router.pendingJuniorRedeemCount(),
            router.pendingDepositCount()
        );
    }
}
