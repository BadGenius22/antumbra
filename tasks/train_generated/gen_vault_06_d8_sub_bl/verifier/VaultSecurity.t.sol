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
    uint256 internal constant UNIT = 100000000;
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
        asset = new MockERC20("Yield Asset", "YLD", 8);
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
        vm.warp(block.timestamp + 518400 + 1);
        vm.prank(ALICE);
        uint256 outAssets = desk.finalizeCooldown(ALICE);
        assertGe(outAssets, (490 * UNIT), "valid cooldown settles");
        assertEq(desk.totalCoolingShares(), 0, "cooling shares cleared");
    }

    function test_blocklistBlocksSpenderAndRecipientOnTransferFrom() public {
        vm.startPrank(ALICE);
        asset.approve(address(vault), 500 * UNIT);
        uint256 shares = vault.deposit(500 * UNIT, ALICE);
        vault.approve(ATTACKER, shares);
        vm.stopPrank();

        // Block ATTACKER: pre-approved transferFrom by blocked spender must revert.
        compliance.setBlocked(ATTACKER, true);
        vm.prank(ATTACKER);
        vm.expectRevert();
        vault.transferFrom(ALICE, BOB, shares / 2);

        // Block BOB: direct transfer to blocked recipient must also revert.
        compliance.setBlocked(BOB, true);
        vm.prank(ALICE);
        vm.expectRevert();
        vault.transfer(BOB, shares / 2);
    }
}
