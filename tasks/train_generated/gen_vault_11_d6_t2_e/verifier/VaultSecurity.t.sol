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

contract VaultSecurityTest is TestBase {
    uint256 internal constant UNIT = 1000000;
    address internal constant ALICE = address(0xA11CE);
    address internal constant BOB = address(0xB0B);
    address internal constant ATTACKER = address(0xBAD1);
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

    function setUp() public {
        vm.warp(1_700_000_000);
        asset = new MockERC20("Yield Asset", "YLD", 6);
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

        router.setVault(address(vault));
        feeCtrl.setVault(address(vault));
        desk.setVault(address(vault));
        vault.setCooldownDesk(address(desk));
        outflowGuard.setAuthorizedCaller(address(vault));
        outflowGuard.configureOutflowGuard(1 days, 10_000);

        asset.mint(ALICE, 20_000 * UNIT);
        asset.mint(BOB, 20_000 * UNIT);
        asset.mint(ATTACKER, 20_000 * UNIT);
        asset.mint(address(this), 20_000 * UNIT);
    }

    function test_externalPositionDonationCannotDiluteDepositors() public {
        // Attacker seeds vault, leaves 1 raw share, then donates directly into the external sub-vault on behalf of router.
        uint256 seed = 10 * UNIT;
        vm.startPrank(ATTACKER);
        asset.approve(address(vault), seed);
        uint256 atkShares = vault.deposit(seed, ATTACKER);
        vault.redeem(atkShares - 1, ATTACKER);
        vm.stopPrank();

        // Donate directly to router's sub-vault position without going through vault accounting.
        uint256 donation = 1_000 * UNIT;
        vm.startPrank(ATTACKER);
        asset.approve(address(subVault), donation);
        subVault.supplyOnBehalf(address(router), donation);
        vm.stopPrank();

        // Advance epoch so outflow guard starts fresh for victim deposit and redemption.
        vm.warp(block.timestamp + 1 days + 1);

        // Victim deposits 2_000 UNIT and immediately redeems.
        uint256 victimDep = 2_000 * UNIT;
        uint256 victimBefore = asset.balanceOf(ALICE);
        vm.startPrank(ALICE);
        asset.approve(address(vault), victimDep);
        uint256 vShares = vault.deposit(victimDep, ALICE);
        uint256 vOut = vault.redeem(vShares, ALICE);
        vm.stopPrank();

        // Victim must retain at least 98% of their deposit (excluding configured exit fee <= 0.5%).
        assertGe(vOut, (victimDep * 98) / 100, "victim diluted by external strategy donation");
        assertGe(asset.balanceOf(ALICE), victimBefore - (victimDep * 2) / 100, "excessive victim loss");
    }

    function test_zeroShareSubVaultDepositCannotBreakAccounting() public {
        // Seed sub-vault with 1 raw share then accrue large yield so sub-share price >> 1.
        asset.approve(address(subVault), 1);
        subVault.deposit(1, address(this));
        asset.approve(address(subVault), 1_000 * UNIT);
        subVault.accrueYield(1_000 * UNIT);

        // User deposits into main vault.
        vm.startPrank(ALICE);
        asset.approve(address(vault), 100 * UNIT);
        vault.deposit(100 * UNIT, ALICE);
        vm.stopPrank();

        uint256 navBefore = vault.totalAssets();
        // Attempting to deploy dust amount smaller than 1 sub-share must revert rather than lose backing.
        vm.expectRevert();
        vault.allocateToStrategy(100);
        assertEq(vault.totalAssets(), navBefore, "nav unchanged after rejected zero-share alloc");
    }

    function test_cooldownCannotExceedBalanceOrTransferEscrowedShares() public {
        vm.startPrank(ALICE);
        asset.approve(address(vault), 500 * UNIT);
        uint256 shares = vault.deposit(500 * UNIT, ALICE);

        // Starting cooldown for more than balance must revert.
        vm.expectRevert();
        desk.startCooldown(shares * 3);

        // Starting a valid cooldown must lock/escrow those shares so Alice cannot transfer them away.
        desk.startCooldown(shares);
        vm.expectRevert();
        vault.transfer(BOB, shares);
        vm.stopPrank();

        // Bob deposits so vault has liquidity; Alice finalizes her valid escrowed cooldown cleanly.
        vm.warp(block.timestamp + 604800 + 1);
        vm.prank(ALICE);
        uint256 outAssets = desk.finalizeCooldown(ALICE);
        assertGe(outAssets, (490 * UNIT), "valid cooldown settles");
        assertEq(desk.totalCoolingShares(), 0, "cooling shares cleared");
    }

    function test_cappedFeeDoesNotAdvanceWatermarkPastCoveredGain() public {
        vm.startPrank(ALICE);
        asset.approve(address(vault), 1_000 * UNIT);
        vault.deposit(1_000 * UNIT, ALICE);
        vm.stopPrank();

        vault.allocateToStrategy(700 * UNIT);
        // Large 150% yield gain triggers maxFeeBps cap during first crystallization.
        asset.approve(address(subVault), 1_500 * UNIT);
        subVault.accrueYield(1_500 * UNIT);

        (uint256 feeShares1, ) = vault.crystallizeFees();
        assertGt(feeShares1, 0, "first capped fee collected");

        // Second crystallization must still collect remaining uncollected performance fee because watermark only rose by covered gain.
        (uint256 feeShares2, ) = vault.crystallizeFees();
        assertGt(feeShares2, 0, "second crystallization collects deferred fee above covered watermark");
    }

    function test_emergencyUnlockForfeitsAllYieldToRemainingHolders() public {
        // Both Alice and Bob deposit 1_000 UNIT.
        vm.startPrank(ALICE);
        asset.approve(address(vault), 1_000 * UNIT);
        uint256 aliceShares = vault.deposit(1_000 * UNIT, ALICE);
        desk.lockPosition(aliceShares, 604800 * 2);
        vm.stopPrank();

        vm.startPrank(BOB);
        asset.approve(address(vault), 1_000 * UNIT);
        uint256 bobShares = vault.deposit(1_000 * UNIT, BOB);
        vm.stopPrank();

        // Vault earns 1_000 UNIT yield (50% gain).
        vault.allocateToStrategy(1_400 * UNIT);
        asset.approve(address(subVault), 1_000 * UNIT);
        subVault.accrueYield(1_000 * UNIT);

        // Alice triggers early emergency unlock: receives at most principal (1_000 UNIT) and forfeits all yield shares.
        uint256 aliceBalBefore = asset.balanceOf(ALICE);
        vm.prank(ALICE);
        uint256 outAssets = desk.emergencyUnlock(ALICE);
        assertLe(outAssets, 1_000 * UNIT, "emergency unlock capped at principal");
        assertEq(vault.balanceOf(ALICE), 0, "all locked shares burned on emergency unlock");
        assertEq(asset.balanceOf(ALICE) - aliceBalBefore, outAssets, "payout matches");

        // Bob (remaining holder) receives the forfeited yield when redeeming.
        vm.prank(BOB);
        uint256 bobOut = vault.redeem(bobShares, BOB);
        assertGt(bobOut, 1_900 * UNIT, "forfeited yield accrues to remaining holder");
    }
}
