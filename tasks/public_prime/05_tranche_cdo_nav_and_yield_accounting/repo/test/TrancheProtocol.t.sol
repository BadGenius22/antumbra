// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MockAssetToken} from "../src/MockAssetToken.sol";
import {StrategySleeveMock} from "../src/StrategySleeveMock.sol";
import {TrancheAccessControl} from "../src/TrancheAccessControl.sol";
import {TrancheTimelockController} from "../src/TrancheTimelockController.sol";
import {TrancheComplianceRegistry} from "../src/TrancheComplianceRegistry.sol";
import {YieldSleeveAllocator} from "../src/YieldSleeveAllocator.sol";
import {SeniorTrancheVault} from "../src/SeniorTrancheVault.sol";
import {JuniorTrancheVault} from "../src/JuniorTrancheVault.sol";
import {TrancheFeeCollector} from "../src/TrancheFeeCollector.sol";
import {TrancheAccountant} from "../src/TrancheAccountant.sol";
import {TrancheKernel} from "../src/TrancheKernel.sol";
import {TrancheRedemptionRouter} from "../src/TrancheRedemptionRouter.sol";
import {TrancheLens} from "../src/TrancheLens.sol";

contract TrancheProtocolTest is TestBase {
    MockAssetToken internal asset;
    TrancheAccessControl internal acl;
    TrancheTimelockController internal timelock;
    TrancheComplianceRegistry internal compliance;
    YieldSleeveAllocator internal allocator;
    StrategySleeveMock internal stSleeveA;
    StrategySleeveMock internal stSleeveB;
    StrategySleeveMock internal jtSleeveA;
    TrancheFeeCollector internal feeCollector;
    TrancheAccountant internal accountant;
    TrancheKernel internal kernel;
    SeniorTrancheVault internal seniorVault;
    JuniorTrancheVault internal juniorVault;
    TrancheRedemptionRouter internal router;
    TrancheLens internal lens;

    address internal alice = address(0xA11CE1);
    address internal bob = address(0xB0B1);
    address internal feeRecipient = address(0xFEE1);

    function setUp() public {
        asset = new MockAssetToken("USD Reserve", "USDR", 18);
        acl = new TrancheAccessControl(address(this));
        timelock = new TrancheTimelockController(address(acl), 1 hours);
        compliance = new TrancheComplianceRegistry(address(acl));
        allocator = new YieldSleeveAllocator(address(asset), address(acl));
        feeCollector = new TrancheFeeCollector(address(acl), feeRecipient);
        accountant = new TrancheAccountant(
            address(acl),
            0.20e18, // 20% minimum coverage
            0.85e18, // 85% LLTV
            0.30e18, // 30% senior yield share to junior
            0.10e18, // 10% senior fee
            0.10e18, // 10% junior fee
            0.05e18, // 5% self-liquidation bonus
            7 days   // fixed-term recovery window
        );
        kernel = new TrancheKernel(
            address(asset),
            address(acl),
            address(compliance),
            address(allocator),
            address(feeCollector),
            address(accountant)
        );
        seniorVault = new SeniorTrancheVault("Senior Tranche", "srTR", address(kernel), address(compliance));
        juniorVault = new JuniorTrancheVault("Junior Tranche", "jrTR", address(kernel), address(compliance));

        allocator.setKernel(address(kernel));
        accountant.setKernel(address(kernel));
        feeCollector.configure(address(kernel), address(seniorVault), address(juniorVault));
        kernel.configureVaults(address(seniorVault), address(juniorVault));

        stSleeveA = new StrategySleeveMock(address(asset), address(allocator), "Senior-Sleeve-A");
        stSleeveB = new StrategySleeveMock(address(asset), address(allocator), "Senior-Sleeve-B");
        jtSleeveA = new StrategySleeveMock(address(asset), address(allocator), "Junior-Sleeve-A");
        allocator.registerSleeve(true, address(stSleeveA));
        allocator.registerSleeve(true, address(stSleeveB));
        allocator.registerSleeve(false, address(jtSleeveA));

        router = new TrancheRedemptionRouter(
            address(asset),
            address(acl),
            address(compliance),
            address(kernel),
            address(seniorVault),
            address(juniorVault),
            1 hours
        );
        lens = new TrancheLens(
            address(allocator),
            address(seniorVault),
            address(juniorVault),
            address(feeCollector),
            address(accountant),
            address(kernel),
            address(router)
        );

        asset.mint(alice, 1_000_000e18);
        asset.mint(bob, 1_000_000e18);
    }

    function test_depositYieldWaterfallAndRedeemLifecycle() public {
        vm.startPrank(bob);
        asset.approve(address(kernel), 50_000e18);
        uint256 jtShares = kernel.depositJunior(50_000e18, bob);
        vm.stopPrank();
        assertEq(jtShares, 50_000e18, "JT_INIT_SHARES");

        vm.startPrank(alice);
        asset.approve(address(kernel), 100_000e18);
        uint256 stShares = kernel.depositSenior(100_000e18, alice);
        vm.stopPrank();
        assertEq(stShares, 100_000e18, "ST_INIT_SHARES");

        allocator.allocateToSleeve(true, 0, 100_000e18);
        allocator.allocateToSleeve(false, 0, 50_000e18);

        // Senior sleeve earns 10,000 yield -> 3,000 goes to JT risk premium, 7,000 to ST.
        stSleeveA.realizeYield(10_000e18);
        kernel.syncAccounting();

        assertEq(accountant.seniorEffectiveNav(), 107_000e18, "ST_EFF_AFTER_YIELD");
        assertEq(accountant.juniorEffectiveNav(), 53_000e18, "JT_EFF_AFTER_YIELD");
        assertGt(seniorVault.balanceOf(feeRecipient), 0, "ST_FEE_SHARES");
        assertGt(juniorVault.balanceOf(feeRecipient), 0, "JT_FEE_SHARES");

        // Senior redeems half shares cleanly.
        vm.prank(alice);
        uint256 stOut = kernel.redeemSenior(stShares / 2, alice);
        assertGt(stOut, 50_000e18, "ST_REDEEM_WITH_YIELD");

        // Junior redeems a portion cleanly while coverage stays satisfied.
        vm.prank(bob);
        uint256 jtOut = kernel.redeemJunior(10_000e18, bob);
        assertGt(jtOut, 10_000e18, "JT_REDEEM_WITH_PREMIUM");
    }

    function test_juniorAbsorbsSeniorLossAndRecoversInFixedTerm() public {
        vm.startPrank(bob);
        asset.approve(address(kernel), 40_000e18);
        kernel.depositJunior(40_000e18, bob);
        vm.stopPrank();

        vm.startPrank(alice);
        asset.approve(address(kernel), 100_000e18);
        kernel.depositSenior(100_000e18, alice);
        vm.stopPrank();

        allocator.allocateToSleeve(true, 0, 100_000e18);

        // Senior sleeve loses 10,000 -> JT absorbs full loss, market enters FIXED_TERM.
        stSleeveA.realizeCollateralLoss(10_000e18);
        kernel.syncAccounting();

        assertEq(accountant.seniorEffectiveNav(), 100_000e18, "ST_PROTECTED");
        assertEq(accountant.juniorEffectiveNav(), 30_000e18, "JT_ABSORBED");
        assertEq(accountant.juniorCoverageImpermanentLoss(), 10_000e18, "JT_COV_IL");
        assertTrue(accountant.marketState() == TrancheAccountant.MarketState.FIXED_TERM, "FIXED_TERM");

        // Underlying recovers 10,000 before fixed term expires -> JT restored, returns to PERPETUAL.
        vm.warp(block.timestamp + 2 days);
        stSleeveA.realizeYield(10_000e18);
        kernel.syncAccounting();

        assertEq(accountant.juniorEffectiveNav(), 40_000e18, "JT_RESTORED");
        assertEq(accountant.juniorCoverageImpermanentLoss(), 0, "JT_COV_CLEARED");
        assertTrue(accountant.marketState() == TrancheAccountant.MarketState.PERPETUAL, "PERPETUAL_AGAIN");
    }

    function test_asyncEpochRouterQueuesAndSettlesDepositsAndRedemptions() public {
        vm.startPrank(bob);
        asset.approve(address(router), 40_000e18);
        router.queueDeposit(false, 40_000e18, bob);
        vm.stopPrank();

        vm.warp(block.timestamp + 1 hours);
        router.settleEpochQueue(10);
        assertEq(juniorVault.balanceOf(bob), 40_000e18, "JT_QUEUED_DEPOSIT_MINTED");

        vm.startPrank(alice);
        asset.approve(address(router), 80_000e18);
        router.queueDeposit(true, 80_000e18, alice);
        vm.stopPrank();

        vm.warp(block.timestamp + 1 hours);
        router.settleEpochQueue(10);
        assertEq(seniorVault.balanceOf(alice), 80_000e18, "ST_QUEUED_DEPOSIT_MINTED");

        vm.startPrank(alice);
        seniorVault.approve(address(router), 20_000e18);
        router.queueRedemption(true, 20_000e18, alice);
        vm.stopPrank();

        uint256 balBefore = asset.balanceOf(alice);
        vm.warp(block.timestamp + 1 hours);
        router.settleEpochQueue(10);
        assertEq(asset.balanceOf(alice) - balBefore, 20_000e18, "ST_QUEUED_REDEEM_SETTLED");

        TrancheLens.ProtocolSnapshot memory snap = lens.getSnapshot();
        assertEq(snap.stEffectiveNav + snap.jtEffectiveNav, snap.stRawNav + snap.jtRawNav, "CONSERVATION");
    }
}
