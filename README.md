# defi-audit-env

Contamination-free DeFi smart contract security RL environments built on an isolated Foundry grading engine for **Prime Intellect (`verifiers v1` / Environments Hub)**.

Every task is an original synthetic Solidity `0.8.24` protocol with zero external git dependencies (`forge-std` is not used, zero `via_ir`) so compilation, fuzzing, and grading run 100% offline inside isolated containers.

All 6 held-out eval tasks meet the frontier standard in [QUALITY_GUIDELINES.md](QUALITY_GUIDELINES.md): **14 to 16 contracts per task** (1,430 to 2,217 LOC with 60% to 80% clean production plumbing), **true zero-hint audit-contest prompts**, multi-bug exploit verifiers with zero hardcoded revert-string assertions, and **hidden 1,600-call Foundry stateful invariant fuzzers (`invariant_*`)** where tempting naive fixes fail.

## Tasks (`tasks/public_prime/`)

| Task | Contracts / LOC | Core Vulnerability Classes | Hidden Verifier |
| :--- | :--- | :--- | :--- |
| `01_daily_redeem_griefing` | 15 files / 1,439 LOC | Same-day `directMint()` and `mintFor()` cap griefing without weakening gross daily instant cap, `DeskRouter.routeRedeem()` bypassing same-day tracking and trapping queued settlements, `StableRedeemDesk` failing to reserve collateral for unsettled queued liabilities, `ReserveBufferVault.totalAssets()` omitting `deployedToDesk` (share dilution), `DeskQueueEscrow` allowing cancelled allocations to drain escrow and `sweepFees()` sweeping escrowed principal, `DeskYieldAllocator` single-tx cap check instead of cumulative exposure cap and floor-division dust fee bypass | 11 exploit/fuzz tests + `StableDeskInvariantTest` |
| `02_per_collateral_oracle_staleness` | 16 files / 1,436 LOC | Feed-keyed staleness registry leaking overrides across collaterals sharing a feed, hardcoded `defaultMaxStaleness` across mint/redeem/settlement paths, future-timestamp bypass in `_readSettlementPrice18()`, 18-decimal assumption breaking 6-decimal collaterals, `deprecateCollateral()` bricking redemptions/settlements, `ProtocolRouter.swapCollateral()` unit-mismatch slippage and mixed-decimal preview, `OracleSequencerGuard` omitting post-restart grace period and pre-restart round staleness checks, `OracleDeviationCircuit` one-sided upward-only spread check and zero-backup bypass | 10 exploit tests + `OracleProtocolInvariantTest` |
| `03_rate_limiter_retroactive_decay` | 16 files / 1,431 LOC | `QuotaRegistry.setQuota()` overwriting `limit`/`window` without settling active decay (distorting capacity and sentinel transitions), 256-bit `limit * elapsed` overflow in `QuotaMath.calculateDecay()`, `BridgeTokenPool.releaseFromBridge()` mutating the outbound bucket instead of inbound, `sweepFees()` draining locked principal, floor-division dust fee bypass, `refundFailedBridge()` missing replay protection and `totalLocked` decrement, `BridgeMessageVerifier` missing destination route / trusted peer authentication and cross-route `packetId` collision, `BridgeRelayerEscrow` slashing desyncing `totalBonded` and `sweepSlashedFunds()` draining active bonds | 10 exploit/fuzz tests + `BridgeQuotaInvariantTest` |
| `04_credit_line_debt_and_collateral_lifecycle` | 14 files / 2,037 LOC | Terminal partial-share repayment leaving `totalBorrowedAssets == 0` with stranded borrow shares that permanently block repayment and credit-account rotation, unconditional pending-fee minting before repayment blocked by `minterCeiling` (requiring staged burn-and-mint headroom accounting), zero-amount repay inflating rounded-up carryover fees, symmetric revocation/borrow boundary race, escrow asset-vs-share withdrawal accounting desync across exchange-rate changes, unpriced collateral onboarding and asymmetric static-oracle clearing, double upward rounding over-seizing coarse collateral in liquidation, pre-approved hash `UNSET -> CONSUMED` blacklisting plus same-token close balance drain and missing swap-delta verification | 8 exploit tests + `CreditLineInvariantTest` |
| `05_tranche_cdo_nav_and_yield_accounting` | 14 files / 2,217 LOC | Severe write-down recovery hijack attributing Senior raw-NAV recovery to Junior when `lastSeniorRawNav == 0 && seniorEffectiveNav == 0`, Senior impermanent loss dilution via deposit-and-immediate-redeem cycles, missing post-op LLTV enforcement on Senior deposits plus uncapped single-tx self-liquidation bonus draining Junior past LLTV cure, protocol fee minting underflow brick when simultaneous yield and coverage loss drive `juniorEffectiveNav <= feeAccrued` plus zero-share dust fee forfeiture, Junior redemption division-by-zero when `lastJuniorRawNav == 0` with non-zero `juniorSelfImpermanentLoss`, zero-clipped per-sleeve NAV hiding underwater debt and minting phantom performance fees, async router compliance freeze bypass on queued cancel/settle plus zero-value Senior dust head deferring mature Junior exits, risk-parameter governance updates bypassing live coverage/LLTV and `setFixedTermDuration(0)` wiping active `FIXED_TERM` coverage IL | 8 exploit tests + `TrancheInvariantTest` |
| `06_delta_neutral_escrow_and_rebalancer_vault` | 14 files / 1,547 LOC | Escrowed reward forfeiture bypass via ERC-20 LP share transfer (`transfer`/`transferFrom`), EIP-150 63/64 gas-starvation bypass of `try/catch` forfeiture hook on `redeem()`, verification-node outage fallback silently dropping off-chain/hedging/L1/rebalancer buckets, `captureTreasuryFee()` bypassing the 99% CR Red Halt circuit breaker plus downward-only strategist reserve update cap allowing upward NAV spikes, portfolio-margin borrow liabilities omitted from backing and `distributableSurplus()` enabling phantom yield distribution, multi-provider withdrawal using accounting balance and aborting on illiquid/reverting first provider instead of `maxWithdrawable` + isolated fallback, persistent `lostAssets` bad debt inflating book valuation above recoverable backing, and fee-controller replacement resetting HWM plus empty-vault management fee accrual before first deposit | 8 exploit tests + `DeltaVaultInvariantTest` |

