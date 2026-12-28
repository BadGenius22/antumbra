// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./SettlementAccessControl.sol";

contract MakerEscrowBook {
    struct EscrowOrder {
        address maker;
        address inputToken;
        address outputToken;
        uint256 totalInput;
        uint256 remainingInput;
        uint256 minOutputTotal;
        uint256 deadline;
        bool cancelled;
    }

    SettlementAccessControl public immutable accessControl;
    address public settlementEngine;
    uint256 public nextOrderId;

    mapping(uint256 => EscrowOrder) public orders;
    mapping(address => uint256) public totalEscrowedByToken;

    event SettlementEngineBound(address indexed engine);
    event EscrowCreated(uint256 indexed orderId, address indexed maker, address inputToken, uint256 inputAmount);
    event EscrowConsumed(uint256 indexed orderId, uint256 inputUsed, uint256 remainingInput);
    event EscrowCancelled(uint256 indexed orderId, address indexed maker, uint256 refunded);

    modifier onlyAdmin() {
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }

    modifier onlyEngine() {
        require(msg.sender == settlementEngine, "ONLY_ENGINE");
        _;
    }

    constructor(address accessControl_) {
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = SettlementAccessControl(accessControl_);
    }

    function setSettlementEngine(address engine_) external onlyAdmin {
        require(engine_ != address(0), "ZERO_ENGINE");
        settlementEngine = engine_;
        emit SettlementEngineBound(engine_);
    }

    function createEscrowOrder(
        address inputToken,
        address outputToken,
        uint256 inputAmount,
        uint256 minOutputTotal,
        uint256 deadline
    ) external returns (uint256 orderId) {
        require(inputToken != address(0) && outputToken != address(0), "ZERO_TOKEN");
        require(inputAmount > 0 && minOutputTotal > 0, "ZERO_AMOUNT");
        require(deadline > block.timestamp, "EXPIRED_DEADLINE");
        require(MockERC20(inputToken).transferFrom(msg.sender, address(this), inputAmount), "ESCROW_PULL_FAIL");

        orderId = ++nextOrderId;
        orders[orderId] = EscrowOrder({
            maker: msg.sender,
            inputToken: inputToken,
            outputToken: outputToken,
            totalInput: inputAmount,
            remainingInput: inputAmount,
            minOutputTotal: minOutputTotal,
            deadline: deadline,
            cancelled: false
        });
        totalEscrowedByToken[inputToken] += inputAmount;
        emit EscrowCreated(orderId, msg.sender, inputToken, inputAmount);
    }

    function consumeEscrow(uint256 orderId, uint256 fillInput, address recipient) external onlyEngine {
        EscrowOrder storage o = orders[orderId];
        require(!o.cancelled && o.remainingInput >= fillInput && fillInput > 0, "INVALID_FILL");
        require(block.timestamp <= o.deadline, "ORDER_EXPIRED");
        o.remainingInput -= fillInput;
        totalEscrowedByToken[o.inputToken] -= fillInput;
        require(MockERC20(o.inputToken).transfer(recipient, fillInput), "ESCROW_SEND_FAIL");
        emit EscrowConsumed(orderId, fillInput, o.remainingInput);
    }

    function cancelEscrowOrder(uint256 orderId) external returns (uint256 refund) {
        EscrowOrder storage o = orders[orderId];
        require(o.maker == msg.sender, "ONLY_MAKER");
        require(!o.cancelled && o.remainingInput > 0, "ORDER_CLOSED");
        refund = o.remainingInput;
        totalEscrowedByToken[o.inputToken] = totalEscrowedByToken[o.inputToken] > refund
            ? totalEscrowedByToken[o.inputToken] - refund
            : 0;
        require(MockERC20(o.inputToken).transfer(o.maker, refund), "REFUND_FAIL");
        emit EscrowCancelled(orderId, o.maker, refund);
    }
}
