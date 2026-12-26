// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {QuotaRegistry} from "./QuotaRegistry.sol";

/// @title BridgeMessageVerifier
/// @notice Authenticates inbound cross-chain settlement packets against registered remote peers and prevents replay before consuming inbound quota.
contract BridgeMessageVerifier {
    struct CrossChainPacket {
        uint32 srcRouteId;
        uint32 dstRouteId;
        address srcSender;
        address recipient;
        uint256 amount;
        uint256 nonce;
    }

    address public immutable admin;
    uint32 public immutable localRouteId;
    QuotaRegistry public immutable quotaRegistry;

    uint256 public totalVerifiedVolume;
    uint256 public executedCount;

    mapping(address => bool) public isRelayer;
    mapping(uint32 => address) public trustedRemotePeer;
    mapping(bytes32 => bool) public executedPackets;

    event RelayerUpdated(address indexed relayer, bool allowed);
    event TrustedPeerUpdated(uint32 indexed srcRouteId, address indexed peer);
    event PacketExecuted(
        bytes32 indexed packetId,
        uint32 indexed srcRouteId,
        address indexed recipient,
        uint256 amount,
        uint256 nonce
    );

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    modifier onlyRelayer() {
        require(msg.sender == admin || isRelayer[msg.sender], "ONLY_RELAYER");
        _;
    }

    constructor(uint32 _localRouteId, address _quotaRegistry) {
        require(_localRouteId != 0 && _quotaRegistry != address(0), "INVALID_INIT");
        admin = msg.sender;
        localRouteId = _localRouteId;
        quotaRegistry = QuotaRegistry(_quotaRegistry);
        isRelayer[msg.sender] = true;
    }

    function setRelayer(address relayer, bool allowed) external onlyAdmin {
        require(relayer != address(0), "ZERO_RELAYER");
        isRelayer[relayer] = allowed;
        emit RelayerUpdated(relayer, allowed);
    }

    function setTrustedRemotePeer(uint32 srcRouteId, address peer) external onlyAdmin {
        require(srcRouteId != 0 && peer != address(0), "INVALID_PEER");
        trustedRemotePeer[srcRouteId] = peer;
        emit TrustedPeerUpdated(srcRouteId, peer);
    }

    function computePacketId(CrossChainPacket calldata packet) public pure returns (bytes32) {
        return keccak256(
            abi.encode(
                packet.srcRouteId,
                packet.dstRouteId,
                packet.srcSender,
                packet.recipient,
                packet.amount,
                packet.nonce
            )
        );
    }

    function executeVerifiedPacket(CrossChainPacket calldata packet) external onlyRelayer returns (bytes32 packetId) {
        require(packet.recipient != address(0) && packet.amount > 0, "INVALID_PACKET");
        require(packet.srcRouteId != 0, "ZERO_SRC_ROUTE");
        require(packet.dstRouteId == localRouteId, "WRONG_DST_ROUTE");
        address expectedPeer = trustedRemotePeer[packet.srcRouteId];
        require(expectedPeer != address(0) && packet.srcSender == expectedPeer, "UNTRUSTED_PEER");

        packetId = computePacketId(packet);
        require(!executedPackets[packetId], "PACKET_ALREADY_EXECUTED");

        executedPackets[packetId] = true;
        quotaRegistry.consumeQuota(packet.srcRouteId, false, packet.amount);
        totalVerifiedVolume += packet.amount;
        executedCount++;

        emit PacketExecuted(packetId, packet.srcRouteId, packet.recipient, packet.amount, packet.nonce);
    }

    function isPacketExecuted(CrossChainPacket calldata packet) external view returns (bool) {
        return executedPackets[computePacketId(packet)];
    }

    function isPeerConfigured(uint32 srcRouteId) external view returns (bool) {
        return trustedRemotePeer[srcRouteId] != address(0);
    }
}
