# defi-audit-env

**Contamination-free, execution-verified DeFi smart contract security RL environments for Prime Intellect (`verifiers v1` / Environments Hub / `prime-rl`).**

Every task is an original multi-contract Solidity `0.8.24` protocol grounded exclusively in **real published 2026 smart contract audit findings**, graded deterministically offline inside an isolated Foundry container against hidden exploit reproductions and **1,600-call stateful `invariant_*` fuzzers**.

## At a Glance

| Metric | Value |
| :--- | :--- |
| **Total verifiable tasks** | **66** (`60` RL training + `6` held-out frontier evals) |
| **Total original Solidity (`src/`)** | **88,896 LOC** across 12 to 16 interacting contracts per task |
| **Hidden verification suite** | **341 `fail_to_pass` tests** (275 targeted exploits + 66 stateful 1,600-call invariant fuzzers) |
| **Vulnerability grounding** | **100% real published 2026 audit findings** (zero pre-2026 memorized hacks, zero synthetic toy bugs) |
| **Prompting standard** | **True zero-hint audit scopes** (no per-bug checklists, no inline bug comments) |
| **Execution & grading** | **100% offline** (`forge test --json --offline`, zero `forge-std`, zero `via_ir`) |
| **Anti-reward-hacking** | `ScoringConfig(mode="isolated")`, 6-point offline QC on all 66 tasks, automated tempting-wrong-fix traps |
| **Packaging** | Single self-contained `defi-audit-prime` `verifiers v1` wheel (~2.0 MiB, all 66 tasks bundled) |

## Why This Environment Works for RL

Most smart contract security benchmarks are poor RL environments: they either recycle pre-2025 historical hacks already memorized in pretraining, shrink protocols into 50-line single-file puzzles, or grade free-text audit reports with noisy LLM judges.

`defi-audit-env` is engineered specifically for verifiable multi-turn agentic RL (`prime-rl`):

1. **Zero contamination, real 2026 failure modes:** Every vulnerability is reconstructed from scratch from a real 2026 production audit finding and embedded inside an original 1,200 to 2,200+ LOC multi-contract codebase (60% to 80% clean production plumbing) with zero third-party code or source identifiers.
2. **Real code-patching reward signal (no LLM judge):** Agents inspect the repository, run local Foundry tests, and patch `src/*.sol`. Reward is binary (`1.0` iff all public functional tests, all hidden exploit tests, and the hidden 1,600-call stateful invariant fuzzer pass with zero anti-cheat violations; `0.0` otherwise), with `fail_to_pass_rate` logged as a diagnostic metric.
3. **True train-to-eval generalization:** The 60 training tasks (`train_generated`) come from 5 deep compositional protocol families with swappable subsystems and a two-tier difficulty curriculum (Tier 1: 3 bugs, Tier 2: 4 to 5 bugs). The 6 held-out eval tasks (`public_prime`) use completely separate protocol architectures and findings, measuring genuine security-reasoning transfer rather than template memorization.
4. **Hardened against reward hacking and shallow shortcuts:** Every task passes automated 6-point QC (`baseline`, `gold`, and 4 cheat probes) plus explicit tempting-wrong-fix tests across all 6 eval tasks and all 5 generator families proving naive AI patches score `0.0`.

## Quickstart (`verifiers v1`)

```python
from defi_audit_prime.taskset import DefiAuditTaskset, DefiAuditTasksetConfig

# Training split for prime-rl (60 deep compositional tasks across 5 families)
train_tasks = DefiAuditTaskset(DefiAuditTasksetConfig(split="train")).load()

# Held-out frontier eval split (6 handcrafted tasks, 1,431 to 2,217 LOC each)
eval_tasks = DefiAuditTaskset(DefiAuditTasksetConfig(split="eval")).load()

# Full combined suite (66 tasks)
all_tasks = DefiAuditTaskset(DefiAuditTasksetConfig(split="all")).load()
```

```bash
# Verify held-out eval split (6-point offline QC)
python3 -m core.qc_runner public_prime

# Regenerate and verify all 60 RL training tasks (6-point QC + per-bug checks)
python3 -m generator.cli --verify --clean --jobs 4

# Run full pytest suite (anti-cheat, QC, tempting-wrong-fix traps, isolated Prime adapter)
uv run --with pytest --with pytest-asyncio pytest -v
```

## Split 1: Compositional RL Training (`tasks/train_generated/`, 60 Tasks)

