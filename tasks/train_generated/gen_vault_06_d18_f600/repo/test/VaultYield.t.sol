// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {VaultAccessControl} from "../src/VaultAccessControl.sol";
import {YieldStrategyAdapter} from "../src/YieldStrategyAdapter.sol";
import {ManagedYieldVault} from "../src/ManagedYieldVault.sol";
import {VaultRouter} from "../src/VaultRouter.sol";

contract VaultYieldTest is TestBase {
    MockERC20 internal token;
    VaultAccessControl internal access;
    YieldStrategyAdapter internal strategy;
    ManagedYieldVault internal vault;
    VaultRouter internal router;

    address internal alice = address(0x1001);
    address internal bob = address(0x1002);
    uint256 internal constant UNIT = 10 ** 18;

    function setUp() public {
        token = new MockERC20("Synthetic Dollar", "SUSD", 18);
        access = new VaultAccessControl();
        strategy = new YieldStrategyAdapter(address(token));
        vault = new ManagedYieldVault(address(token), address(strategy), address(access), 600);
        strategy.setVault(address(vault));
        router = new VaultRouter(address(vault));

        token.mint(alice, 500_000 * UNIT);
        token.mint(bob, 500_000 * UNIT);
        vm.prank(alice);
        token.approve(address(vault), type(uint256).max);
        vm.prank(alice);
        token.approve(address(router), type(uint256).max);
        vm.prank(bob);
        token.approve(address(vault), type(uint256).max);
    }

    function test_basicDepositAndRedeemRoundTrip() public {
        vm.prank(alice);
        uint256 shares = vault.deposit(10_000 * UNIT, alice);
        assertTrue(shares > 0, "expected shares");

        uint256 balBefore = token.balanceOf(alice);
        vm.prank(alice);
        uint256 out = vault.redeem(shares, alice);
        assertGe(out, 10_000 * UNIT - 10, "redeem payout unexpectedly low");
        assertEq(token.balanceOf(alice) - balBefore, out, "transfer mismatch");
    }

    function test_strategyAllocationRecallAndYieldHarvest() public {
        vm.prank(alice);
        uint256 shares = vault.deposit(100_000 * UNIT, alice);

        vault.allocateToStrategy(40_000 * UNIT);
        assertEq(strategy.totalDeployed(), 40_000 * UNIT, "deployed mismatch");

        token.mint(address(strategy), 5_000 * UNIT);
        vault.harvestYield(5_000 * UNIT);
        assertTrue(vault.accruedFees() > 0, "expected performance fee");

        vault.recallFromStrategy(40_000 * UNIT);
        assertEq(strategy.totalDeployed(), 0, "recall failed");

        vm.prank(alice);
        uint256 out = vault.redeem(shares, alice);
        assertTrue(out > 100_000 * UNIT, "alice should earn net yield");
    }

    function test_routerDepositWithSlippage() public {
        vm.prank(alice);
        uint256 quote = router.previewDepositQuote(5_000 * UNIT);
        vm.prank(alice);
        uint256 shares = router.depositWithSlippage(5_000 * UNIT, quote);
        assertEq(shares, quote, "router shares mismatch");
    }
}