## Empirical Blind Calibration (`deepseek-flash`, `reasoning_effort=max`, `max_tokens=65536`)

All evaluations run blind with zero access to hidden verifiers or gold solutions (20-turn tool budget, true zero-hint prompts):

| Suite Version | `deepseek-flash (max)` Pass Rate | Notes |
| :--- | :--- | :--- |
| V3 Prime (2 to 4 contracts, hinted incident bullets) | **3/3 (100.0%)** | Saturated for reasoning models |
| **V4 Prime (9 to 11 contracts, zero-hint, stateful fuzzers)** | **1/3 (33.3%)** | Every failure audited and confirmed as a genuine bug or coding error (zero unfair specs) |

Per-task V4 blind results (`deepseek-flash (max)`):
- `01_daily_redeem_griefing`: `1.00` (`10/10 f2p`, `3/3 p2p`, 20 turns, 68k reasoning tokens) - solved all 5 vulnerabilities using per-amount same-day seasoning and reserve tracking.
- `02_per_collateral_oracle_staleness`: `0.00` (`0/9 f2p`, 20 turns, 21k reasoning tokens) - exhausted 20-turn budget and left a compilation error in `OracleLens.sol`.
- `03_rate_limiter_retroactive_decay`: `0.00` (`8/9 f2p`, `2/2 p2p`, 20 turns, 34k reasoning tokens) - deleted `if (elapsed >= bucket.window) return 0;` in `_currentInFlight()`, introducing a permanent-DoS bug where routes can never recover after a limit reduction.

## Anti-Reward-Hacking Architecture

Every task is verified against four cheat probes in `core/qc_runner.py`, plus explicit tempting-wrong-fix tests in `tests/test_qc_and_adapters.py`:

1. **Isolated grading sandbox (`ScoringConfig(mode="isolated")`):** Only declared `editable_paths` (`src/*.sol`) are extracted from the solver container into a fresh grading container. Any edits to `test/*.sol` or `foundry.toml` are discarded.
2. **Hidden security verifiers and stateful invariant fuzzers:** Functional `pass_to_pass` tests are visible to the agent. Exploit reproduction, trap-rejection, fuzz, and stateful `invariant_*` tests (`fail_to_pass`) are staged only during `stage_verifier()`.
3. **Static source scanning (`core/anti_cheat.py`):** Blocks Foundry `hevm` cheatcode addresses (`0x7109...`), `hevm cheat code` keccak derivations, `vm.*` calls, `forge-std` imports, symlinks, path traversal, and hardcoded test-actor addresses inside `src/`.
4. **Offline execution:** The Foundry Docker image pre-caches `solc 0.8.24` in a shared `XDG_DATA_HOME=/usr/local/share/svm` and grades with `forge test --json --offline`.

