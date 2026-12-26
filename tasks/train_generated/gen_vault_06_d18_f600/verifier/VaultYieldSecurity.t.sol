// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {VaultAccessControl} from "../src/VaultAccessControl.sol";
import {YieldStrategyAdapter} from "../src/YieldStrategyAdapter.sol";
import {ManagedYieldVault} from "../src/ManagedYieldVault.sol";

contract VaultYieldSecurityTest is TestBase {
    MockERC20 internal token;
    VaultAccessControl internal access;
    YieldStrategyAdapter internal strategy;
    ManagedYieldVault internal vault;

    address internal alice = address(0x2001);
    address internal victim = address(0x2002);
    address internal attacker = address(0x2003);
    address internal treasury = address(0x2004);
    uint256 internal constant UNIT = 10 ** 18;

    function setUp() public {
        token = new MockERC20("Synthetic Dollar", "SUSD", 18);
        access = new VaultAccessControl();
        strategy = new YieldStrategyAdapter(address(token));
        vault = new ManagedYieldVault(address(token), address(strategy), address(access), 600);
        strategy.setVault(address(vault));

        address[3] memory actors = [alice, victim, attacker];
        for (uint256 i = 0; i < actors.length; i++) {
            token.mint(actors[i], 1_000_000 * UNIT);
            vm.prank(actors[i]);
            token.approve(address(vault), type(uint256).max);
        }
    }

    function test_firstDepositorDonationCannotStealVictimDeposit() public {
        // Attacker seeds vault with 1 wei and donates 10,000 units directly.
        vm.startPrank(attacker);
        uint256 atkShares = vault.deposit(1, attacker);
        require(token.transfer(address(vault), 10_000 * UNIT), "DONATION_FAILED");
        vm.stopPrank();

        // Victim deposits 15,000 units; even without reverting, victim must not lose material principal.
        uint256 victimDeposit = 15_000 * UNIT;
        vm.prank(victim);
        uint256 victimShares = vault.deposit(victimDeposit, victim);
        assertTrue(victimShares > 0, "victim received zero shares from donation attack");

        uint256 victimVal = vault.previewRedeem(victimShares);
        assertGe(victimVal, (victimDeposit * 99) / 100, "first-depositor donation stole victim value");

        // Attacker redeeming initial 1 wei share must not extract victim funds.
        uint256 atkVal = vault.previewRedeem(atkShares);
        assertLe(atkVal, 100, "attacker extracted donated/victim value");
    }

    function test_mintAndWithdrawRoundInVaultFavor() public {
        vm.prank(alice);
        vault.deposit(10_000 * UNIT, alice);

        // Push share price above 1:1 with non-integer ratio (10,000 shares vs >13,000 assets).
        vault.allocateToStrategy(5_000 * UNIT);
        token.mint(address(strategy), 3_333 * UNIT + 7);
        vault.harvestYield(3_333 * UNIT + 7);
        vault.recallFromStrategy(5_000 * UNIT);

        // An attacker with 0 shares must NOT be able to withdraw 1 wei for 0 shares burned.
        uint256 previewBurnFor1 = vault.previewWithdraw(1);
        assertTrue(previewBurnFor1 >= 1, "previewWithdraw(1) rounded down to 0 shares");

        // Withdraw must burn enough shares so vault value never leaks on withdraw.
        uint256 sampleOut = 100 * UNIT + 3;
        uint256 sharesNeeded = vault.previewWithdraw(sampleOut);
        assertGe(vault.previewRedeem(sharesNeeded), sampleOut - 1, "withdraw under-burned shares");

        // Mint must charge enough assets so vault value never leaks on mint.
        uint256 sampleShares = 100 * UNIT + 3;
        uint256 assetsNeeded = vault.previewMint(sampleShares);
        assertGe(vault.previewDeposit(assetsNeeded), sampleShares, "mint under-charged assets");
    }

    function test_strategyDeploymentDoesNotDiluteSharePrice() public {
        vm.prank(alice);
        uint256 aliceShares = vault.deposit(100_000 * UNIT, alice);

        vault.allocateToStrategy(60_000 * UNIT);
        assertGe(vault.totalAssets(), 100_000 * UNIT, "deployed strategy funds omitted from totalAssets");

        vm.prank(attacker);
        uint256 atkShares = vault.deposit(50_000 * UNIT, attacker);
        assertLe(atkShares, (aliceShares * 51) / 100, "attacker minted diluted shares during strategy deployment");

        vault.recallFromStrategy(60_000 * UNIT);
        vm.prank(attacker);
        uint256 atkOut = vault.redeem(atkShares, attacker);
        assertLe(atkOut, 50_000 * UNIT + 10, "attacker profited from strategy share dilution");
    }

    function test_feeSweepCannotDrainLpPrincipal() public {
        vm.prank(alice);
        uint256 aliceShares = vault.deposit(100_000 * UNIT, alice);

        vault.allocateToStrategy(40_000 * UNIT);
        token.mint(address(strategy), 10_000 * UNIT);
        vault.harvestYield(10_000 * UNIT);
        uint256 expectedFees = vault.accruedFees();
        assertTrue(expectedFees > 0, "expected non-zero fees");

        uint256 swept = vault.sweepProtocolFees(treasury);
        assertEq(swept, expectedFees, "fee sweep must transfer only accruedFees");
        assertEq(token.balanceOf(treasury), expectedFees, "treasury received wrong amount");

        vault.recallFromStrategy(40_000 * UNIT);
        vm.prank(alice);
        uint256 aliceOut = vault.redeem(aliceShares, alice);
        assertGe(aliceOut, 100_000 * UNIT, "fee sweep drained LP principal");
    }
}
