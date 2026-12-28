// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title ReserveVerificationNodeMock
/// @notice External reserve attestation node returning verified total vault backing when online.
contract ReserveVerificationNodeMock {
    uint256 public attestedBacking;
    uint256 public lastAttestedAt;
    bool public offline;

    event BackingAttested(uint256 backing, uint256 timestamp);
    event NodeStatusUpdated(bool offline);

    function setAttestedBacking(uint256 backing) external {
        attestedBacking = backing;
        lastAttestedAt = block.timestamp;
        emit BackingAttested(backing, block.timestamp);
    }

    function setOffline(bool _offline) external {
        offline = _offline;
        emit NodeStatusUpdated(_offline);
    }

    function verifiedTotalBacking() external view returns (uint256) {
        require(!offline, "NODE_OFFLINE");
        return attestedBacking;
    }
}
