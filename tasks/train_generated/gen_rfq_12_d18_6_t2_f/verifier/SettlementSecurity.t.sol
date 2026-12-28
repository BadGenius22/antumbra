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

contract MaliciousSolver is ISolverCallback {
    enum Mode {
        HONEST,
        SEND_FAKE_OUT,
        KEEP_HALF_INPUT,
        SEND_ZERO_OUT
    }

    SwapVenueMock public immutable venue;
    Mode public mode;
    address public fakeToken;

    constructor(SwapVenueMock venue_) {
        venue = venue_;
    }

    function setMode(Mode m, address fake_) external {
        mode = m;
        fakeToken = fake_;
    }

    function onSolveOrder(
        address inputToken,
        address outputToken,
        uint256 inputAmount,
        uint256 minOutputAmount,
        address settlementVault,
        bytes calldata
    ) external override {
        if (mode == Mode.SEND_FAKE_OUT) {
            MockERC20(inputToken).approve(address(venue), inputAmount);
            MockERC20(inputToken).transfer(address(venue), inputAmount);
            MockERC20(fakeToken).transfer(settlementVault, minOutputAmount * 2);
            return;
        }
        if (mode == Mode.KEEP_HALF_INPUT) {
            uint256 used = (inputAmount * 55) / 100;
            MockERC20(inputToken).approve(address(venue), used);
            venue.swapExactIn(inputToken, outputToken, used, settlementVault);
            return;
        }
        if (mode == Mode.SEND_ZERO_OUT) {
            MockERC20(inputToken).transfer(address(venue), inputAmount);
            return;
        }
        MockERC20(inputToken).approve(address(venue), inputAmount);
        venue.swapExactIn(inputToken, outputToken, inputAmount, settlementVault);
    }
}

