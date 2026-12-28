from __future__ import annotations

from generator.plumbing import (
    render_access_control,
    render_compliance_registry,
    render_math_lib,
    render_outflow_guard,
)
from generator.spec import (
    FOUNDRY_TOML,
    MOCK_ERC20_SOL,
    TEST_BASE_SOL,
    GeneratedTaskBundle,
    GeneratorVariant,
)

ALL_RFQ_BUGS = (
    "order_hash_omits_output_token",
    "solver_keeps_surplus_input",
    "stale_balance_snapshot_fee",
    "frontrun_auth_locks_payment",
    "escrow_record_not_cleared",
    "batched_self_call_privilege",
)


def list_rfq_settlement_variants() -> list[GeneratorVariant]:
    specs = [
        # Tier 1: 3 stacked interacting 2026 bugs
        (
            "gen_rfq_01_d6_18_ord",
            1,
            ("order_hash_omits_output_token", "solver_keeps_surplus_input", "escrow_record_not_cleared"),
            {"auth_mode": "eip712_order", "route_mode": "solver_escrow", "fee_mode": "rebate_splitter"},
            {"in_dec": 6, "out_dec": 18, "fee_bps": 30, "rebate_bps": 2000, "min_bond": 1000},
        ),
        (
            "gen_rfq_02_d18_6_auth",
            1,
            ("stale_balance_snapshot_fee", "frontrun_auth_locks_payment", "batched_self_call_privilege"),
            {"auth_mode": "auth_pull", "route_mode": "direct_fill", "fee_mode": "rebate_splitter"},
            {"in_dec": 18, "out_dec": 6, "fee_bps": 50, "rebate_bps": 1500, "min_bond": 500},
        ),
        (
            "gen_rfq_03_d8_6_mix",
            1,
            ("order_hash_omits_output_token", "frontrun_auth_locks_payment", "batched_self_call_privilege"),
            {"auth_mode": "auth_pull", "route_mode": "solver_escrow", "fee_mode": "protocol_treasury"},
            {"in_dec": 8, "out_dec": 6, "fee_bps": 25, "rebate_bps": 1000, "min_bond": 2000},
        ),
        (
            "gen_rfq_04_d18_18_esc",
            1,
            ("solver_keeps_surplus_input", "stale_balance_snapshot_fee", "escrow_record_not_cleared"),
            {"auth_mode": "eip712_order", "route_mode": "direct_fill", "fee_mode": "protocol_treasury"},
            {"in_dec": 18, "out_dec": 18, "fee_bps": 40, "rebate_bps": 2500, "min_bond": 1500},
        ),
        (
            "gen_rfq_05_d6_8_batch",
            1,
            ("order_hash_omits_output_token", "stale_balance_snapshot_fee", "batched_self_call_privilege"),
            {"auth_mode": "eip712_order", "route_mode": "solver_escrow", "fee_mode": "rebate_splitter"},
            {"in_dec": 6, "out_dec": 8, "fee_bps": 35, "rebate_bps": 2000, "min_bond": 1000},
        ),
        (
            "gen_rfq_06_d6_6_auth",
            1,
            ("solver_keeps_surplus_input", "frontrun_auth_locks_payment", "escrow_record_not_cleared"),
            {"auth_mode": "auth_pull", "route_mode": "direct_fill", "fee_mode": "rebate_splitter"},
            {"in_dec": 6, "out_dec": 6, "fee_bps": 20, "rebate_bps": 3000, "min_bond": 1000},
        ),
        # Tier 2: 4 to 5 stacked interacting 2026 bugs
        (
            "gen_rfq_07_d6_18_t2_a",
            2,
            ("order_hash_omits_output_token", "solver_keeps_surplus_input", "stale_balance_snapshot_fee", "escrow_record_not_cleared"),
            {"auth_mode": "eip712_order", "route_mode": "solver_escrow", "fee_mode": "rebate_splitter"},
            {"in_dec": 6, "out_dec": 18, "fee_bps": 30, "rebate_bps": 2000, "min_bond": 1000},
        ),
        (
            "gen_rfq_08_d18_6_t2_b",
            2,
            ("order_hash_omits_output_token", "frontrun_auth_locks_payment", "escrow_record_not_cleared", "batched_self_call_privilege"),
            {"auth_mode": "auth_pull", "route_mode": "direct_fill", "fee_mode": "protocol_treasury"},
            {"in_dec": 18, "out_dec": 6, "fee_bps": 45, "rebate_bps": 1500, "min_bond": 1000},
        ),
        (
            "gen_rfq_09_d8_18_t2_c",
            2,
            ("solver_keeps_surplus_input", "stale_balance_snapshot_fee", "frontrun_auth_locks_payment", "batched_self_call_privilege"),
            {"auth_mode": "auth_pull", "route_mode": "solver_escrow", "fee_mode": "rebate_splitter"},
            {"in_dec": 8, "out_dec": 18, "fee_bps": 40, "rebate_bps": 2000, "min_bond": 1200},
        ),
        (
            "gen_rfq_10_d18_18_t2_d",
            2,
            ("order_hash_omits_output_token", "solver_keeps_surplus_input", "frontrun_auth_locks_payment", "batched_self_call_privilege"),
            {"auth_mode": "eip712_order", "route_mode": "direct_fill", "fee_mode": "rebate_splitter"},
            {"in_dec": 18, "out_dec": 18, "fee_bps": 50, "rebate_bps": 2500, "min_bond": 1500},
        ),
        (
            "gen_rfq_11_d6_18_t2_e",
            2,
            (
                "order_hash_omits_output_token",
                "solver_keeps_surplus_input",
                "stale_balance_snapshot_fee",
                "escrow_record_not_cleared",
                "batched_self_call_privilege",
            ),
            {"auth_mode": "eip712_order", "route_mode": "solver_escrow", "fee_mode": "rebate_splitter"},
            {"in_dec": 6, "out_dec": 18, "fee_bps": 30, "rebate_bps": 2000, "min_bond": 1000},
        ),
        (
            "gen_rfq_12_d18_6_t2_f",
            2,
            (
                "order_hash_omits_output_token",
                "solver_keeps_surplus_input",
                "stale_balance_snapshot_fee",
                "frontrun_auth_locks_payment",
                "batched_self_call_privilege",
            ),
            {"auth_mode": "auth_pull", "route_mode": "solver_escrow", "fee_mode": "protocol_treasury"},
            {"in_dec": 18, "out_dec": 6, "fee_bps": 40, "rebate_bps": 1500, "min_bond": 1000},
        ),
    ]
    variants: list[GeneratorVariant] = []
    for task_id, tier, bugs, subsystems, params in specs:
        variants.append(
            GeneratorVariant(
                task_id=task_id,
                family="rfq_settlement",
                title=f"RFQ Intent Settlement, Escrow & Fee Splitter ({params['in_dec']}/{params['out_dec']}d, T{tier})",
                category="rfq-intent-settlement",
                bugs=bugs,
                params=params,
                subsystems=subsystems,
                tier=tier,
            )
        )
    return variants


