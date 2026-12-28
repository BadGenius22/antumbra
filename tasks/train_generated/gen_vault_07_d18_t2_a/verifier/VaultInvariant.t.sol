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

contract VaultInvariantHandler {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 internal constant UNIT = 1000000000000000000;

    MockERC20 public asset;
    NestedYieldSubVault public subVault;
    StrategyAllocationRouter public router;
    CooldownRedemptionDesk public desk;
    ManagedYieldVault public vault;
    address[] public actors;

    constructor(
        MockERC20 asset_,
        NestedYieldSubVault subVault_,
        StrategyAllocationRouter router_,
        CooldownRedemptionDesk desk_,
        ManagedYieldVault vault_
    ) {
        asset = asset_;
        subVault = subVault_;
        router = router_;
        desk = desk_;
        vault = vault_;
        actors.push(address(0xA11CE));
        actors.push(address(0xB0B));
        actors.push(address(0xCA11));
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }

    function actDeposit(uint256 actorSeed, uint256 rawAmount) external {
        address user = _actor(actorSeed);
        uint256 amount = (rawAmount % (500 * UNIT)) + (10 * UNIT);
        if (asset.balanceOf(user) < amount) return;
        vm.startPrank(user);
        asset.approve(address(vault), amount);
        try vault.deposit(amount, user) {} catch {}
        vm.stopPrank();
    }

    function actRedeem(uint256 actorSeed, uint256 pct) external {
        address user = _actor(actorSeed);
        uint256 bal = vault.balanceOf(user);
        if (bal == 0) return;
        uint256 shares = (bal * ((pct % 80) + 10)) / 100;
        if (shares == 0) return;
        vm.prank(user);
        try vault.redeem(shares, user) {} catch {}
    }

    function actAllocate(uint256 pct) external {
        uint256 idle = vault.idleTrackedAssets();
        if (idle < 10 * UNIT) return;
        uint256 amt = (idle * ((pct % 50) + 10)) / 100;
        try vault.allocateToStrategy(amt) {} catch {}
    }

    function actYield(uint256 rawYield) external {
        if (subVault.totalSubShares() == 0) return;
        uint256 y = (rawYield % (40 * UNIT)) + UNIT;
        if (asset.balanceOf(address(this)) < y) return;
        asset.approve(address(subVault), y);
        try subVault.accrueYield(y) {} catch {}
    }

    function actStartCooldown(uint256 actorSeed, uint256 pct) external {
        address user = _actor(actorSeed);
        uint256 bal = vault.balanceOf(user);
        if (bal == 0) return;
        uint256 shares = (bal * ((pct % 50) + 10)) / 100;
        if (shares == 0) return;
        vm.prank(user);
        try desk.startCooldown(shares) {} catch {}
    }

    function actFinalizeCooldown(uint256 actorSeed) external {
        address user = _actor(actorSeed);
        vm.warp(block.timestamp + 604800 + 1);
        vm.prank(user);
        try desk.finalizeCooldown(user) {} catch {}
    }

    function actLockAndEmergency(uint256 actorSeed) external {
        address user = _actor(actorSeed);
        uint256 bal = vault.balanceOf(user);
        if (bal < 5 * UNIT) return;
        vm.startPrank(user);
        try desk.lockPosition(bal / 3, 604800 * 2) {
            try desk.emergencyUnlock(user) {} catch {}
        } catch {}
        vm.stopPrank();
    }

    function actCrystallize() external {
        try vault.crystallizeFees() {} catch {}
    }
}

contract VaultInvariantTest is TestBase {
    uint256 internal constant UNIT = 1000000000000000000;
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
    VaultInvariantHandler internal handler;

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
        router.setVault(address(vault));
        feeCtrl.setVault(address(vault));
        desk.setVault(address(vault));
        vault.setCooldownDesk(address(desk));
        outflowGuard.setAuthorizedCaller(address(vault));
        outflowGuard.configureOutflowGuard(1 days, 10_000);

        handler = new VaultInvariantHandler(asset, subVault, router, desk, vault);
        ac.grantRole(ac.STRATEGIST_ROLE(), address(handler));
        ac.grantRole(ac.FEE_MANAGER_ROLE(), address(handler));

        asset.mint(address(0xA11CE), 50_000 * UNIT);
        asset.mint(address(0xB0B), 50_000 * UNIT);
        asset.mint(address(0xCA11), 50_000 * UNIT);
        asset.mint(address(handler), 50_000 * UNIT);

        targetContract(address(handler));
    }

    function invariant_vaultConservationAndSecurity() public view {
        uint256 sumBalances = vault.balanceOf(address(0xA11CE))
            + vault.balanceOf(address(0xB0B))
            + vault.balanceOf(address(0xCA11))
            + vault.balanceOf(address(desk))
            + vault.balanceOf(FEE_RECIP);
        assertEq(sumBalances, vault.totalSupply(), "share conservation");
        assertGe(asset.balanceOf(address(vault)), vault.idleTrackedAssets(), "idle custody backed");
        assertLe(desk.totalCoolingShares() + desk.totalLockedShares(), vault.totalSupply(), "escrow <= supply");
        assertGe(vault.balanceOf(address(desk)), desk.totalCoolingShares() + desk.totalLockedShares(), "desk holds escrowed shares");
    }
}
