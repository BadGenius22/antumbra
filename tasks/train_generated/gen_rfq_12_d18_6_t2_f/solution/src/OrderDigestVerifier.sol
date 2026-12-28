// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./SettlementAccessControl.sol";

contract OrderDigestVerifier {
    struct SignedOrder {
        address maker;
        address recipient;
        address inputToken;
        address outputToken;
        uint256 inputAmount;
        uint256 minOutputAmount;
        uint256 nonce;
        uint256 deadline;
    }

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

    function domainSeparator() public view returns (bytes32) {
        return keccak256(
            abi.encode(
                keccak256("IntentDomain(string name,uint256 chainId,address verifyingContract)"),
                keccak256("RFQIntentSettlement"),
                block.chainid,
                address(this)
            )
        );
    }

    function computeOrderDigest(SignedOrder calldata order) public view returns (bytes32) {
        bytes32 structHash = keccak256(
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
        return keccak256(abi.encodePacked("\x19\x01", domainSeparator(), structHash));
    }

    function cancelNonce(uint256 nonce) external {
        require(!nonceUsed[msg.sender][nonce], "NONCE_USED");
        nonceUsed[msg.sender][nonce] = true;
        emit NonceCancelled(msg.sender, nonce);
    }

    function verifyAndConsumeOrder(
        SignedOrder calldata order,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external onlyEngine returns (bytes32 digest) {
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
    }
}