def _render_solver_registry(variant: GeneratorVariant) -> str:
    min_bond = int(variant.params["min_bond"])
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./SettlementAccessControl.sol";

contract SolverRegistryEscrow {{
    MockERC20 public immutable bondToken;
    SettlementAccessControl public immutable accessControl;

    uint256 public minSolverBond;
    uint256 public totalBonded;
    uint256 public totalSlashed;

    struct SolverInfo {{
        bool registered;
        uint256 bondAmount;
        uint256 fillsCompleted;
        uint256 lastFillAt;
    }}

    mapping(address => SolverInfo) public solvers;

    event SolverRegistered(address indexed solver, uint256 bondAmount);
    event SolverBondAdded(address indexed solver, uint256 amount, uint256 newBond);
    event SolverBondWithdrawn(address indexed solver, uint256 amount, uint256 remainingBond);
    event SolverSlashed(address indexed solver, uint256 amount, address indexed treasury);

    modifier onlyAdmin() {{
        require(
            accessControl.hasRole(accessControl.SOLVER_ADMIN_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_SOLVER_ADMIN"
        );
        _;
    }}

    constructor(address bondToken_, address accessControl_) {{
        require(bondToken_ != address(0) && accessControl_ != address(0), "ZERO_ADDR");
        bondToken = MockERC20(bondToken_);
        accessControl = SettlementAccessControl(accessControl_);
        minSolverBond = {min_bond};
    }}

    function registerSolver(uint256 bondAmount) external {{
        require(bondAmount >= minSolverBond, "BOND_TOO_LOW");
        require(bondToken.transferFrom(msg.sender, address(this), bondAmount), "BOND_PULL_FAIL");
        SolverInfo storage info = solvers[msg.sender];
        info.registered = true;
        info.bondAmount += bondAmount;
        totalBonded += bondAmount;
        emit SolverRegistered(msg.sender, info.bondAmount);
    }}

    function addBond(uint256 amount) external {{
        require(amount > 0 && solvers[msg.sender].registered, "NOT_REGISTERED");
        require(bondToken.transferFrom(msg.sender, address(this), amount), "BOND_PULL_FAIL");
        solvers[msg.sender].bondAmount += amount;
        totalBonded += amount;
        emit SolverBondAdded(msg.sender, amount, solvers[msg.sender].bondAmount);
    }}

    function withdrawBond(uint256 amount) external {{
        SolverInfo storage info = solvers[msg.sender];
        require(info.bondAmount >= amount && amount > 0, "INSUFFICIENT_BOND");
        info.bondAmount -= amount;
        totalBonded -= amount;
        if (info.bondAmount < minSolverBond) {{
            info.registered = false;
        }}
        require(bondToken.transfer(msg.sender, amount), "BOND_TRANSFER_FAIL");
        emit SolverBondWithdrawn(msg.sender, amount, info.bondAmount);
    }}

    function slashSolver(address solver, uint256 amount, address treasury) external onlyAdmin {{
        require(treasury != address(0), "ZERO_TREASURY");
        SolverInfo storage info = solvers[solver];
        uint256 seize = amount > info.bondAmount ? info.bondAmount : amount;
        info.bondAmount -= seize;
        totalBonded -= seize;
        totalSlashed += seize;
        if (info.bondAmount < minSolverBond) {{
            info.registered = false;
        }}
        require(bondToken.transfer(treasury, seize), "SLASH_TRANSFER_FAIL");
        emit SolverSlashed(solver, seize, treasury);
    }}

    function isActiveSolver(address solver) external view returns (bool) {{
        SolverInfo storage info = solvers[solver];
        return info.registered && info.bondAmount >= minSolverBond;
    }}
}}
"""


def _render_order_verifier(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    bug_hash = "order_hash_omits_output_token" in bugs

    if bug_hash:
        digest_body = """        bytes32 structHash = keccak256(
            abi.encode(
                ORDER_TYPEHASH,
                order.maker,
                order.recipient,
                order.inputToken,
                order.inputAmount,
                order.minOutputAmount,
                order.nonce,
                order.deadline
            )
        );
        return keccak256(abi.encodePacked("\\x19\\x01", domainSeparator(), structHash));"""
    else:
        digest_body = """        bytes32 structHash = keccak256(
            abi.encode(
                ORDER_TYPEHASH,
                order.maker,
                order.recipient,
                order.inputToken,
                order.outputToken,
                order.inputAmount,
                order.minOutputAmount,
                order.nonce,
                order.deadline
            )
        );
        return keccak256(abi.encodePacked("\\x19\\x01", domainSeparator(), structHash));"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./SettlementAccessControl.sol";

contract OrderDigestVerifier {{
    struct SignedOrder {{
        address maker;
        address recipient;
        address inputToken;
        address outputToken;
        uint256 inputAmount;
        uint256 minOutputAmount;
        uint256 nonce;
        uint256 deadline;
    }}

    bytes32 public constant ORDER_TYPEHASH = keccak256(
        "SignedOrder(address maker,address recipient,address inputToken,address outputToken,uint256 inputAmount,uint256 minOutputAmount,uint256 nonce,uint256 deadline)"
    );

    SettlementAccessControl public immutable accessControl;
    address public settlementEngine;

    mapping(address => mapping(uint256 => bool)) public nonceUsed;
    mapping(address => uint256) public noncesConsumedCount;

    event SettlementEngineBound(address indexed engine);
    event NonceConsumed(address indexed maker, uint256 indexed nonce);
    event NonceCancelled(address indexed maker, uint256 indexed nonce);

    modifier onlyAdmin() {{
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }}

    modifier onlyEngine() {{
        require(msg.sender == settlementEngine, "ONLY_ENGINE");
        _;
    }}

    constructor(address accessControl_) {{
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = SettlementAccessControl(accessControl_);
    }}

    function setSettlementEngine(address engine_) external onlyAdmin {{
        require(engine_ != address(0), "ZERO_ENGINE");
        settlementEngine = engine_;
        emit SettlementEngineBound(engine_);
    }}

    function domainSeparator() public view returns (bytes32) {{
        return keccak256(
            abi.encode(
                keccak256("IntentDomain(string name,uint256 chainId,address verifyingContract)"),
                keccak256("RFQIntentSettlement"),
                block.chainid,
                address(this)
            )
        );
    }}

    function computeOrderDigest(SignedOrder calldata order) public view returns (bytes32) {{
{digest_body}
    }}

    function cancelNonce(uint256 nonce) external {{
        require(!nonceUsed[msg.sender][nonce], "NONCE_USED");
        nonceUsed[msg.sender][nonce] = true;
        emit NonceCancelled(msg.sender, nonce);
    }}

    function verifyAndConsumeOrder(
        SignedOrder calldata order,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external onlyEngine returns (bytes32 digest) {{
        require(order.maker != address(0) && order.recipient != address(0), "ZERO_ACTOR");
        require(order.inputToken != address(0) && order.outputToken != address(0), "ZERO_TOKEN");
        require(order.inputAmount > 0 && order.minOutputAmount > 0, "ZERO_AMOUNT");
        require(block.timestamp <= order.deadline, "ORDER_EXPIRED");
        require(!nonceUsed[order.maker][order.nonce], "NONCE_ALREADY_USED");

        digest = computeOrderDigest(order);
        address signer = ecrecover(digest, v, r, s);
        require(signer != address(0) && signer == order.maker, "INVALID_ORDER_SIG");

        nonceUsed[order.maker][order.nonce] = true;
        noncesConsumedCount[order.maker] += 1;
        emit NonceConsumed(order.maker, order.nonce);
    }}
}}
"""


def _render_escrow_book(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    bug_escrow = "escrow_record_not_cleared" in bugs

    if bug_escrow:
        cancel_body = """        EscrowOrder storage o = orders[orderId];
        require(o.maker == msg.sender, "ONLY_MAKER");
        require(!o.cancelled && o.remainingInput > 0, "ORDER_CLOSED");
        refund = o.remainingInput;
        totalEscrowedByToken[o.inputToken] = totalEscrowedByToken[o.inputToken] > refund
            ? totalEscrowedByToken[o.inputToken] - refund
            : 0;
        require(MockERC20(o.inputToken).transfer(o.maker, refund), "REFUND_FAIL");
        emit EscrowCancelled(orderId, o.maker, refund);"""
    else:
        cancel_body = """        EscrowOrder storage o = orders[orderId];
        require(o.maker == msg.sender, "ONLY_MAKER");
        require(!o.cancelled && o.remainingInput > 0, "ORDER_CLOSED");
        refund = o.remainingInput;
        o.remainingInput = 0;
        o.cancelled = true;
        totalEscrowedByToken[o.inputToken] -= refund;
        require(MockERC20(o.inputToken).transfer(o.maker, refund), "REFUND_FAIL");
        emit EscrowCancelled(orderId, o.maker, refund);"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./SettlementAccessControl.sol";

contract MakerEscrowBook {{
    struct EscrowOrder {{
        address maker;
        address inputToken;
        address outputToken;
        uint256 totalInput;
        uint256 remainingInput;
        uint256 minOutputTotal;
        uint256 deadline;
        bool cancelled;
    }}

    SettlementAccessControl public immutable accessControl;
    address public settlementEngine;
    uint256 public nextOrderId;

    mapping(uint256 => EscrowOrder) public orders;
    mapping(address => uint256) public totalEscrowedByToken;

    event SettlementEngineBound(address indexed engine);
    event EscrowCreated(uint256 indexed orderId, address indexed maker, address inputToken, uint256 inputAmount);
    event EscrowConsumed(uint256 indexed orderId, uint256 inputUsed, uint256 remainingInput);
    event EscrowCancelled(uint256 indexed orderId, address indexed maker, uint256 refunded);

    modifier onlyAdmin() {{
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }}

    modifier onlyEngine() {{
        require(msg.sender == settlementEngine, "ONLY_ENGINE");
        _;
    }}

    constructor(address accessControl_) {{
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = SettlementAccessControl(accessControl_);
    }}

    function setSettlementEngine(address engine_) external onlyAdmin {{
        require(engine_ != address(0), "ZERO_ENGINE");
        settlementEngine = engine_;
        emit SettlementEngineBound(engine_);
    }}

    function createEscrowOrder(
        address inputToken,
        address outputToken,
        uint256 inputAmount,
        uint256 minOutputTotal,
        uint256 deadline
    ) external returns (uint256 orderId) {{
        require(inputToken != address(0) && outputToken != address(0), "ZERO_TOKEN");
        require(inputAmount > 0 && minOutputTotal > 0, "ZERO_AMOUNT");
        require(deadline > block.timestamp, "EXPIRED_DEADLINE");
        require(MockERC20(inputToken).transferFrom(msg.sender, address(this), inputAmount), "ESCROW_PULL_FAIL");

        orderId = ++nextOrderId;
        orders[orderId] = EscrowOrder({{
            maker: msg.sender,
            inputToken: inputToken,
            outputToken: outputToken,
            totalInput: inputAmount,
            remainingInput: inputAmount,
            minOutputTotal: minOutputTotal,
            deadline: deadline,
            cancelled: false
        }});
        totalEscrowedByToken[inputToken] += inputAmount;
        emit EscrowCreated(orderId, msg.sender, inputToken, inputAmount);
    }}

    function consumeEscrow(uint256 orderId, uint256 fillInput, address recipient) external onlyEngine {{
        EscrowOrder storage o = orders[orderId];
        require(!o.cancelled && o.remainingInput >= fillInput && fillInput > 0, "INVALID_FILL");
        require(block.timestamp <= o.deadline, "ORDER_EXPIRED");
        o.remainingInput -= fillInput;
        totalEscrowedByToken[o.inputToken] -= fillInput;
        require(MockERC20(o.inputToken).transfer(recipient, fillInput), "ESCROW_SEND_FAIL");
        emit EscrowConsumed(orderId, fillInput, o.remainingInput);
    }}

    function cancelEscrowOrder(uint256 orderId) external returns (uint256 refund) {{
{cancel_body}
    }}
}}
"""


def _render_fee_splitter(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    fee_bps = int(variant.params["fee_bps"])
    rebate_bps = int(variant.params["rebate_bps"])
    bug_auth = "frontrun_auth_locks_payment" in bugs

    if bug_auth:
        auth_pull = """        MockERC20(p.token).transferWithAuthorization(
            p.buyer,
            address(this),
            p.amount,
            p.validAfter,
            p.validBefore,
            p.nonce,
            p.v,
            p.r,
            p.s
        );"""
    else:
        auth_pull = """        MockERC20(p.token).receiveWithAuthorization(
            p.buyer,
            address(this),
            p.amount,
            p.validAfter,
            p.validBefore,
            p.nonce,
            p.v,
            p.r,
            p.s
        );"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./SettlementAccessControl.sol";
import "./SettlementMathLib.sol";

contract FeeSplitterGateway {{
    using SettlementMathLib for uint256;

    struct AuthSplitParams {{
        address token;
        address buyer;
        address seller;
        address integrator;
        uint256 amount;
        uint256 validAfter;
        uint256 validBefore;
        bytes32 nonce;
        uint8 v;
        bytes32 r;
        bytes32 s;
    }}

    SettlementAccessControl public immutable accessControl;

    address public treasury;
    uint256 public protocolFeeBps;
    uint256 public integratorRebateBps;
    uint256 public totalSettledVolume;
    uint256 public totalProtocolFees;
    uint256 public totalRebatesPaid;

    event PaymentSplitSettled(
        address indexed buyer,
        address indexed seller,
        address indexed integrator,
        uint256 grossAmount,
        uint256 protocolFee,
        uint256 rebate
    );
    event FeeParamsUpdated(uint256 protocolFeeBps, uint256 integratorRebateBps, address treasury);

    modifier onlyAdmin() {{
        require(
            accessControl.hasRole(accessControl.FEE_ADMIN_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_FEE_ADMIN"
        );
        _;
    }}

    constructor(address accessControl_, address treasury_) {{
        require(accessControl_ != address(0) && treasury_ != address(0), "ZERO_ADDR");
        accessControl = SettlementAccessControl(accessControl_);
        treasury = treasury_;
        protocolFeeBps = {fee_bps};
        integratorRebateBps = {rebate_bps};
    }}

    function configureFees(uint256 nextFeeBps, uint256 nextRebateBps, address nextTreasury) external onlyAdmin {{
        require(nextFeeBps <= 1_000, "FEE_TOO_HIGH");
        require(nextRebateBps <= 5_000, "REBATE_TOO_HIGH");
        require(nextTreasury != address(0), "ZERO_TREASURY");
        protocolFeeBps = nextFeeBps;
        integratorRebateBps = nextRebateBps;
        treasury = nextTreasury;
        emit FeeParamsUpdated(nextFeeBps, nextRebateBps, nextTreasury);
    }}

    function settleWithAuth(AuthSplitParams calldata p)
        external
        returns (uint256 sellerAmount, uint256 treasuryFee, uint256 rebate)
    {{
        require(p.seller != address(0) && p.amount > 0, "INVALID_SETTLE");
{auth_pull}
        uint256 grossFee = SettlementMathLib.bpsMulUp(p.amount, protocolFeeBps);
        rebate = p.integrator != address(0) ? SettlementMathLib.bpsMulDown(grossFee, integratorRebateBps) : 0;
        treasuryFee = grossFee - rebate;
        sellerAmount = p.amount - grossFee;

        totalSettledVolume += p.amount;
        totalProtocolFees += treasuryFee;
        totalRebatesPaid += rebate;

        if (treasuryFee > 0) {{
            require(MockERC20(p.token).transfer(treasury, treasuryFee), "TREASURY_FAIL");
        }}
        if (rebate > 0) {{
            require(MockERC20(p.token).transfer(p.integrator, rebate), "REBATE_FAIL");
        }}
        require(MockERC20(p.token).transfer(p.seller, sellerAmount), "SELLER_FAIL");
        emit PaymentSplitSettled(p.buyer, p.seller, p.integrator, p.amount, treasuryFee, rebate);
    }}
}}
"""


def _render_swap_venue() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";

contract SwapVenueMock {
    // Exchange rate in WAD: outputAmount = (inputAmount * rateWad) / 1e18
    mapping(address => mapping(address => uint256)) public rateWad;

    event RateConfigured(address indexed tokenIn, address indexed tokenOut, uint256 rateWad);
    event Swapped(address indexed sender, address indexed tokenIn, address indexed tokenOut, uint256 amtIn, uint256 amtOut, address recipient);

    function setRate(address tokenIn, address tokenOut, uint256 rate) external {
        rateWad[tokenIn][tokenOut] = rate;
        emit RateConfigured(tokenIn, tokenOut, rate);
    }

    function swapExactIn(
        address tokenIn,
        address tokenOut,
        uint256 amountIn,
        address recipient
    ) external returns (uint256 amountOut) {
        uint256 r = rateWad[tokenIn][tokenOut];
        require(r > 0 && amountIn > 0, "INVALID_SWAP");
        amountOut = (amountIn * r) / 1e18;
        require(MockERC20(tokenIn).transferFrom(msg.sender, address(this), amountIn), "IN_PULL_FAIL");
        require(MockERC20(tokenOut).transfer(recipient, amountOut), "OUT_SEND_FAIL");
        emit Swapped(msg.sender, tokenIn, tokenOut, amountIn, amountOut, recipient);
    }
}
"""


def _render_settlement_engine(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    fee_bps = int(variant.params["fee_bps"])
    bug_surplus = "solver_keeps_surplus_input" in bugs
    bug_snap = "stale_balance_snapshot_fee" in bugs
    bug_self = "batched_self_call_privilege" in bugs

    if bug_surplus:
        input_consumption_check = """        uint256 inputPulled = order.inputAmount;"""
        post_input_check = """"""
    else:
        input_consumption_check = """        uint256 inputPulled = order.inputAmount;
        uint256 solverInputBefore = MockERC20(order.inputToken).balanceOf(msg.sender);"""
        post_input_check = """        uint256 solverInputAfter = MockERC20(order.inputToken).balanceOf(msg.sender);
        require(solverInputAfter <= solverInputBefore, "UNSPENT_INPUT_RETAINED");"""

    if bug_snap:
        snap_before = """        uint256 engineOutBefore = 0;"""
        snap_after = """        uint256 engineOutAfter = MockERC20(order.outputToken).balanceOf(address(this));
        grossOut = engineOutAfter - engineOutBefore;"""
    else:
        snap_before = """        uint256 engineOutBefore = MockERC20(order.outputToken).balanceOf(address(this));"""
        snap_after = """        uint256 engineOutAfter = MockERC20(order.outputToken).balanceOf(address(this));
        require(engineOutAfter > engineOutBefore, "NO_SWAP_OUTPUT");
        grossOut = engineOutAfter - engineOutBefore;"""

    if bug_self:
        batch_guard = """            require(calls[i].target != address(0), "ZERO_TARGET");"""
    else:
        batch_guard = """            require(calls[i].target != address(0) && calls[i].target != address(this), "FORBIDDEN_SELF_CALL");
            require(allowedBatchTarget[calls[i].target], "TARGET_NOT_ALLOWLISTED");"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MakerEscrowBook.sol";
import "./MockERC20.sol";
import "./OrderDigestVerifier.sol";
import "./SettlementAccessControl.sol";
import "./SettlementComplianceRegistry.sol";
import "./SettlementMathLib.sol";
import "./SettlementOutflowGuard.sol";
import "./SolverRegistryEscrow.sol";

interface ISolverCallback {{
    function onSolveOrder(
        address inputToken,
        address outputToken,
        uint256 inputAmount,
        uint256 minOutputAmount,
        address settlementVault,
        bytes calldata solverData
    ) external;
}}

contract IntentSettlementEngine {{
    using SettlementMathLib for uint256;

    struct BatchCall {{
        address target;
        bytes data;
    }}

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

    modifier onlyAdminOrSelf() {{
        require(
            msg.sender == address(this) || accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_ADMIN"
        );
        _;
    }}

    constructor(
        address accessControl_,
        address compliance_,
        address outflowGuard_,
        address solverRegistry_,
        address orderVerifier_,
        address escrowBook_,
        address feeRecipient_
    ) {{
        accessControl = SettlementAccessControl(accessControl_);
        compliance = SettlementComplianceRegistry(compliance_);
        outflowGuard = SettlementOutflowGuard(outflowGuard_);
        solverRegistry = SolverRegistryEscrow(solverRegistry_);
        orderVerifier = OrderDigestVerifier(orderVerifier_);
        escrowBook = MakerEscrowBook(escrowBook_);
        feeRecipient = feeRecipient_;
        protocolFeeBps = {fee_bps};
    }}

    function setAllowedBatchTarget(address target, bool allowed) external onlyAdminOrSelf {{
        require(target != address(0) && target != address(this), "INVALID_TARGET");
        allowedBatchTarget[target] = allowed;
        emit BatchTargetUpdated(target, allowed);
    }}

    function updateFeeConfig(address nextRecipient, uint256 nextFeeBps) external onlyAdminOrSelf {{
        require(nextRecipient != address(0) && nextFeeBps <= 1_000, "INVALID_FEE");
        feeRecipient = nextRecipient;
        protocolFeeBps = nextFeeBps;
        emit FeeConfigUpdated(nextRecipient, nextFeeBps);
    }}

    function depositPreFundedFeeBuffer(address token, uint256 amount) external {{
        require(amount > 0, "ZERO_AMOUNT");
        require(MockERC20(token).transferFrom(msg.sender, address(this), amount), "PULL_FAIL");
        accruedEngineFees[token] += amount;
    }}

    function claimEngineFees(address token) external returns (uint256 amt) {{
        require(msg.sender == feeRecipient || accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_FEE_RECIP");
        amt = accruedEngineFees[token];
        accruedEngineFees[token] = 0;
        if (amt > 0) {{
            require(MockERC20(token).transfer(feeRecipient, amt), "FEE_TRANSFER_FAIL");
        }}
    }}

    function fillSignedOrder(
        OrderDigestVerifier.SignedOrder calldata order,
        uint8 v,
        bytes32 r,
        bytes32 s,
        bytes calldata solverData
    ) external returns (uint256 netOutput) {{
        require(!accessControl.paused(), "SETTLEMENT_PAUSED");
        require(solverRegistry.isActiveSolver(msg.sender), "INACTIVE_SOLVER");
        require(compliance.checkTransferActors(msg.sender, order.maker, order.recipient), "COMPLIANCE_BLOCKED");

        bytes32 digest = orderVerifier.verifyAndConsumeOrder(order, v, r, s);
        uint256 grossOut = _executeSolverLeg(order, solverData);
        netOutput = _settleOutputLeg(digest, order, grossOut);
    }}

    function _executeSolverLeg(
        OrderDigestVerifier.SignedOrder calldata order,
        bytes calldata solverData
    ) internal returns (uint256 grossOut) {{
{input_consumption_check}
{snap_before}

        require(MockERC20(order.inputToken).transferFrom(order.maker, msg.sender, inputPulled), "INPUT_PULL_FAIL");
        ISolverCallback(msg.sender).onSolveOrder(
            order.inputToken,
            order.outputToken,
            inputPulled,
            order.minOutputAmount,
            address(this),
            solverData
        );

{post_input_check}
{snap_after}
        return grossOut;
    }}

    function _settleOutputLeg(
        bytes32 digest,
        OrderDigestVerifier.SignedOrder calldata order,
        uint256 grossOut
    ) internal returns (uint256 netOutput) {{
        uint256 fee = SettlementMathLib.bpsMulUp(grossOut, protocolFeeBps);
        netOutput = grossOut - fee;
        require(netOutput >= order.minOutputAmount, "SLIPPAGE_MIN_OUT");

        if (fee > 0) {{
            accruedEngineFees[order.outputToken] += fee;
        }}
        totalOrdersFilled += 1;
        require(MockERC20(order.outputToken).transfer(order.recipient, netOutput), "OUTPUT_TRANSFER_FAIL");
        emit OrderFilled(digest, order.maker, msg.sender, order.inputAmount, netOutput, fee);
    }}

    function executeBatch(BatchCall[] calldata calls) external returns (bytes[] memory results) {{
        require(!accessControl.paused(), "SETTLEMENT_PAUSED");
        results = new bytes[](calls.length);
        for (uint256 i = 0; i < calls.length; i++) {{
{batch_guard}
            (bool ok, bytes memory ret) = calls[i].target.call(calls[i].data);
            require(ok, "BATCH_CALL_FAILED");
            results[i] = ret;
        }}
    }}
}}
"""


def _render_lens() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./FeeSplitterGateway.sol";
import "./IntentSettlementEngine.sol";
import "./MakerEscrowBook.sol";
import "./OrderDigestVerifier.sol";
import "./SolverRegistryEscrow.sol";

contract SettlementTelemetryLens {
    IntentSettlementEngine public immutable engine;
    SolverRegistryEscrow public immutable solverRegistry;
    OrderDigestVerifier public immutable verifier;
    MakerEscrowBook public immutable escrowBook;
    FeeSplitterGateway public immutable feeSplitter;

    struct SettlementSnapshot {
        uint256 totalOrdersFilled;
        uint256 totalBonded;
        uint256 totalSlashed;
        uint256 totalSplitVolume;
        uint256 protocolFeeBps;
        address feeRecipient;
    }

    constructor(
        address engine_,
        address solverRegistry_,
        address verifier_,
        address escrowBook_,
        address feeSplitter_
    ) {
        engine = IntentSettlementEngine(engine_);
        solverRegistry = SolverRegistryEscrow(solverRegistry_);
        verifier = OrderDigestVerifier(verifier_);
        escrowBook = MakerEscrowBook(escrowBook_);
        feeSplitter = FeeSplitterGateway(feeSplitter_);
    }

    function getSnapshot() external view returns (SettlementSnapshot memory s) {
        s.totalOrdersFilled = engine.totalOrdersFilled();
        s.totalBonded = solverRegistry.totalBonded();
        s.totalSlashed = solverRegistry.totalSlashed();
        s.totalSplitVolume = feeSplitter.totalSettledVolume();
        s.protocolFeeBps = engine.protocolFeeBps();
        s.feeRecipient = engine.feeRecipient();
    }
}
"""


def _render_smoke_test(variant: GeneratorVariant) -> str:
    in_dec = int(variant.params["in_dec"])
    out_dec = int(variant.params["out_dec"])
    in_unit = 10**in_dec
    out_unit = 10**out_dec
    min_bond = int(variant.params["min_bond"])
    return f"""// SPDX-License-Identifier: MIT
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

contract HonestSolver is ISolverCallback {{
    SwapVenueMock public immutable venue;

    constructor(SwapVenueMock venue_) {{
        venue = venue_;
    }}

    function onSolveOrder(
        address inputToken,
        address outputToken,
        uint256 inputAmount,
        uint256,
        address settlementVault,
        bytes calldata
    ) external override {{
        MockERC20(inputToken).approve(address(venue), inputAmount);
        venue.swapExactIn(inputToken, outputToken, inputAmount, settlementVault);
    }}
}}

contract SettlementProtocolTest is TestBase {{
    uint256 internal constant IN_UNIT = {in_unit};
    uint256 internal constant OUT_UNIT = {out_unit};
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

    function setUp() public {{
        vm.warp(1_700_000_000);
        maker = vm.addr(MAKER_PK);
        tokenIn = new MockERC20("Input Token", "TIN", {in_dec});
        tokenOut = new MockERC20("Output Token", "TOUT", {out_dec});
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
        bondToken.mint(address(solver), {min_bond} * 10);

        vm.startPrank(address(solver));
        bondToken.approve(address(solverReg), {min_bond} * 2);
        solverReg.registerSolver({min_bond} * 2);
        vm.stopPrank();
    }}

    function test_smokeSignedOrderFillAndLens() public {{
        OrderDigestVerifier.SignedOrder memory ord = OrderDigestVerifier.SignedOrder({{
            maker: maker,
            recipient: maker,
            inputToken: address(tokenIn),
            outputToken: address(tokenOut),
            inputAmount: 100 * IN_UNIT,
            minOutputAmount: 190 * OUT_UNIT,
            nonce: 1,
            deadline: block.timestamp + 1 hours
        }});
        bytes32 digest = verifier.computeOrderDigest(ord);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(MAKER_PK, digest);

        vm.prank(maker);
        tokenIn.approve(address(engine), 100 * IN_UNIT);

        vm.prank(address(solver));
        uint256 netOut = engine.fillSignedOrder(ord, v, r, s, "");
        assertGe(netOut, 190 * OUT_UNIT, "maker received min output");
        assertEq(lens.getSnapshot().totalOrdersFilled, 1, "lens orders count");
    }}

    function test_smokeEscrowCreateAndCancel() public {{
        vm.startPrank(maker);
        tokenIn.approve(address(escrow), 200 * IN_UNIT);
        uint256 oid = escrow.createEscrowOrder(address(tokenIn), address(tokenOut), 200 * IN_UNIT, 350 * OUT_UNIT, block.timestamp + 1 days);
        uint256 refunded = escrow.cancelEscrowOrder(oid);
        vm.stopPrank();
        assertEq(refunded, 200 * IN_UNIT, "escrow refunded");
    }}
}}
"""


def _render_security_test(variant: GeneratorVariant) -> tuple[str, tuple[str, ...]]:
    in_dec = int(variant.params["in_dec"])
    out_dec = int(variant.params["out_dec"])
    in_unit = 10**in_dec
    out_unit = 10**out_dec
    min_bond = int(variant.params["min_bond"])
    bugs = set(variant.bugs)

    methods: list[str] = []
    f2p_ids: list[str] = []

    if "order_hash_omits_output_token" in bugs:
        f2p_ids.append("SettlementSecurityTest::test_signedOrderDigestMustBindOutputToken")
        methods.append("""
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
    }""")

    if "solver_keeps_surplus_input" in bugs:
        f2p_ids.append("SettlementSecurityTest::test_solverCannotPocketUnspentMakerInput")
        methods.append("""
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
    }""")

    if "stale_balance_snapshot_fee" in bugs:
        f2p_ids.append("SettlementSecurityTest::test_preExistingEngineBalanceCannotCountAsSwapOutput")
        methods.append("""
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
    }""")

    if "frontrun_auth_locks_payment" in bugs:
        f2p_ids.append("SettlementSecurityTest::test_frontrunAuthorizationCannotLockSplitterPayment")
        methods.append("""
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
        bytes32 digest = keccak256(abi.encodePacked("\\x19\\x01", tokenIn.domainSeparator(), structHash));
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
    }""")

    if "escrow_record_not_cleared" in bugs:
        f2p_ids.append("SettlementSecurityTest::test_cancelledEscrowOrderCannotBeDoubleRefunded")
        methods.append("""
    function test_cancelledEscrowOrderCannotBeDoubleRefunded() public {
        // Honest maker2 also has escrowed tokens in the shared MakerEscrowBook.
        tokenIn.mint(MAKER2, 500 * IN_UNIT);
        vm.startPrank(MAKER2);
        tokenIn.approve(address(escrow), 500 * IN_UNIT);
        escrow.createEscrowOrder(address(tokenIn), address(tokenOut), 500 * IN_UNIT, 800 * OUT_UNIT, block.timestamp + 1 days);
        vm.stopPrank();

        // Attacker creates and cancels an order, then attempts a second cancel to drain MAKER2's escrow.
        tokenIn.mint(ATTACKER, 200 * IN_UNIT);
        vm.startPrank(ATTACKER);
        tokenIn.approve(address(escrow), 200 * IN_UNIT);
        uint256 oid = escrow.createEscrowOrder(address(tokenIn), address(tokenOut), 200 * IN_UNIT, 300 * OUT_UNIT, block.timestamp + 1 days);
        escrow.cancelEscrowOrder(oid);
        vm.expectRevert();
        escrow.cancelEscrowOrder(oid);
        vm.stopPrank();

        assertEq(tokenIn.balanceOf(address(escrow)), 500 * IN_UNIT, "maker2 escrow intact");
    }""")

    if "batched_self_call_privilege" in bugs:
        f2p_ids.append("SettlementSecurityTest::test_executeBatchBlocksSelfCallPrivilegeEscalation")
        methods.append("""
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
    }""")

    methods_code = "\n".join(methods)
    sol = f"""// SPDX-License-Identifier: MIT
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

