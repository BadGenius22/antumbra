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

contract InvSolver is ISolverCallback {
    SwapVenueMock public immutable venue;
    constructor(SwapVenueMock venue_) { venue = venue_; }
    function onSolveOrder(address tIn, address tOut, uint256 amtIn, uint256, address vault, bytes calldata) external override {
        MockERC20(tIn).approve(address(venue), amtIn);
        venue.swapExactIn(tIn, tOut, amtIn, vault);
    }
}

contract SettlementInvariantHandler {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 internal constant IN_UNIT = 1000000000000000000;
    uint256 internal constant OUT_UNIT = 1000000000000000000;
    uint256 internal constant MAKER_PK = 0xA11CE1;

    MockERC20 public tokenIn;
    MockERC20 public tokenOut;
    MakerEscrowBook public escrow;
    OrderDigestVerifier public verifier;
    IntentSettlementEngine public engine;
    InvSolver public solver;
    address public maker;
    uint256 public nextNonce = 1;
    uint256[] public createdOrders;

    constructor(
        MockERC20 tIn_,
        MockERC20 tOut_,
        MakerEscrowBook escrow_,
        OrderDigestVerifier verifier_,
        IntentSettlementEngine engine_,
        InvSolver solver_,
        address maker_
    ) {
        tokenIn = tIn_;
        tokenOut = tOut_;
        escrow = escrow_;
        verifier = verifier_;
        engine = engine_;
        solver = solver_;
        maker = maker_;
    }

    function actCreateEscrow(uint256 rawAmt) external {
        uint256 amt = (rawAmt % (200 * IN_UNIT)) + (5 * IN_UNIT);
        if (tokenIn.balanceOf(maker) < amt) return;
        vm.startPrank(maker);
        tokenIn.approve(address(escrow), amt);
        try escrow.createEscrowOrder(address(tokenIn), address(tokenOut), amt, OUT_UNIT, block.timestamp + 2 days) returns (uint256 oid) {
            createdOrders.push(oid);
        } catch {}
        vm.stopPrank();
    }

    function actCancelEscrow(uint256 idxSeed) external {
        if (createdOrders.length == 0) return;
        uint256 oid = createdOrders[idxSeed % createdOrders.length];
        vm.prank(maker);
        try escrow.cancelEscrowOrder(oid) {} catch {}
    }

    function actFillOrder(uint256 rawAmt) external {
        uint256 amt = (rawAmt % (100 * IN_UNIT)) + (5 * IN_UNIT);
        if (tokenIn.balanceOf(maker) < amt) return;
        uint256 n = nextNonce++;
        OrderDigestVerifier.SignedOrder memory ord = OrderDigestVerifier.SignedOrder({
            maker: maker,
            recipient: maker,
            inputToken: address(tokenIn),
            outputToken: address(tokenOut),
            inputAmount: amt,
            minOutputAmount: (amt * OUT_UNIT) / IN_UNIT,
            nonce: n,
            deadline: block.timestamp + 1 days
        });
        bytes32 digest = verifier.computeOrderDigest(ord);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(MAKER_PK, digest);
        vm.prank(maker);
        tokenIn.approve(address(engine), amt);
        vm.prank(address(solver));
        try engine.fillSignedOrder(ord, v, r, s, "") {} catch {}
    }
}

contract SettlementInvariantTest is TestBase {
    uint256 internal constant IN_UNIT = 1000000000000000000;
    uint256 internal constant OUT_UNIT = 1000000000000000000;
    uint256 internal constant MAKER_PK = 0xA11CE1;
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
    InvSolver internal solver;
    SettlementInvariantHandler internal handler;

    function setUp() public {
        vm.warp(1_700_000_000);
        address maker = vm.addr(MAKER_PK);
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
        solver = new InvSolver(venue);
        verifier.setSettlementEngine(address(engine));
        escrow.setSettlementEngine(address(engine));

        venue.setRate(address(tokenIn), address(tokenOut), (2 * OUT_UNIT * 1e18) / IN_UNIT);
        tokenOut.mint(address(venue), 500_000 * OUT_UNIT);
        tokenIn.mint(maker, 100_000 * IN_UNIT);
        bondToken.mint(address(solver), 1500 * 10);

        vm.startPrank(address(solver));
        bondToken.approve(address(solverReg), 1500 * 2);
        solverReg.registerSolver(1500 * 2);
        vm.stopPrank();

        handler = new SettlementInvariantHandler(tokenIn, tokenOut, escrow, verifier, engine, solver, maker);
        targetContract(address(handler));
    }

    function invariant_settlementEscrowAndFeeConservation() public view {
        assertGe(tokenIn.balanceOf(address(escrow)), escrow.totalEscrowedByToken(address(tokenIn)), "escrow backed");
        assertGe(tokenOut.balanceOf(address(engine)), engine.accruedEngineFees(address(tokenOut)), "engine fees backed");
        assertGe(bondToken.balanceOf(address(solverReg)), solverReg.totalBonded(), "solver bonds backed");
        assertEq(engine.feeRecipient(), TREASURY, "treasury unhijacked");
    }
}