contract SettlementSecurityTest is TestBase {
    uint256 internal constant IN_UNIT = 1000000000000000000;
    uint256 internal constant OUT_UNIT = 1000000;
    uint256 internal constant MAKER_PK = 0xA11CE1;
    address internal maker;
    address internal constant MAKER2 = address(0xA222);
    address internal constant SELLER = address(0x5E11);
    address internal constant ATTACKER = address(0xBAD1);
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
    MaliciousSolver internal malSolver;

    function setUp() public {
        vm.warp(1_700_000_000);
        maker = vm.addr(MAKER_PK);
        tokenIn = new MockERC20("Input Token", "TIN", 18);
        tokenOut = new MockERC20("Output Token", "TOUT", 6);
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
        malSolver = new MaliciousSolver(venue);

        verifier.setSettlementEngine(address(engine));
        escrow.setSettlementEngine(address(engine));

        venue.setRate(address(tokenIn), address(tokenOut), (2 * OUT_UNIT * 1e18) / IN_UNIT);
        tokenOut.mint(address(venue), 200_000 * OUT_UNIT);
        tokenIn.mint(maker, 20_000 * IN_UNIT);
        bondToken.mint(address(malSolver), 1000 * 10);

        vm.startPrank(address(malSolver));
        bondToken.approve(address(solverReg), 1000 * 2);
        solverReg.registerSolver(1000 * 2);
        vm.stopPrank();
    }

    function test_signedOrderDigestMustBindOutputToken() public {
        MockERC20 fakeToken = new MockERC20("Fake Trash", "TRASH", 18);
        fakeToken.mint(address(malSolver), 1_000_000 * OUT_UNIT);

        // Maker signs order expecting real tokenOut.
        OrderDigestVerifier.SignedOrder memory realOrd = OrderDigestVerifier.SignedOrder({
            maker: maker,
            recipient: maker,
            inputToken: address(tokenIn),
            outputToken: address(tokenOut),
            inputAmount: 100 * IN_UNIT,
            minOutputAmount: 150 * OUT_UNIT,
            nonce: 10,
            deadline: block.timestamp + 1 hours
        });
        bytes32 digest = verifier.computeOrderDigest(realOrd);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(MAKER_PK, digest);

        vm.prank(maker);
        tokenIn.approve(address(engine), 100 * IN_UNIT);

        // Malicious solver substitutes fakeToken as outputToken using the exact same maker signature!
        OrderDigestVerifier.SignedOrder memory spoofOrd = realOrd;
        spoofOrd.outputToken = address(fakeToken);
        malSolver.setMode(MaliciousSolver.Mode.SEND_FAKE_OUT, address(fakeToken));

        vm.prank(address(malSolver));
        vm.expectRevert();
        engine.fillSignedOrder(spoofOrd, v, r, s, "");
    }

    function test_solverCannotPocketUnspentMakerInput() public {
        // Venue offers 2 OUT_UNIT per 1 IN_UNIT; maker sets conservative floor of 100 OUT_UNIT for 100 IN_UNIT.
        OrderDigestVerifier.SignedOrder memory ord = OrderDigestVerifier.SignedOrder({
            maker: maker,
            recipient: maker,
            inputToken: address(tokenIn),
            outputToken: address(tokenOut),
            inputAmount: 100 * IN_UNIT,
            minOutputAmount: 100 * OUT_UNIT,
            nonce: 20,
            deadline: block.timestamp + 1 hours
        });
        bytes32 digest = verifier.computeOrderDigest(ord);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(MAKER_PK, digest);

        vm.prank(maker);
        tokenIn.approve(address(engine), 100 * IN_UNIT);

        // Malicious solver swaps only 55 IN_UNIT (producing 110 OUT_UNIT > floor) and keeps 45 IN_UNIT!
        malSolver.setMode(MaliciousSolver.Mode.KEEP_HALF_INPUT, address(0));
        vm.prank(address(malSolver));
        vm.expectRevert();
        engine.fillSignedOrder(ord, v, r, s, "");
    }

    function test_preExistingEngineBalanceCannotCountAsSwapOutput() public {
        // Engine already holds 500 OUT_UNIT of accrued protocol fees.
        tokenOut.mint(address(this), 500 * OUT_UNIT);
        tokenOut.approve(address(engine), 500 * OUT_UNIT);
        engine.depositPreFundedFeeBuffer(address(tokenOut), 500 * OUT_UNIT);

        OrderDigestVerifier.SignedOrder memory ord = OrderDigestVerifier.SignedOrder({
            maker: maker,
            recipient: maker,
            inputToken: address(tokenIn),
            outputToken: address(tokenOut),
            inputAmount: 100 * IN_UNIT,
            minOutputAmount: 180 * OUT_UNIT,
            nonce: 30,
            deadline: block.timestamp + 1 hours
        });
        bytes32 digest = verifier.computeOrderDigest(ord);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(MAKER_PK, digest);

        vm.prank(maker);
        tokenIn.approve(address(engine), 100 * IN_UNIT);

        // Malicious solver sends ZERO output and relies on pre-existing engine fee buffer to satisfy minOutputAmount!
        malSolver.setMode(MaliciousSolver.Mode.SEND_ZERO_OUT, address(0));
        vm.prank(address(malSolver));
        vm.expectRevert();
        engine.fillSignedOrder(ord, v, r, s, "");
    }

    function test_frontrunAuthorizationCannotLockSplitterPayment() public {
        FeeSplitterGateway.AuthSplitParams memory p = _signReceiveAuth(500 * IN_UNIT, keccak256("auth-nonce-1"));

        // Attacker tries to front-run the signature directly on tokenIn to trap funds in splitter: must revert!
        vm.prank(ATTACKER);
        vm.expectRevert();
        tokenIn.receiveWithAuthorization(p.buyer, address(splitter), p.amount, p.validAfter, p.validBefore, p.nonce, p.v, p.r, p.s);

        // Splitter settles atomically using receiveWithAuthorization; seller receives funds and zero tokens remain stuck.
        (uint256 sellerAmt, , ) = splitter.settleWithAuth(p);
        assertGt(sellerAmt, 450 * IN_UNIT, "seller paid");
        assertEq(tokenIn.balanceOf(address(splitter)), 0, "no tokens trapped in splitter");
    }

    function _signReceiveAuth(
        uint256 payAmt,
        bytes32 authNonce
    ) internal returns (FeeSplitterGateway.AuthSplitParams memory p) {
        uint256 validAfter = block.timestamp - 10;
        uint256 validBefore = block.timestamp + 1 hours;
        bytes32 structHash = keccak256(
            abi.encode(
                tokenIn.RECEIVE_WITH_AUTH_TYPEHASH(),
                maker,
                address(splitter),
                payAmt,
                validAfter,
                validBefore,
                authNonce
            )
        );
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", tokenIn.domainSeparator(), structHash));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(MAKER_PK, digest);
        p = FeeSplitterGateway.AuthSplitParams({
            token: address(tokenIn),
            buyer: maker,
            seller: SELLER,
            integrator: address(0),
            amount: payAmt,
            validAfter: validAfter,
            validBefore: validBefore,
            nonce: authNonce,
            v: v,
            r: r,
            s: s
        });
    }

    function test_executeBatchBlocksSelfCallPrivilegeEscalation() public {
        // Unprivileged attacker tries to call engine.updateFeeConfig(ATTACKER, 1000) via executeBatch self-call!
        IntentSettlementEngine.BatchCall[] memory calls = new IntentSettlementEngine.BatchCall[](1);
        calls[0] = IntentSettlementEngine.BatchCall({
            target: address(engine),
            data: abi.encodeWithSelector(IntentSettlementEngine.updateFeeConfig.selector, ATTACKER, 1_000)
        });

        vm.prank(ATTACKER);
        vm.expectRevert();
        engine.executeBatch(calls);
        assertEq(engine.feeRecipient(), TREASURY, "feeRecipient unchanged");
    }
}
