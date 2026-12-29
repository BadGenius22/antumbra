# antumbra (Prime Intellect `verifiers v1`)

Contamination-free DeFi smart contract security RL environments packaged for Prime Intellect's Environments Hub (`verifiers v1`).

## Key Design Choices
- **Isolated Grading (`ScoringConfig(mode="isolated")`)**: Only declared `editable_paths` (e.g., `src/QuotaMath.sol`, `src/QuotaRegistry.sol`, `src/BridgeGateway.sol`) are extracted from the solver sandbox into a clean grading container. Modifying `test/` or `foundry.toml` has zero effect on scoring.
- **Hidden Verifiers**: Private exploit, trap-rejection, and 1,600-call stateful invariant fuzz suites are bundled via `importlib.resources` and staged only during `stage_verifier()` inside the grading sandbox.
- **Anti-Cheat Scanning**: Rejects Foundry `hevm` cheatcodes, `forge-std` imports, oversized padded files, or hardcoded test-actor addresses inside production `src/` contracts.
- **Offline Determinism**: Uses zero `forge-std` git dependencies and pre-cached `solc 0.8.24`.

## Usage
```bash
# Install directly from Prime Intellect Environments Hub:
prime env install dewaxindo/antumbra

# Or push updates from this directory:
cd adapters/prime_verifiers
prime env push --runtime v1
```
