// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {VaultAccessControl} from "../src/VaultAccessControl.sol";
import {YieldStrategyAdapter} from "../src/YieldStrategyAdapter.sol";
import {ManagedYieldVault} from "../src/ManagedYieldVault.sol";

interface VmLikeVault {
    function prank(address) external;
}

contract VaultYieldHandler {
    MockERC20 public immutable token;
    YieldStrategyAdapter public immutable strategy;
    ManagedYieldVault public immutable vault;
    address public immutable admin;
    address public immutable treasury;
    address[3] public actors;
    uint256 public immutable unit;

    bool public roundingLeakDetected;
    bool public feeSweepOverdrew;

    constructor(
        MockERC20 _token,
        YieldStrategyAdapter _strategy,
        ManagedYieldVault _vault,
        address _treasury,
        address[3] memory _actors,
        uint256 _unit
    ) {
        token = _token;
        strategy = _strategy;
        vault = _vault;
        admin = msg.sender;
        treasury = _treasury;
        actors = _actors;
        unit = _unit;
    }

    function _vm() internal pure returns (VmLikeVault) {
        return VmLikeVault(address(uint160(uint256(keccak256("hevm cheat code")))));
    }

    function actDeposit(uint8 idxRaw, uint96 amtRaw) external {
        address u = actors[idxRaw % 3];
        uint256 amt = (uint256(amtRaw) % (20_000 * unit)) + unit;
        if (token.balanceOf(u) < amt) return;
        _vm().prank(u);
        try vault.deposit(amt, u) {} catch {}
    }

    function actWithdraw(uint8 idxRaw, uint96 amtRaw) external {
        address u = actors[idxRaw % 3];
        uint256 maxIdle = vault.trackedIdle();
        if (maxIdle == 0) return;
        uint256 amt = (uint256(amtRaw) % maxIdle) + 1;
        uint256 previewShares = vault.previewWithdraw(amt);
        if (previewShares == 0) {
            roundingLeakDetected = true;
        }
        _vm().prank(u);
        try vault.withdraw(amt, u) {} catch {}
    }

    function actRedeem(uint8 idxRaw, uint96 shareRaw) external {
        address u = actors[idxRaw % 3];
        uint256 bal = vault.sharesOf(u);
        if (bal == 0) return;
        uint256 sh = (uint256(shareRaw) % bal) + 1;
        _vm().prank(u);
        try vault.redeem(sh, u) {} catch {}
    }

    function actDonate(uint8 idxRaw, uint96 amtRaw) external {
        address u = actors[idxRaw % 3];
        uint256 amt = (uint256(amtRaw) % (5_000 * unit)) + 1;
        if (token.balanceOf(u) < amt) return;
        _vm().prank(u);
        try token.transfer(address(vault), amt) {} catch {}
    }

    function actAllocate(uint96 amtRaw) external {
        uint256 idle = vault.trackedIdle();
        if (idle < unit) return;
        uint256 amt = (uint256(amtRaw) % idle) + 1;
        _vm().prank(admin);
        try vault.allocateToStrategy(amt) {} catch {}
    }

    function actRecallAndHarvest(uint96 yieldRaw) external {
        uint256 dep = strategy.totalDeployed();
        if (dep == 0) return;
        uint256 y = (uint256(yieldRaw) % (1_000 * unit)) + 1;
        token.mint(address(strategy), y);
        _vm().prank(admin);
        try vault.harvestYield(y) {} catch {}
        _vm().prank(admin);
        try vault.recallFromStrategy(dep / 2 + 1) {} catch {}
    }

    function actSweepFees() external {
        uint256 feesBefore = vault.accruedFees();
        if (feesBefore == 0) return;
        _vm().prank(admin);
        try vault.sweepProtocolFees(treasury) returns (uint256 swept) {
            if (swept > feesBefore) {
                feeSweepOverdrew = true;
            }
        } catch {}
    }
}

contract VaultYieldInvariantTest is TestBase {
    MockERC20 internal token;
    VaultAccessControl internal access;
    YieldStrategyAdapter internal strategy;
    ManagedYieldVault internal vault;
    VaultYieldHandler internal handler;

    address[3] internal actors;
    address internal treasury = address(0x3099);
    uint256 internal constant UNIT = 10 ** 18;

    function setUp() public {
        actors[0] = address(0x3001);
        actors[1] = address(0x3002);
        actors[2] = address(0x3003);

        token = new MockERC20("Synthetic Dollar", "SUSD", 18);
        access = new VaultAccessControl();
        strategy = new YieldStrategyAdapter(address(token));
        vault = new ManagedYieldVault(address(token), address(strategy), address(access), 600);
        strategy.setVault(address(vault));

        for (uint256 i = 0; i < 3; i++) {
            token.mint(actors[i], 500_000 * UNIT);
            vm.prank(actors[i]);
            token.approve(address(vault), type(uint256).max);
        }

        vm.prank(actors[0]);
        vault.deposit(50_000 * UNIT, actors[0]);

        handler = new VaultYieldHandler(token, strategy, vault, treasury, actors, UNIT);
        targetContract(address(handler));
    }

    function invariant_vaultSolvencyAndFairAccounting() public view {
        uint256 vaultBal = token.balanceOf(address(vault));
        uint256 stratBal = token.balanceOf(address(strategy));
        uint256 ta = vault.totalAssets();
        uint256 fees = vault.accruedFees();

        assertGe(vaultBal, vault.trackedIdle() + fees, "vault liquid balance below trackedIdle + accruedFees");
        assertGe(vaultBal + stratBal, ta + fees, "combined balance below totalAssets + accruedFees");
        assertGe(ta, vault.trackedIdle() + strategy.totalDeployed(), "totalAssets omitted deployed capital");
        assertFalse(handler.roundingLeakDetected(), "rounding leak allowed 0-share withdrawal");
        assertFalse(handler.feeSweepOverdrew(), "fee sweep drained beyond accruedFees");
    }
}