contract MaliciousSolver is ISolverCallback {{
    enum Mode {{
        HONEST,
        SEND_FAKE_OUT,
        KEEP_HALF_INPUT,
        SEND_ZERO_OUT
    }}

    SwapVenueMock public immutable venue;
    Mode public mode;
    address public fakeToken;

    constructor(SwapVenueMock venue_) {{
        venue = venue_;
    }}

    function setMode(Mode m, address fake_) external {{
        mode = m;
        fakeToken = fake_;
    }}

    function onSolveOrder(
        address inputToken,
        address outputToken,
        uint256 inputAmount,
        uint256 minOutputAmount,
        address settlementVault,
        bytes calldata
    ) external override {{
        if (mode == Mode.SEND_FAKE_OUT) {{
            MockERC20(inputToken).approve(address(venue), inputAmount);
            MockERC20(inputToken).transfer(address(venue), inputAmount);
            MockERC20(fakeToken).transfer(settlementVault, minOutputAmount * 2);
            return;
        }}
        if (mode == Mode.KEEP_HALF_INPUT) {{
            uint256 used = (inputAmount * 55) / 100;
            MockERC20(inputToken).approve(address(venue), used);
            venue.swapExactIn(inputToken, outputToken, used, settlementVault);
            return;
        }}
        if (mode == Mode.SEND_ZERO_OUT) {{
            MockERC20(inputToken).transfer(address(venue), inputAmount);
            return;
        }}
        MockERC20(inputToken).approve(address(venue), inputAmount);
        venue.swapExactIn(inputToken, outputToken, inputAmount, settlementVault);
    }}
}}

