// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./TestBase.sol";
import "../src/MockERC20.sol";
import "../src/SettlementAccessControl.sol";
import "../src/SettlementComplianceRegistry.sol";
import "../src/SettlementOutflowGuard.sol";
import "../src/SolverRegistryEscrow.sol";
import "../src/OrderDigestVerifier.sol";
import "../src/MakerEscrowBook.sol";
import "../src/FeeSplitterGateway.sol";
import "../src/SwapVenueMock.sol";
import "../src/IntentSettlementEngine.sol";
import "../src/SettlementTelemetryLens.sol";

contract HonestSolver is ISolverCallback {
    SwapVenueMock public immutable venue;

    constructor(SwapVenueMock venue_) {
        venue = venue_;
    }

    function onSolveOrder(
        address inputToken,
        address outputToken,
        uint256 inputAmount,
        uint256,
        address settlementVault,
        bytes calldata
    ) external override {
        MockERC20(inputToken).approve(address(venue), inputAmount);
        venue.swapExactIn(inputToken, outputToken, inputAmount, settlementVault);
    }
}

contract SettlementProtocolTest is TestBase {
    uint256 internal constant IN_UNIT = 1000000000000000000;
    uint256 internal constant OUT_UNIT = 1000000000000000000;
    uint256 internal constant MAKER_PK = 0xA11CE1;
    address internal maker;
    address internal constant TREASURY = address(0xFEE1);

    MockERC20 internal tokenIn;
    MockERC20 internal tokenOut;
    MockERC20 internal bondToken;
    SettlementAccessControl internal ac;
    SettlementComplianceRegistry internal compliance;
    SettlementOutflowGuard internal outflowGuard;
    SolverRegistryEscrow internal solverReg;
    OrderDigestVerifier internal verifier;
    MakerEscrowBook internal escrow;
    FeeSplitterGateway internal splitter;
    SwapVenueMock internal venue;
    IntentSettlementEngine internal engine;
    SettlementTelemetryLens internal lens;
    HonestSolver internal solver;

    function setUp() public {
        vm.warp(1_700_000_000);
        maker = vm.addr(MAKER_PK);
        tokenIn = new MockERC20("Input Token", "TIN", 18);
        tokenOut = new MockERC20("Output Token", "TOUT", 18);
        bondToken = new MockERC20("Bond Token", "BND", 18);
        ac = new SettlementAccessControl(address(this));
        compliance = new SettlementComplianceRegistry(address(ac));
        outflowGuard = new SettlementOutflowGuard(address(ac));
        solverReg = new SolverRegistryEscrow(address(bondToken), address(ac));
        verifier = new OrderDigestVerifier(address(ac));
        escrow = new MakerEscrowBook(address(ac));
        splitter = new FeeSplitterGateway(address(ac), TREASURY);
        venue = new SwapVenueMock();
        engine = new IntentSettlementEngine(
            address(ac),
            address(compliance),
            address(outflowGuard),
            address(solverReg),
            address(verifier),
            address(escrow),
            TREASURY
        );
        lens = new SettlementTelemetryLens(address(engine), address(solverReg), address(verifier), address(escrow), address(splitter));
        solver = new HonestSolver(venue);

        verifier.setSettlementEngine(address(engine));
        escrow.setSettlementEngine(address(engine));

        // 1 IN_UNIT -> 2 OUT_UNIT
        venue.setRate(address(tokenIn), address(tokenOut), (2 * OUT_UNIT * 1e18) / IN_UNIT);
        tokenOut.mint(address(venue), 100_000 * OUT_UNIT);
        tokenIn.mint(maker, 10_000 * IN_UNIT);
        bondToken.mint(address(solver), 1500 * 10);

        vm.startPrank(address(solver));
        bondToken.approve(address(solverReg), 1500 * 2);
        solverReg.registerSolver(1500 * 2);
        vm.stopPrank();
    }

    function test_smokeSignedOrderFillAndLens() public {
        OrderDigestVerifier.SignedOrder memory ord = OrderDigestVerifier.SignedOrder({
            maker: maker,
            recipient: maker,
            inputToken: address(tokenIn),
            outputToken: address(tokenOut),
            inputAmount: 100 * IN_UNIT,
            minOutputAmount: 190 * OUT_UNIT,
            nonce: 1,
            deadline: block.timestamp + 1 hours
        });
        bytes32 digest = verifier.computeOrderDigest(ord);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(MAKER_PK, digest);

        vm.prank(maker);
        tokenIn.approve(address(engine), 100 * IN_UNIT);

        vm.prank(address(solver));
        uint256 netOut = engine.fillSignedOrder(ord, v, r, s, "");
        assertGe(netOut, 190 * OUT_UNIT, "maker received min output");
        assertEq(lens.getSnapshot().totalOrdersFilled, 1, "lens orders count");
    }

    function test_smokeEscrowCreateAndCancel() public {
        vm.startPrank(maker);
        tokenIn.approve(address(escrow), 200 * IN_UNIT);
        uint256 oid = escrow.createEscrowOrder(address(tokenIn), address(tokenOut), 200 * IN_UNIT, 350 * OUT_UNIT, block.timestamp + 1 days);
        uint256 refunded = escrow.cancelEscrowOrder(oid);
        vm.stopPrank();
        assertEq(refunded, 200 * IN_UNIT, "escrow refunded");
    }
}
