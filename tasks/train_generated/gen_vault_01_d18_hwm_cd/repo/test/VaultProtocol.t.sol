// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./TestBase.sol";
import "../src/MockERC20.sol";
import "../src/VaultAccessControl.sol";
import "../src/VaultComplianceRegistry.sol";
import "../src/VaultOutflowGuard.sol";
import "../src/NestedYieldSubVault.sol";
import "../src/StrategyAllocationRouter.sol";
import "../src/VaultFeeController.sol";
import "../src/CooldownRedemptionDesk.sol";
import "../src/ManagedYieldVault.sol";
import "../src/VaultOperationsRouter.sol";
import "../src/VaultTelemetryLens.sol";

contract VaultProtocolTest is TestBase {
    uint256 internal constant UNIT = 1000000000000000000;
    address internal constant ALICE = address(0xA11CE);
    address internal constant BOB = address(0xB0B);
    address internal constant FEE_RECIP = address(0xFEE1);

    MockERC20 internal asset;
    VaultAccessControl internal ac;
    VaultComplianceRegistry internal compliance;
    VaultOutflowGuard internal outflowGuard;
    NestedYieldSubVault internal subVault;
    StrategyAllocationRouter internal router;
    VaultFeeController internal feeCtrl;
    CooldownRedemptionDesk internal desk;
    ManagedYieldVault internal vault;
    VaultOperationsRouter internal ops;
    VaultTelemetryLens internal lens;

    function setUp() public {
        vm.warp(1_700_000_000);
        asset = new MockERC20("Yield Asset", "YLD", 18);
        ac = new VaultAccessControl(address(this));
        compliance = new VaultComplianceRegistry(address(ac));
        outflowGuard = new VaultOutflowGuard(address(ac));
        subVault = new NestedYieldSubVault(address(asset));
        router = new StrategyAllocationRouter(address(asset), address(ac), address(subVault));
        feeCtrl = new VaultFeeController(address(ac), FEE_RECIP);
        desk = new CooldownRedemptionDesk(address(ac));
        vault = new ManagedYieldVault(
            "Managed Yield Share",
            "myYLD",
            address(asset),
            address(ac),
            address(compliance),
            address(outflowGuard),
            address(router),
            address(feeCtrl)
        );
        ops = new VaultOperationsRouter(address(asset), address(vault), address(desk));
        lens = new VaultTelemetryLens(address(vault), address(router), address(feeCtrl), address(desk), address(outflowGuard));

        router.setVault(address(vault));
        feeCtrl.setVault(address(vault));
        desk.setVault(address(vault));
        vault.setCooldownDesk(address(desk));
        outflowGuard.setAuthorizedCaller(address(vault));
        outflowGuard.configureOutflowGuard(1 days, 10_000);

        asset.mint(ALICE, 10_000 * UNIT);
        asset.mint(BOB, 10_000 * UNIT);
        asset.mint(address(this), 10_000 * UNIT);
    }

    function test_smokeDepositAllocateAndRedeem() public {
        vm.startPrank(ALICE);
        asset.approve(address(ops), 1_000 * UNIT);
        uint256 shares = ops.depositWithSlippage(1_000 * UNIT, ALICE, 1);
        vm.stopPrank();

        assertGt(shares, 0, "shares minted");
        vault.allocateToStrategy(500 * UNIT);

        asset.approve(address(subVault), 50 * UNIT);
        subVault.accrueYield(50 * UNIT);

        vm.prank(ALICE);
        uint256 outAssets = vault.redeem(shares / 2, ALICE);
        assertGt(outAssets, 400 * UNIT, "redeemed assets");
    }

    function test_smokeCooldownAndLens() public {
        vm.startPrank(BOB);
        asset.approve(address(vault), 1_000 * UNIT);
        uint256 shares = vault.deposit(1_000 * UNIT, BOB);
        desk.startCooldown(shares / 4);
        vm.stopPrank();

        vm.warp(block.timestamp + 259200 + 1);
        vm.prank(BOB);
        uint256 outAssets = desk.finalizeCooldown(BOB);
        assertGt(outAssets, 200 * UNIT, "cooldown finalized");

        VaultTelemetryLens.VaultSnapshot memory snap = lens.getSnapshot();
        assertGt(snap.totalAssets, 0, "lens nav");
    }
}