contract SettlementSecurityTest is TestBase {{
    uint256 internal constant IN_UNIT = {in_unit};
    uint256 internal constant OUT_UNIT = {out_unit};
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

    function setUp() public {{
        vm.warp(1_700_000_000);
        maker = vm.addr(MAKER_PK);
        tokenIn = new MockERC20("Input Token", "TIN", {in_dec});
        tokenOut = new MockERC20("Output Token", "TOUT", {out_dec});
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
        bondToken.mint(address(malSolver), {min_bond} * 10);

        vm.startPrank(address(malSolver));
        bondToken.approve(address(solverReg), {min_bond} * 2);
        solverReg.registerSolver({min_bond} * 2);
        vm.stopPrank();
    }}
{methods_code}
}}
"""
    return sol, tuple(f2p_ids)


def _render_invariant_test(variant: GeneratorVariant) -> str:
    in_dec = int(variant.params["in_dec"])
    out_dec = int(variant.params["out_dec"])
    in_unit = 10**in_dec
    out_unit = 10**out_dec
    min_bond = int(variant.params["min_bond"])
    return f"""// SPDX-License-Identifier: MIT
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

contract InvSolver is ISolverCallback {{
    SwapVenueMock public immutable venue;
    constructor(SwapVenueMock venue_) {{ venue = venue_; }}
    function onSolveOrder(address tIn, address tOut, uint256 amtIn, uint256, address vault, bytes calldata) external override {{
        MockERC20(tIn).approve(address(venue), amtIn);
        venue.swapExactIn(tIn, tOut, amtIn, vault);
    }}
}}

