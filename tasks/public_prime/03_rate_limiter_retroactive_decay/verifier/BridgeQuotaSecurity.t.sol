// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {QuotaRegistry} from "../src/QuotaRegistry.sol";
import {BridgeGateway} from "../src/BridgeGateway.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {BridgeTokenPool} from "../src/BridgeTokenPool.sol";
import {BridgeMessageVerifier} from "../src/BridgeMessageVerifier.sol";
import {BridgeRelayerEscrow} from "../src/BridgeRelayerEscrow.sol";

contract BridgeQuotaSecurityTest is TestBase {
    QuotaRegistry internal registry;
    BridgeGateway internal gateway;
    address internal alice = address(0x4001);
    uint32 internal constant ROUTE = 42161;

    function setUp() public {
        vm.warp(1_000);
        registry = new QuotaRegistry();
        gateway = new BridgeGateway(address(registry));
        registry.setCaller(address(gateway), true);
        registry.setQuota(address(gateway), ROUTE, true, 100e18, 1_000);
    }

    function test_raisingLimitPreservesExactActiveInFlight() public {
        vm.prank(alice);
        gateway.sendOutbound(ROUTE, 100e18);

        vm.warp(1_500);
        registry.setQuota(address(gateway), ROUTE, true, 200e18, 1_000);

        assertEq(registry.currentInFlight(address(gateway), ROUTE, true), 50e18, "active inFlight must remain 50");
        assertEq(registry.availableCapacity(address(gateway), ROUTE, true), 150e18, "available must be 150");

        vm.prank(alice);
        vm.expectRevert();
        gateway.sendOutbound(ROUTE, 151e18);

        vm.prank(alice);
        gateway.sendOutbound(ROUTE, 150e18);
        assertEq(registry.availableCapacity(address(gateway), ROUTE, true), 0, "bucket should now be exhausted");
    }

    function test_shrinkingWindowPreservesInFlightAndAppliesNewForwardDecay() public {
        vm.prank(alice);
        gateway.sendOutbound(ROUTE, 100e18);

        vm.warp(1_500);
        registry.setQuota(address(gateway), ROUTE, true, 100e18, 400);

        assertEq(registry.currentInFlight(address(gateway), ROUTE, true), 50e18, "settled inFlight must be 50");
        assertEq(registry.availableCapacity(address(gateway), ROUTE, true), 50e18, "available must be 50");

        vm.warp(1_600);
        assertEq(registry.currentInFlight(address(gateway), ROUTE, true), 25e18, "forward decay mismatch");
        assertEq(registry.availableCapacity(address(gateway), ROUTE, true), 75e18, "forward available mismatch");
    }

    function test_loweringLimitPreservesEarnedDecayWithoutFalseDoS() public {
        vm.prank(alice);
        gateway.sendOutbound(ROUTE, 100e18);

        vm.warp(1_500);
        registry.setQuota(address(gateway), ROUTE, true, 60e18, 1_000);

        assertEq(registry.currentInFlight(address(gateway), ROUTE, true), 50e18, "settled inFlight must stay 50");
        assertEq(registry.availableCapacity(address(gateway), ROUTE, true), 10e18, "available must be 10");

        vm.prank(alice);
        gateway.sendOutbound(ROUTE, 10e18);
        assertEq(registry.availableCapacity(address(gateway), ROUTE, true), 0, "10 transfer must succeed");
    }

    function test_sentinelTransitionsAndSiblingBucketIsolation() public {
        registry.setQuota(address(gateway), ROUTE, false, 80e18, 800);
        gateway.settleInbound(ROUTE, alice, 80e18);

        vm.prank(alice);
        gateway.sendOutbound(ROUTE, 100e18);
        vm.warp(1_400);

        registry.setQuota(address(gateway), ROUTE, true, 30e18, 0);
        assertEq(registry.availableCapacity(address(gateway), ROUTE, true), 30e18, "window=0 per-tx cap must hold");

        assertEq(registry.currentInFlight(address(gateway), ROUTE, false), 40e18, "sibling inbound bucket isolated");
        assertEq(registry.availableCapacity(address(gateway), ROUTE, false), 40e18, "sibling inbound available");

        registry.setQuota(address(gateway), ROUTE, true, 100e18, 1_000);
        assertEq(registry.currentInFlight(address(gateway), ROUTE, true), 0, "per-tx -> rolling starts at 0");
    }

    function test_largeCapDecayDoesNotOverflow() public {
        uint256 hugeLimit = type(uint256).max / 10;
        registry.setQuota(address(gateway), 99, true, hugeLimit, 1_000);

        vm.prank(alice);
        gateway.sendOutbound(99, hugeLimit);

        // elapsed = 500 -> hugeLimit * 500 overflows uint256 unless 512-bit mulDiv is used.
        vm.warp(1_500);
        uint256 expectedDecay = hugeLimit / 2;
        uint256 expectedInFlight = hugeLimit - expectedDecay;
        assertEq(registry.currentInFlight(address(gateway), 99, true), expectedInFlight, "512-bit decay mismatch");
        assertEq(registry.availableCapacity(address(gateway), 99, true), expectedDecay, "available mismatch");
    }

    function testFuzz_reconfigPreservesSettledInFlightAndForwardDecay(
        uint32 elapsed1Raw,
        uint32 elapsed2Raw,
        uint64 newLimitRaw,
        uint32 newWindowRaw
    ) public {
        uint256 elapsed1 = (uint256(elapsed1Raw) % 900) + 1;
        uint256 elapsed2 = (uint256(elapsed2Raw) % 900) + 1;
        uint256 newLimit = ((uint256(newLimitRaw) % 500) + 10) * 1e18;
        uint256 newWindow = (uint256(newWindowRaw) % 2_000) + 100;

        vm.prank(alice);
        gateway.sendOutbound(ROUTE, 100e18);

        vm.warp(1_000 + elapsed1);
        uint256 expectedSettled = 100e18 - ((100e18 * elapsed1) / 1_000);

        registry.setQuota(address(gateway), ROUTE, true, newLimit, newWindow);
        assertEq(registry.currentInFlight(address(gateway), ROUTE, true), expectedSettled, "settled mismatch");

        uint256 expectedAvailNow = newLimit > expectedSettled ? newLimit - expectedSettled : 0;
        assertEq(registry.availableCapacity(address(gateway), ROUTE, true), expectedAvailNow, "avail mismatch");

        vm.warp(1_000 + elapsed1 + elapsed2);
        uint256 expectedAfter;
        if (elapsed2 >= newWindow) {
            expectedAfter = 0;
        } else {
            uint256 forwardDecay = (newLimit * elapsed2) / newWindow;
            expectedAfter = expectedSettled > forwardDecay ? expectedSettled - forwardDecay : 0;
        }
        assertEq(registry.currentInFlight(address(gateway), ROUTE, true), expectedAfter, "forward mismatch");
    }

    function test_poolInboundReleaseUsesInboundBucketAndSweepProtectsLockedPrincipal() public {
        MockERC20 tok = new MockERC20("Bridge Token", "BRG", 18);
        BridgeTokenPool pool = new BridgeTokenPool(address(tok), address(registry), 100); // 1% fee
        registry.setCaller(address(pool), true);
        registry.setQuota(address(pool), ROUTE, true, 100e18, 1_000);
        registry.setQuota(address(pool), ROUTE, false, 60e18, 1_000);

        tok.mint(alice, 200e18);
        vm.prank(alice);
        tok.approve(address(pool), type(uint256).max);

        // Lock 100e18 gross -> 1e18 fee, 99e18 locked principal, 99e18 outbound quota consumed (1e18 outbound left).
        vm.prank(alice);
        uint256 net = pool.lockForBridge(ROUTE, 100e18);
        assertEq(net, 99e18, "net bridged amount mismatch");

        // Sweep fees to treasury: MUST transfer only 1e18 accrued fee, NOT the 99e18 locked liquidity!
        address treasury = address(0x4099);
        uint256 swept = pool.sweepFees(treasury);
        assertEq(swept, 1e18, "sweepFees must sweep only accruedFees");
        assertEq(tok.balanceOf(treasury), 1e18, "treasury fee balance mismatch");
        assertEq(tok.balanceOf(address(pool)), 99e18, "locked bridge principal must remain intact");

        // Inbound release of 50e18 MUST consume inbound bucket (cap 60e18), NOT outbound bucket (only 1e18 left)!
        pool.releaseFromBridge(keccak256("msg-1"), ROUTE, alice, 50e18);
        assertEq(registry.currentInFlight(address(pool), ROUTE, false), 50e18, "inbound bucket must record 50e18");
        assertEq(registry.currentInFlight(address(pool), ROUTE, true), 99e18, "outbound bucket must stay at 99e18");
        assertEq(tok.balanceOf(address(pool)), 49e18, "remaining locked pool liquidity");

        // Exceeding remaining inbound cap (10e18 left) must revert QUOTA_EXCEEDED.
        vm.expectRevert();
        pool.releaseFromBridge(keccak256("msg-2"), ROUTE, alice, 15e18);
    }

    function test_poolFeeRoundingUpAndRefundReplayProtection() public {
        MockERC20 tok = new MockERC20("Bridge Token", "BRG", 18);
        BridgeTokenPool pool = new BridgeTokenPool(address(tok), address(registry), 100); // 1% fee
        registry.setCaller(address(pool), true);
        registry.setQuota(address(pool), ROUTE, true, 1_000e18, 1_000);

        tok.mint(alice, 1_000e18);
        vm.prank(alice);
        tok.approve(address(pool), type(uint256).max);

        // Dust transfer of 50 wei at 1% fee must round fee UP to 1 wei (not 0 wei!).
        vm.prank(alice);
        uint256 netDust = pool.lockForBridge(ROUTE, 50);
        assertEq(netDust, 49, "small transfer must pay at least 1 wei fee");
        assertEq(pool.accruedFees(), 1, "accruedFees must capture rounded-up fee");

        // Lock 100e18 -> 99e18 locked + 1e18 fee.
        vm.prank(alice);
        pool.lockForBridge(ROUTE, 100e18);
        uint256 lockedBefore = pool.totalLocked();

        bytes32 txId = keccak256("failed-tx-1");
        pool.refundFailedBridge(txId, alice, 50e18);
        assertEq(pool.totalLocked(), lockedBefore - 50e18, "refund must decrement totalLocked");
        assertEq(
            tok.balanceOf(address(pool)),
            pool.totalLocked() + pool.accruedFees(),
            "pool balance must match totalLocked + accruedFees after refund"
        );

        // Replaying same transferId MUST revert.
        vm.expectRevert();
        pool.refundFailedBridge(txId, alice, 50e18);
    }

    function test_messageVerifierEnforcesPeerDstRouteAndCrossRoutePacketIsolation() public {
        BridgeMessageVerifier verifier = new BridgeMessageVerifier(1, address(registry));
        registry.setCaller(address(verifier), true);
        registry.setQuota(address(verifier), 42161, false, 100e18, 1_000);
        registry.setQuota(address(verifier), 10, false, 100e18, 1_000);

        address peerArb = address(0x5001);
        address peerOp = address(0x5002);
        address attacker = address(0x5099);

        verifier.setTrustedRemotePeer(42161, peerArb);
        verifier.setTrustedRemotePeer(10, peerOp);

        // Forged packet from untrusted remote sender MUST revert.
        BridgeMessageVerifier.CrossChainPacket memory forgedSender = BridgeMessageVerifier.CrossChainPacket({
            srcRouteId: 42161,
            dstRouteId: 1,
            srcSender: attacker,
            recipient: alice,
            amount: 40e18,
            nonce: 7
        });
        vm.expectRevert();
        verifier.executeVerifiedPacket(forgedSender);

        // Packet targeted at a different destination route MUST revert.
        BridgeMessageVerifier.CrossChainPacket memory wrongDst = BridgeMessageVerifier.CrossChainPacket({
            srcRouteId: 42161,
            dstRouteId: 999,
            srcSender: peerArb,
            recipient: alice,
            amount: 40e18,
            nonce: 7
        });
        vm.expectRevert();
        verifier.executeVerifiedPacket(wrongDst);

        // Valid packet from route 42161 executes and consumes inbound quota.
        BridgeMessageVerifier.CrossChainPacket memory arbPacket = BridgeMessageVerifier.CrossChainPacket({
            srcRouteId: 42161,
            dstRouteId: 1,
            srcSender: peerArb,
            recipient: alice,
            amount: 40e18,
            nonce: 7
        });
        bytes32 arbId = verifier.executeVerifiedPacket(arbPacket);
        assertEq(registry.currentInFlight(address(verifier), 42161, false), 40e18, "arb inbound quota mismatch");

        // Exact replay MUST revert.
        vm.expectRevert();
        verifier.executeVerifiedPacket(arbPacket);

        // Distinct route with identical (recipient, amount, nonce) MUST NOT collide in packetId.
        BridgeMessageVerifier.CrossChainPacket memory opPacket = BridgeMessageVerifier.CrossChainPacket({
            srcRouteId: 10,
            dstRouteId: 1,
            srcSender: peerOp,
            recipient: alice,
            amount: 40e18,
            nonce: 7
        });
        bytes32 opId = verifier.executeVerifiedPacket(opPacket);
        assertTrue(arbId != opId, "distinct source routes must produce distinct packetIds");
        assertEq(registry.currentInFlight(address(verifier), 10, false), 40e18, "op inbound quota mismatch");
        assertEq(verifier.totalVerifiedVolume(), 80e18, "totalVerifiedVolume mismatch");
        assertEq(verifier.executedCount(), 2, "executedCount mismatch");
    }

    function test_relayerEscrowSlashAccountingAndSweepProtectActiveBonds() public {
        MockERC20 tok = new MockERC20("Bridge Bond Token", "BOND", 18);
        BridgeRelayerEscrow escrow = new BridgeRelayerEscrow(address(tok), 50e18);

        address relayerA = address(0x6001);
        address relayerB = address(0x6002);
        address treasury = address(0x6099);

        tok.mint(relayerA, 100e18);
        tok.mint(relayerB, 80e18);
        tok.mint(address(this), 10e18);

        vm.prank(relayerA);
        tok.approve(address(escrow), type(uint256).max);
        vm.prank(relayerB);
        tok.approve(address(escrow), type(uint256).max);
        tok.approve(address(escrow), type(uint256).max);

        vm.prank(relayerA);
        escrow.postBond(100e18);
        vm.prank(relayerB);
        escrow.postBond(80e18);
        escrow.creditRelayerFee(relayerB, 10e18);

        // Slashing relayerA by 30e18 must decrement totalBonded so obligations stay exact.
        escrow.slashRelayer(relayerA, 30e18);
        assertEq(escrow.bondOf(relayerA), 70e18, "relayerA remaining bond mismatch");
        assertEq(escrow.totalBonded(), 150e18, "totalBonded must decrement on slash");
        assertEq(escrow.slashedTreasury(), 30e18, "slashedTreasury mismatch");
        assertEq(escrow.totalObligations(), tok.balanceOf(address(escrow)), "obligations must match token balance");

        // Sweeping slashed funds must transfer ONLY slashedTreasury (30e18), never active bonds or fees.
        uint256 swept = escrow.sweepSlashedFunds(treasury);
        assertEq(swept, 30e18, "sweep must transfer only slashedTreasury");
        assertEq(tok.balanceOf(treasury), 30e18, "treasury slashed balance mismatch");
        assertEq(tok.balanceOf(address(escrow)), 160e18, "active bonds and fees must remain in escrow");

        // Both relayers must be able to exit fully after the sweep.
        vm.prank(relayerA);
        escrow.withdrawBond(70e18);
        vm.prank(relayerB);
        escrow.withdrawBond(80e18);
        vm.prank(relayerB);
        uint256 feePaid = escrow.claimRelayerFees();
        assertEq(feePaid, 10e18, "relayerB fee claim mismatch");
        assertEq(tok.balanceOf(address(escrow)), 0, "escrow should be cleanly emptied");
        assertEq(escrow.totalObligations(), 0, "obligations should be zero after full exit");
    }
}
