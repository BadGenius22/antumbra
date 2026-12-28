// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./CooldownRedemptionDesk.sol";
import "./ManagedYieldVault.sol";
import "./StrategyAllocationRouter.sol";
import "./VaultFeeController.sol";
import "./VaultMathLib.sol";
import "./VaultOutflowGuard.sol";

contract VaultTelemetryLens {
    ManagedYieldVault public immutable vault;
    StrategyAllocationRouter public immutable strategyRouter;
    VaultFeeController public immutable feeController;
    CooldownRedemptionDesk public immutable desk;
    VaultOutflowGuard public immutable outflowGuard;

    struct VaultSnapshot {
        uint256 totalAssets;
        uint256 idleAssets;
        uint256 strategyAssets;
        uint256 totalSupply;
        uint256 sharePriceWad;
        uint256 highWaterMarkWad;
        uint256 coolingShares;
        uint256 lockedShares;
        uint256 remainingOutflow;
    }

    constructor(
        address vault_,
        address strategyRouter_,
        address feeController_,
        address desk_,
        address outflowGuard_
    ) {
        vault = ManagedYieldVault(vault_);
        strategyRouter = StrategyAllocationRouter(strategyRouter_);
        feeController = VaultFeeController(feeController_);
        desk = CooldownRedemptionDesk(desk_);
        outflowGuard = VaultOutflowGuard(outflowGuard_);
    }

    function getSnapshot() external view returns (VaultSnapshot memory snap) {
        uint256 nav = vault.totalAssets();
        uint256 supply = vault.totalSupply();
        snap.totalAssets = nav;
        snap.idleAssets = vault.idleTrackedAssets();
        snap.strategyAssets = strategyRouter.managedAssets();
        snap.totalSupply = supply;
        snap.sharePriceWad = supply == 0 ? VaultMathLib.WAD : VaultMathLib.wdivDown(nav, supply);
        snap.highWaterMarkWad = feeController.highWaterMarkWad();
        snap.coolingShares = desk.totalCoolingShares();
        snap.lockedShares = desk.totalLockedShares();
        snap.remainingOutflow = outflowGuard.remainingOutflowAllowance(nav);
    }
}