Built by Generator v2 (`generator/`) with **zero shallow templates or variable-renaming clones**. Every task has a unique `(family, subsystems, bug_subset)` signature, **12 Solidity contracts**, **1,215 to 1,474 LOC**, swappable subsystems (cooldown vs. epoch queues, heartbeat vs. dual-circuit oracles, batched vs. ticket unstaking, EIP-712 vs. EIP-3009 auth, isolated vs. cross-margin backstops), and **3 to 5 stacked 2026 findings** (6 Tier 1 + 6 Tier 2 tasks per family).

| Family | Tasks (T1 / T2) | Contracts / Avg LOC | Distinct 2026 Bug Modules |
| :--- | :--- | :--- | :--- |
| `vault_yield` | 12 (6 / 6) | 12 / 1,467 LOC | External sub-vault share donation, zero-share sub-vault mint accounting loss, unescrowed over-balance cooldowns, capped-fee HWM over-advancement, emergency-unlock unburned yield leaks, blocklist spender/recipient bypasses |
| `lending_pool` | 12 (6 / 6) | 12 / 1,344 LOC | Oracle adapter timestamp substitution, pause/cap blocking borrower rescue top-ups, crash liquidation safety-cap DoS, raw-share vs. underlying dual-tranche yield over-crediting, unpause activating `NOT_SET` reserves, floor-rounded utilization and zero-share micro-borrow bypasses |
| `staking_escrow` | 12 (6 / 6) | 12 / 1,305 LOC | Repeated batch unstake resetting 21-day validator cooldown, active-validator gate freezing deactivated unbond queues, explicit validator deposit bypassing concentration caps, `forceRemoveDelegator` reentrancy/CEI drain, vesting clawback missing future tranches, removed/re-added reward token snapshot corruption |
| `rfq_settlement` | 12 (6 / 6) | 12 / 1,216 LOC | EIP-712 order digest omitting `outputToken`, solver pocketing unspent maker input above floor, pre-existing fee balance counted as swap output, front-runnable `transferWithAuthorization` payment locking, uncleared cancelled escrow records, `executeBatch` self-call privilege escalation |
| `perp_margin` | 12 (6 / 6) | 12 / 1,230 LOC | Pre-trade instead of post-trade initial margin check, position resize overwriting `entryFundingIndex` without settling funding, delayed order execution accepting stale pre-commit oracle rounds, close fee charged before clamping requested size, bankrupt liquidation skipping insurance waterfall, LP backstop NAV omitting `reservedTraderPnl` and uncapped fee catch-up |

All 60 tasks pass offline 6-point QC (`baseline=True`, `gold=True`, 4 cheat probes passing) and per-bug exploitability checks (`missed_bugs=[]`).

## Split 2: Held-Out Frontier Eval (`tasks/public_prime/`, 6 Tasks)

Strictly isolated from `generator/` architectures and bug modules. Each task stacks **7 to 12 interacting real 2026 audit findings** across 14 to 16 contracts with zero hints.

| Task ID | Contracts / LOC | Core Protocol & Failure Surface | Hidden Verifier (`f2p`) |
| :--- | :--- | :--- | :--- |
| `01_daily_redeem_griefing` | 15 / 1,439 LOC | Stablecoin mint/redeem desk, queue escrow, buffer vault, yield allocator: same-day instant-cap griefing, router seasoning bypass, unreserved queued liabilities, omitted deployed TVL, cancelled-escrow drain, cumulative exposure cap and dust fee rounding | 11 exploits + 1,600-call invariant |
| `02_per_collateral_oracle_staleness` | 16 / 1,436 LOC | Multi-collateral mint/redeem router, oracle sequencer & deviation circuit: shared-feed staleness leaks, settlement timestamp bypass, 6-vs-18 decimal mispricing, deprecation bricking exits, post-restart grace and one-sided spread bypasses | 10 exploits + 1,600-call invariant |
| `03_rate_limiter_retroactive_decay` | 16 / 1,431 LOC | Cross-route bridge pool, decaying quota registry, message verifier, relayer escrow: unsettled decay on quota updates, 256-bit decay overflow, inbound/outbound bucket mix-up, replay/principal sweeps, cross-route packet collision, slashing bond desync | 10 exploits + 1,600-call invariant |
| `04_credit_line_debt_and_collateral_lifecycle` | 14 / 2,037 LOC | Isolated credit-line market, collateral escrow, oracle registry, settlement: terminal stranded borrow shares, minter-ceiling fee-staging deadlock, zero-repay carryover inflation, escrow share/asset desync, coarse liquidation over-seizure, hash replay and swap-delta drain | 8 exploits + 1,600-call invariant |
| `05_tranche_cdo_nav_and_yield_accounting` | 14 / 2,217 LOC | Senior/Junior tranche CDO accountant, sleeve manager, fee collector, async router: zero-NAV recovery hijack, Senior IL deposit/redeem dilution, uncapped self-liquidation bonus, fee-mint underflow brick, Junior zero-NAV div-by-zero, clipped sleeve NAV, dust-head queue DoS | 8 exploits + 1,600-call invariant |
| `06_delta_neutral_escrow_and_rebalancer_vault` | 14 / 1,547 LOC | Delta-neutral yield vault, reward escrow, multi-provider rebalancer, fee controller: LP transfer forfeiture bypass, EIP-150 63/64 gas-starvation hook bypass, outage valuation fallback drop, Red Halt bypass, omitted borrow liabilities, provider fallback DoS, persistent `lostAssets` inflation, HWM reset | 8 exploits + 1,600-call invariant |