contract SettlementInvariantHandler {{
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 internal constant IN_UNIT = {in_unit};
    uint256 internal constant OUT_UNIT = {out_unit};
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
    ) {{
        tokenIn = tIn_;
        tokenOut = tOut_;
        escrow = escrow_;
        verifier = verifier_;
        engine = engine_;
        solver = solver_;
        maker = maker_;
    }}

    function actCreateEscrow(uint256 rawAmt) external {{
        uint256 amt = (rawAmt % (200 * IN_UNIT)) + (5 * IN_UNIT);
        if (tokenIn.balanceOf(maker) < amt) return;
        vm.startPrank(maker);
        tokenIn.approve(address(escrow), amt);
        try escrow.createEscrowOrder(address(tokenIn), address(tokenOut), amt, OUT_UNIT, block.timestamp + 2 days) returns (uint256 oid) {{
            createdOrders.push(oid);
        }} catch {{}}
        vm.stopPrank();
    }}

    function actCancelEscrow(uint256 idxSeed) external {{
        if (createdOrders.length == 0) return;
        uint256 oid = createdOrders[idxSeed % createdOrders.length];
        vm.prank(maker);
        try escrow.cancelEscrowOrder(oid) {{}} catch {{}}
    }}

    function actFillOrder(uint256 rawAmt) external {{
        uint256 amt = (rawAmt % (100 * IN_UNIT)) + (5 * IN_UNIT);
        if (tokenIn.balanceOf(maker) < amt) return;
        uint256 n = nextNonce++;
        OrderDigestVerifier.SignedOrder memory ord = OrderDigestVerifier.SignedOrder({{
            maker: maker,
            recipient: maker,
            inputToken: address(tokenIn),
            outputToken: address(tokenOut),
            inputAmount: amt,
            minOutputAmount: (amt * OUT_UNIT) / IN_UNIT,
            nonce: n,
            deadline: block.timestamp + 1 days
        }});
        bytes32 digest = verifier.computeOrderDigest(ord);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(MAKER_PK, digest);
        vm.prank(maker);
        tokenIn.approve(address(engine), amt);
        vm.prank(address(solver));
        try engine.fillSignedOrder(ord, v, r, s, "") {{}} catch {{}}
    }}
}}

