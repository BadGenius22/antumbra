// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MakerEscrowBook.sol";
import "./MockERC20.sol";
import "./OrderDigestVerifier.sol";
import "./SettlementAccessControl.sol";
import "./SettlementComplianceRegistry.sol";
import "./SettlementMathLib.sol";
import "./SettlementOutflowGuard.sol";
import "./SolverRegistryEscrow.sol";

interface ISolverCallback {
    function onSolveOrder(
        address inputToken,
        address outputToken,
        uint256 inputAmount,
        uint256 minOutputAmount,
        address settlementVault,
        bytes calldata solverData
    ) external;
}

contract IntentSettlementEngine {
    using SettlementMathLib for uint256;

    struct BatchCall {
        address target;
        bytes data;
    }

    SettlementAccessControl public immutable accessControl;
    SettlementComplianceRegistry public immutable compliance;
    SettlementOutflowGuard public immutable outflowGuard;
    SolverRegistryEscrow public immutable solverRegistry;
    OrderDigestVerifier public immutable orderVerifier;
    MakerEscrowBook public immutable escrowBook;

    address public feeRecipient;
    uint256 public protocolFeeBps;
    uint256 public totalOrdersFilled;

    mapping(address => bool) public allowedBatchTarget;
    mapping(address => uint256) public accruedEngineFees;

    event OrderFilled(
        bytes32 indexed digest,
        address indexed maker,
        address indexed solver,
        uint256 inputAmount,
        uint256 netOutput,
        uint256 fee
    );
    event FeeConfigUpdated(address indexed feeRecipient, uint256 protocolFeeBps);
    event BatchTargetUpdated(address indexed target, bool allowed);

    modifier onlyAdminOrSelf() {
        require(
            msg.sender == address(this) || accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_ADMIN"
        );
        _;
    }

    constructor(
        address accessControl_,
        address compliance_,
        address outflowGuard_,
        address solverRegistry_,
        address orderVerifier_,
        address escrowBook_,
        address feeRecipient_
    ) {
        accessControl = SettlementAccessControl(accessControl_);
        compliance = SettlementComplianceRegistry(compliance_);
        outflowGuard = SettlementOutflowGuard(outflowGuard_);
        solverRegistry = SolverRegistryEscrow(solverRegistry_);
        orderVerifier = OrderDigestVerifier(orderVerifier_);
        escrowBook = MakerEscrowBook(escrowBook_);
        feeRecipient = feeRecipient_;
        protocolFeeBps = 35;
    }

    function setAllowedBatchTarget(address target, bool allowed) external onlyAdminOrSelf {
        require(target != address(0) && target != address(this), "INVALID_TARGET");
        allowedBatchTarget[target] = allowed;
        emit BatchTargetUpdated(target, allowed);
    }

    function updateFeeConfig(address nextRecipient, uint256 nextFeeBps) external onlyAdminOrSelf {
        require(nextRecipient != address(0) && nextFeeBps <= 1_000, "INVALID_FEE");
        feeRecipient = nextRecipient;
        protocolFeeBps = nextFeeBps;
        emit FeeConfigUpdated(nextRecipient, nextFeeBps);
    }

    function depositPreFundedFeeBuffer(address token, uint256 amount) external {
        require(amount > 0, "ZERO_AMOUNT");
        require(MockERC20(token).transferFrom(msg.sender, address(this), amount), "PULL_FAIL");
        accruedEngineFees[token] += amount;
    }

    function claimEngineFees(address token) external returns (uint256 amt) {
        require(msg.sender == feeRecipient || accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_FEE_RECIP");
        amt = accruedEngineFees[token];
        accruedEngineFees[token] = 0;
        if (amt > 0) {
            require(MockERC20(token).transfer(feeRecipient, amt), "FEE_TRANSFER_FAIL");
        }
    }

    function fillSignedOrder(
        OrderDigestVerifier.SignedOrder calldata order,
        uint8 v,
        bytes32 r,
        bytes32 s,
        bytes calldata solverData
    ) external returns (uint256 netOutput) {
        require(!accessControl.paused(), "SETTLEMENT_PAUSED");
        require(solverRegistry.isActiveSolver(msg.sender), "INACTIVE_SOLVER");
        require(compliance.checkTransferActors(msg.sender, order.maker, order.recipient), "COMPLIANCE_BLOCKED");

        bytes32 digest = orderVerifier.verifyAndConsumeOrder(order, v, r, s);
        uint256 grossOut = _executeSolverLeg(order, solverData);
        netOutput = _settleOutputLeg(digest, order, grossOut);
    }

    function _executeSolverLeg(
        OrderDigestVerifier.SignedOrder calldata order,
        bytes calldata solverData
    ) internal returns (uint256 grossOut) {
        uint256 inputPulled = order.inputAmount;
        uint256 solverInputBefore = MockERC20(order.inputToken).balanceOf(msg.sender);
        uint256 engineOutBefore = MockERC20(order.outputToken).balanceOf(address(this));

        require(MockERC20(order.inputToken).transferFrom(order.maker, msg.sender, inputPulled), "INPUT_PULL_FAIL");
        ISolverCallback(msg.sender).onSolveOrder(
            order.inputToken,
            order.outputToken,
            inputPulled,
            order.minOutputAmount,
            address(this),
            solverData
        );

        uint256 solverInputAfter = MockERC20(order.inputToken).balanceOf(msg.sender);
        require(solverInputAfter <= solverInputBefore, "UNSPENT_INPUT_RETAINED");
        uint256 engineOutAfter = MockERC20(order.outputToken).balanceOf(address(this));
        require(engineOutAfter > engineOutBefore, "NO_SWAP_OUTPUT");
        grossOut = engineOutAfter - engineOutBefore;
        return grossOut;
    }

    function _settleOutputLeg(
        bytes32 digest,
        OrderDigestVerifier.SignedOrder calldata order,
        uint256 grossOut
    ) internal returns (uint256 netOutput) {
        uint256 fee = SettlementMathLib.bpsMulUp(grossOut, protocolFeeBps);
        netOutput = grossOut - fee;
        require(netOutput >= order.minOutputAmount, "SLIPPAGE_MIN_OUT");

        if (fee > 0) {
            accruedEngineFees[order.outputToken] += fee;
        }
        totalOrdersFilled += 1;
        require(MockERC20(order.outputToken).transfer(order.recipient, netOutput), "OUTPUT_TRANSFER_FAIL");
        emit OrderFilled(digest, order.maker, msg.sender, order.inputAmount, netOutput, fee);
    }

    function executeBatch(BatchCall[] calldata calls) external returns (bytes[] memory results) {
        require(!accessControl.paused(), "SETTLEMENT_PAUSED");
        results = new bytes[](calls.length);
        for (uint256 i = 0; i < calls.length; i++) {
            require(calls[i].target != address(0) && calls[i].target != address(this), "FORBIDDEN_SELF_CALL");
            require(allowedBatchTarget[calls[i].target], "TARGET_NOT_ALLOWLISTED");
            (bool ok, bytes memory ret) = calls[i].target.call(calls[i].data);
            require(ok, "BATCH_CALL_FAILED");
            results[i] = ret;
        }
    }
}