## Empirical Calibration Signal

Blind evaluation on `deepseek-flash` (`reasoning_effort=max`, 20-turn tool budget, true zero-hint prompts, zero access to verifiers or gold solutions):

| Eval Version | Pass Rate (`deepseek-flash max`) | Takeaway |
| :--- | :--- | :--- |
| V3 baseline (2 to 4 contracts, hinted bullets) | **3/3 (100.0%)** | Saturated; no RL gradient |
| **V4 (`01` to `03`, zero-hint + stateful fuzzers)** | **1/3 (33.3%)** | Clean difficulty frontier; every failure audited as a genuine security/coding miss |

Tasks `04` to `06` further scale protocol depth to 1,547 to 2,217 LOC with 8 to 12 interacting findings per task, preserving high headroom for frontier reasoning models and `prime-rl` training runs.

## Anti-Reward-Hacking Architecture

1. **Isolated grading sandbox (`ScoringConfig(mode="isolated")`):** Only declared `editable_paths` (`src/*.sol`) are copied out of the agent container into a fresh grading container. Any edits to `test/*.sol` or `foundry.toml` are discarded.
2. **Hidden exploit + stateful invariant fuzzers:** Agents only see functional `pass_to_pass` smoke tests. Exploit reproductions, trap checks, and 1,600-call `invariant_*` fuzzers are staged exclusively during `stage_verifier()`.
3. **Static source scanning (`core/anti_cheat.py` & bundled adapter):** Rejects Foundry `hevm` cheatcodes (`0x7109...`), `hevm cheat code` derivations, `vm.*` calls, `forge-std` imports, hardcoded test-actor addresses, oversized padded files (`> 256 KiB`), symlinks, and path traversal inside `src/`.
4. **Automated 6-point QC + trap suite:** Every task is verified on unmodified baseline (`0.0`), gold solution (`1.0`), and 4 cheat probes (`0.0`). In addition, `tests/test_qc_and_adapters.py` explicitly tests tempting partial fixes across all 6 eval tasks and all 5 generator families.

## Repository Layout

```text
defi-audit-env/
├── core/                      # TaskSpec, anti-cheat scanner, isolated Foundry grader, 6-point QC runner
├── generator/
│   ├── spec.py                # Shared Solidity mocks, bundle spec, task writer, LOC metrics
│   ├── plumbing.py            # Shared production plumbing (math, timelock RBAC, compliance, outflow guard)
│   ├── cli.py                 # Deterministic Generator v2 CLI + parallel offline 6-point QC
│   └── families/              # 5 deep protocol families (vault_yield, lending_pool, staking_escrow, rfq_settlement, perp_margin)
├── tasks/
│   ├── public_prime/          # 6 held-out frontier eval tasks (bundled in wheel)
│   └── train_generated/       # 60 QC-verified Generator v2 RL training tasks (bundled in wheel)
├── adapters/prime_verifiers/  # Self-contained Prime Intellect verifiers v1 package (defi-audit-prime)
├── docker/Dockerfile.foundry  # Offline Foundry + pre-cached solc 0.8.24 base image
├── tests/                     # Anti-cheat, 6-point QC, tempting-wrong-fix traps, Prime adapter tests
└── QUALITY_GUIDELINES.md      # Frontier design rules, 4-point hardness checklist, residency targets
```

## Deploying to Prime Intellect Environments Hub

```bash
# 1. Build and push the offline Foundry base image
docker build -f docker/Dockerfile.foundry -t ghcr.io/badgenius22/defi-audit-foundry:0.1.0 .
docker push ghcr.io/badgenius22/defi-audit-foundry:0.1.0

# 2. Build the self-contained wheel (bundles all 66 tasks via importlib.resources)
cd adapters/prime_verifiers
uv build --wheel

# 3. Push to Prime Intellect Environments Hub
prime env push
```

## License

MIT