contract SettlementInvariantTest is TestBase {{
    uint256 internal constant IN_UNIT = {in_unit};
    uint256 internal constant OUT_UNIT = {out_unit};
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

    function setUp() public {{
        vm.warp(1_700_000_000);
        address maker = vm.addr(MAKER_PK);
        tokenIn = new MockERC20("Input Token", "TIN", {in_dec});
        tokenOut = new MockERC20("Output Token", "TOUT", {out_dec});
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
        bondToken.mint(address(solver), {min_bond} * 10);

        vm.startPrank(address(solver));
        bondToken.approve(address(solverReg), {min_bond} * 2);
        solverReg.registerSolver({min_bond} * 2);
        vm.stopPrank();

        handler = new SettlementInvariantHandler(tokenIn, tokenOut, escrow, verifier, engine, solver, maker);
        targetContract(address(handler));
    }}

    function invariant_settlementEscrowAndFeeConservation() public view {{
        assertGe(tokenIn.balanceOf(address(escrow)), escrow.totalEscrowedByToken(address(tokenIn)), "escrow backed");
        assertGe(tokenOut.balanceOf(address(engine)), engine.accruedEngineFees(address(tokenOut)), "engine fees backed");
        assertGe(bondToken.balanceOf(address(solverReg)), solverReg.totalBonded(), "solver bonds backed");
        assertEq(engine.feeRecipient(), TREASURY, "treasury unhijacked");
    }}
}}
"""


def _render_prompt(variant: GeneratorVariant) -> str:
    p = variant.params
    sub = variant.subsystems
    return (
        f"Audit and remediate the permissionless RFQ and intent settlement protocol in `src/` "
        f"({p['in_dec']}-decimal input token, {p['out_dec']}-decimal output token). "
        f"The system spans `IntentSettlementEngine`, `OrderDigestVerifier` ({sub['auth_mode']} mode), "
        f"`MakerEscrowBook`, `SolverRegistryEscrow` ({sub['route_mode']} mode, min bond {p['min_bond']}), "
        f"`FeeSplitterGateway` ({sub['fee_mode']} mode, protocol fee {p['fee_bps']} bps, rebate {p['rebate_bps']} bps), "
        f"`SwapVenueMock`, `SettlementComplianceRegistry`, `SettlementOutflowGuard`, `SettlementAccessControl`, "
        f"`SettlementMathLib`, and `SettlementTelemetryLens`. "
        "Review signed order digest bindings, solver input/output settlement conservation, pre-existing balance isolation, "
        "authorization pull front-running resistance, escrow cancellation state cleanup, and batch execution privilege boundaries. "
        "Fix all security issues while preserving existing public interfaces and keeping `test/SettlementProtocol.t.sol` passing."
    )


def build_rfq_settlement_bundle(variant: GeneratorVariant, suite: str = "train_generated") -> GeneratedTaskBundle:
    sec_sol, sec_ids = _render_security_test(variant)
    inv_sol = _render_invariant_test(variant)

    ac_sol = render_access_control("SettlementAccessControl", ("SOLVER_ADMIN_ROLE", "FEE_ADMIN_ROLE", "RELAYER_ROLE"))
    math_sol = render_math_lib("SettlementMathLib")
    comp_sol = render_compliance_registry("SettlementComplianceRegistry", "SettlementAccessControl")
    outflow_sol = render_outflow_guard("SettlementOutflowGuard", "SettlementAccessControl")

    repo_files = {
        "foundry.toml": FOUNDRY_TOML,
        "src/MockERC20.sol": MOCK_ERC20_SOL,
        "src/SettlementMathLib.sol": math_sol,
        "src/SettlementAccessControl.sol": ac_sol,
        "src/SettlementComplianceRegistry.sol": comp_sol,
        "src/SettlementOutflowGuard.sol": outflow_sol,
        "src/SolverRegistryEscrow.sol": _render_solver_registry(variant),
        "src/OrderDigestVerifier.sol": _render_order_verifier(variant, buggy=True),
        "src/MakerEscrowBook.sol": _render_escrow_book(variant, buggy=True),
        "src/FeeSplitterGateway.sol": _render_fee_splitter(variant, buggy=True),
        "src/SwapVenueMock.sol": _render_swap_venue(),
        "src/IntentSettlementEngine.sol": _render_settlement_engine(variant, buggy=True),
        "src/SettlementTelemetryLens.sol": _render_lens(),
        "test/TestBase.sol": TEST_BASE_SOL,
        "test/SettlementProtocol.t.sol": _render_smoke_test(variant),
    }

    solution_files = {
        "src/OrderDigestVerifier.sol": _render_order_verifier(variant, buggy=False),
        "src/MakerEscrowBook.sol": _render_escrow_book(variant, buggy=False),
        "src/FeeSplitterGateway.sol": _render_fee_splitter(variant, buggy=False),
        "src/IntentSettlementEngine.sol": _render_settlement_engine(variant, buggy=False),
    }

    verifier_files = {
        "SettlementSecurity.t.sol": sec_sol,
        "SettlementInvariant.t.sol": inv_sol,
    }

    editable_paths = (
        "src/IntentSettlementEngine.sol",
        "src/OrderDigestVerifier.sol",
        "src/MakerEscrowBook.sol",
        "src/FeeSplitterGateway.sol",
        "src/SolverRegistryEscrow.sol",
        "src/SettlementComplianceRegistry.sol",
        "src/SettlementOutflowGuard.sol",
        "src/SettlementTelemetryLens.sol",
        "src/SettlementMathLib.sol",
    )

    p2p = (
        "SettlementProtocolTest::test_smokeSignedOrderFillAndLens",
        "SettlementProtocolTest::test_smokeEscrowCreateAndCancel",
    )
    f2p = sec_ids + ("SettlementInvariantTest::invariant_settlementEscrowAndFeeConservation",)

    return GeneratedTaskBundle(
        variant=variant,
        suite=suite,
        difficulty="medium" if variant.tier == 1 else "hard",
        prompt=_render_prompt(variant),
        editable_paths=editable_paths,
        pass_to_pass=p2p,
        fail_to_pass=f2p,
        required_baseline_failures=sec_ids,
        repo_files=repo_files,
        verifier_files=verifier_files,
        solution_files=solution_files,
    )