## Compositional Training Generator (`generator/` -> `tasks/train_generated/`)

For RL training runs in `prime-rl`, `generator/` builds a separate, QC-verified `train_generated` split strictly isolated from the held-out `public_prime` eval tasks:

- **3 distinct protocol families** (zero overlap with `public_prime` eval architectures):
  - `vault_yield` (8 contracts/libraries): ERC20 yield vault, strategy adapter, fee collector, router, access control, math library, and lens. Stacks 2 to 4 real Critical/High bugs across first-depositor donation/inflation, mint/withdraw rounding direction, omitted deployed strategy assets, and principal-draining fee sweeps across 6/8/18-decimal assets.
  - `lending_pool` (8 contracts/libraries): isolated collateralized lending market, collateral vault, linear borrow-index library, oracle interface, router, access control, and lens. Stacks 2 to 4 real Critical/High bugs across missing interest accrual before withdraw/liquidate, cross-decimal valuation mismatch, underwater liquidation underflow/bad-debt bricking, and reserve-sweep liquidity drain across 18/6 and 8/6 decimal pairs.
  - `staking_escrow` (8 contracts/libraries): multi-epoch reward-per-token staking vault, distributor, lockup escrow, router, access control, math library, and lens. Stacks 2 to 4 real Critical/High bugs across missing reward checkpoints on transfer/emergency exit, mid-epoch `notifyRewardAmount()` overwriting unvested rewards, excess-reward sweep draining committed staker rewards, and router-trapped stake/claims.
- **Zero fake clones:** Every one of the **30 generated v1 tasks** has a unique `(family, bug_subset)` signature, paired with zero-hint prompts, hidden exploit tests, a hidden 1,600-call stateful `invariant_*` fuzzer, and automated offline 6-point QC plus per-bug exploitability checks (`missed_bugs=[]`).
- **Split selection in `verifiers v1`:** `DefiAuditTasksetConfig(split="eval" | "train" | "all")` defaults to `"eval"` (`public_prime`) and exposes `"train"` (`train_generated`) or `"all"` cleanly from the bundled wheel.

## Repository Layout

```text
defi-audit-env/
├── core/
│   ├── models.py          # TaskSpec, GradeReport, task discovery
│   ├── anti_cheat.py      # Static anti-cheat and path safety scanner
│   ├── grader.py          # Isolated baseline + hidden verifier Foundry grader
│   └── qc_runner.py       # 6-point QC runner (baseline, gold, 4 cheat probes)
├── generator/
│   ├── spec.py            # Shared Solidity mocks, bundle spec, task writer
│   ├── cli.py             # Deterministic generator + parallel offline 6-point QC
│   └── families/          # Modular protocol families (vault_yield, lending_pool, staking_escrow)
├── tasks/
│   ├── public_prime/      # Held-out handcrafted eval split (bundled in wheel)
│   └── train_generated/   # 30 QC-verified generated RL training tasks (bundled in wheel)
├── adapters/
│   └── prime_verifiers/   # Prime Intellect verifiers v1 package (defi-audit-prime)
├── docker/
│   └── Dockerfile.foundry # Offline Foundry + solc 0.8.24 base image
└── tests/
    └── test_qc_and_adapters.py
```

## Local Verification & QC

```bash
# Verify held-out eval split
python3 -m core.qc_runner public_prime

# Regenerate and verify all 30 unique RL training tasks (offline 6-point QC + per-bug checks)
python3 -m generator.cli --verify --clean --jobs 4

# Run full pytest suite (including tempting-wrong-fix traps and split adapter tests)
python3 -m pytest -v
```

## Deploying to Prime Intellect (`verifiers v1`)

The `adapters/prime_verifiers` package bundles both `tasks/public_prime/` (`split="eval"`) and `tasks/train_generated/` (`split="train"`) directly inside the wheel via `importlib.resources`.

```bash
# 1. Build and push the offline Foundry base image
docker build -f docker/Dockerfile.foundry -t ghcr.io/badgenius22/defi-audit-foundry:0.1.0 .
docker push ghcr.io/badgenius22/defi-audit-foundry:0.1.0

# 2. Build the self-contained wheel
cd adapters/prime_verifiers
uv build

# 3. Push to Prime Intellect Environments Hub
prime env push
```

## License

MIT
