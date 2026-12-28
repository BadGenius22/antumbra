// SPDX-License-Identifier: MIT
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
