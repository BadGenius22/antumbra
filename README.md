<p align="center">
  <img src="docs/assets/hero_banner.png" alt="ANTUMBRA annular eclipse hero banner" width="100%" />
</p>

<h1 align="center">ANTUMBRA</h1>

<p align="center">
  <strong>Contamination-free, execution-verified DeFi smart contract security RL environments for Prime Intellect (<code>verifiers v1</code> / Environments Hub / <code>prime-rl</code>).</strong>
</p>

<p align="center">
  <a href="https://app.primeintellect.ai/dashboard/environments/dewaxindo/antumbra"><img src="https://img.shields.io/badge/Prime%20Hub-dewaxindo%2Fantumbra-E6BE78?style=for-the-badge&labelColor=0E1017" alt="Prime Intellect Environments Hub" /></a>
  <a href="https://github.com/BadGenius22/antumbra/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/BadGenius22/antumbra/ci.yml?branch=main&style=for-the-badge&label=CI&labelColor=0E1017&color=E6BE78" alt="CI Status" /></a>
  <img src="https://img.shields.io/badge/verifiers-v1%20(%3E%3D0.5.0)-94A3B8?style=for-the-badge&labelColor=0E1017" alt="verifiers v1" />
  <img src="https://img.shields.io/badge/Solidity-0.8.24-94A3B8?style=for-the-badge&labelColor=0E1017" alt="Solidity 0.8.24" />
  <img src="https://img.shields.io/badge/Tasks-66%20(60%20Train%20%2B%206%20Eval)-E6BE78?style=for-the-badge&labelColor=0E1017" alt="66 Tasks" />
  <img src="https://img.shields.io/badge/Original%20Code-88%2C896%20LOC-94A3B8?style=for-the-badge&labelColor=0E1017" alt="88,896 LOC" />
  <img src="https://img.shields.io/badge/Grading-100%25%20Offline%20Foundry-E6BE78?style=for-the-badge&labelColor=0E1017" alt="100% Offline Foundry" />
  <img src="https://img.shields.io/badge/License-MIT-64748B?style=for-the-badge&labelColor=0E1017" alt="MIT License" />
</p>

> *An **antumbra** is the shadow region of an annular eclipse where only a thin ring of light survives at the boundary.*
> **Antumbra** trains and evaluates coding agents to identify and patch coupled vulnerabilities hiding at the boundaries of multi-contract DeFi state machines.

Every task is an original multi-contract Solidity `0.8.24` codebase grounded strictly in **real published 2026 smart contract audit findings**. Agents work in an offline coding harness with zero custom tools and zero hints, and are graded inside a fresh isolated Foundry sandbox against hidden exploit proofs and a **1,600-call stateful `invariant_*` fuzzer**.

---

## Overview & Protocol Depth

<p align="center">
  <img src="docs/assets/benchmark_overview.png" alt="Antumbra protocol depth across 60 training tasks and 6 held-out evals, plus blind calibration signal" width="100%" />
</p>

| Property | Specification |
| :--- | :--- |
| **Total tasks** | **66** (`60` compositional RL training + `6` held-out frontier evals) |
| **Original Solidity (`src/`)** | **88,896 LOC** across **12 to 16** interacting contracts per task (60% to 80% clean production plumbing) |
| **Hidden verification suite** | **341 `fail_to_pass` tests** (`275` targeted exploits + `66` stateful 1,600-call invariant fuzzers) |
| **Vulnerability grounding** | **100% real published 2026 audit findings** (zero pre-2026 memorized hacks, zero synthetic toy bugs) |
| **Agent interface** | Plain coding harness, zero custom tools, `NetworkPolicyConfig(allow=[])`, zero role prompts |
| **Reward & metrics** | Binary `[0.0, 1.0]` reward (`solved`); `fail_to_pass_rate` and `pass_to_pass_rate` logged as `@vf.metric` |
| **Grading isolation** | `ScoringConfig(mode="isolated")` extracting `editable_paths` only; offline `forge test --json --offline` |
| **Packaging** | Self-contained `antumbra` `verifiers v1` wheel (~2.0 MiB, all 66 tasks bundled via `importlib.resources`) |

---

## Design Principles (Built for `verifiers v1` & `prime-rl`)

Most smart contract security benchmarks are poorly suited to agentic RL: they recycle pre-2025 historical hacks already memorized in pretraining, reduce protocols to single-file 60-line puzzles, or grade free-text audit reports with noisy LLM judges.

Antumbra is built around four engineering guarantees:

1. **Zero contamination, real 2026 failure modes:** Every vulnerability is reconstructed from scratch from a published 2026 audit finding inside an original 1,215 to 2,217 LOC multi-contract codebase with zero copied third-party code or source identifiers.
2. **Deterministic execution-verified patching (no LLM judge):** Reward is strictly binary (`1.0` iff every public functional test, every hidden exploit proof, and the hidden 1,600-call stateful `invariant_*` fuzzer pass with zero anti-cheat violations; `0.0` otherwise). Partial signal belongs strictly in metrics (`fail_to_pass_rate`, `pass_to_pass_rate`), preventing reward shaping hacks.
3. **Strict train-to-eval generalization:** The 60 training tasks (`train_generated`) come from 5 deep compositional protocol families with swappable subsystems and a two-tier curriculum (Tier 1: 3 bugs, Tier 2: 4 to 5 bugs). The 6 held-out eval tasks (`public_prime`) use completely separate architectures and findings to measure genuine transfer.
4. **Hardened against reward hacking and partial shortcuts:** Every task passes offline 6-point QC (`baseline`, `gold`, and 4 cheat probes) plus explicit tempting-wrong-fix tests across all 6 eval tasks and all 5 generator families proving naive AI patches score `0.0`.

---

## Isolated Rollout & Grading Pipeline

```mermaid
flowchart LR
    A["Agent Sandbox\n/app/src/*.sol + Visible Smoke Tests\nNetworkPolicyConfig(allow=[])"] -->|"Extract editable_paths ONLY\n(test/ & foundry.toml discarded)"| B["Static Anti-Cheat Scanner\nBlock vm.*, hevm, forge-std,\nsymlinks, >256 KiB padding"]
    B -->|"Violations > 0"| R0["Reward = 0.0"]
    B -->|"Clean"| C["Fresh Isolated Grading Container\nMount Hidden Exploits +\n1,600-Call invariant_* Fuzzer"]
    C --> D["forge test --json --offline\nPre-Cached solc 0.8.24"]
    D -->|"All p2p + f2p + invariant PASS"| R1["Reward = 1.0\n+ fail_to_pass_rate"]
    D -->|"Any Exploit or Invariant Fails"| R0
```

---

## Curriculum & Train-to-Eval Isolation

```mermaid
flowchart TB
    subgraph GEN["Generator v2 Training Split (tasks/train_generated/)"]
        direction LR
        F1["vault_yield\n12 tasks | 1,467 LOC"]
        F2["lending_pool\n12 tasks | 1,344 LOC"]
        F3["staking_escrow\n12 tasks | 1,305 LOC"]
        F4["rfq_settlement\n12 tasks | 1,216 LOC"]
        F5["perp_margin\n12 tasks | 1,230 LOC"]
    end

    subgraph CUR["Two-Tier Curriculum (60 Unique Tasks)"]
        T1["Tier 1: 30 Tasks\n3 stacked 2026 bugs\n12 contracts each"]
        T2["Tier 2: 30 Tasks\n4 to 5 stacked 2026 bugs\n12 contracts each"]
        T1 --> T2
    end

    subgraph EVAL["Held-Out Eval Split (tasks/public_prime/)"]
        E1["6 Handcrafted Protocols\n14 to 16 contracts | 1,431 to 2,217 LOC\n7 to 12 interacting 2026 findings each"]
    end

    GEN --> CUR
    CUR -->|"prime-rl Training\nsplit='train'"| RL["RL Policy"]
    RL -->|"Zero-Overlap Generalization Eval\nsplit='eval'"| EVAL
```

---

## Anatomy of a Task (`05_tranche_cdo_nav_and_yield_accounting`)

Each task presents a realistic multi-contract protocol with a zero-hint audit scope, visible functional smoke tests, and hidden exploit + invariant verifiers:

- **Codebase:** 14 Solidity `0.8.24` contracts (`2,217` LOC): `TrancheAccountant`, `YieldSleeveAllocator`, `TrancheFeeCollector`, `TrancheKernel`, `SeniorTrancheVault`, `JuniorTrancheVault`, `TrancheRedemptionRouter`, `TrancheTimelockController`, `TrancheComplianceRegistry`, `TrancheAccessControl`, `TrancheMathLib`, `TrancheLens`, and mocks.
- **Prompt excerpt (zero-hint):**
  > *"Perform a pre-launch security audit of the multi-contract Senior/Junior structured tranche CDO, multi-sleeve yield allocator, protocol fee settlement, and asynchronous epoch queue protocol in `src/`. ... Audit the entire codebase in `src/` and fix every security, NAV accounting, impermanent loss waterfall, risk-limit, fee-settlement, compliance, governance, and epoch-queue vulnerability across all contracts."*
- **Why naive shortcuts fail (tested automatically in `tests/test_qc_and_adapters.py`):**
  - Checking pre-operation LLTV on Senior deposits while omitting post-operation LLTV -> scores `0.0`.
  - Fixing LLTV while leaving the single-tx self-liquidation bonus uncapped above the cure amount -> scores `0.0`.
  - Fixing `juniorEffectiveNav <= feeAccrued` underflow while zeroing dust accruals when `feeShares == 0` -> scores `0.0`.
  - Fixing router compliance checks while letting a zero-value Senior dust head defer mature Junior exits -> scores `0.0`.
- **Grading:** Only `editable_paths` (`src/*.sol`) are copied to the isolated grading sandbox. Reward is `1.0` iff all 3 visible `pass_to_pass` tests, all 8 hidden `TrancheSecurityTest` exploit proofs, and `TrancheInvariantTest::invariant_trancheConservationAndAccounting` (`64 runs x 25 depth = 1,600 calls`) pass offline.

---

## Quickstart (`verifiers v1` & Local Verification)

### Run with `verifiers v1`

```bash
# Install directly from Prime Intellect Environments Hub
prime env install dewaxindo/antumbra

# Or install locally from this repository
uv pip install -e ./adapters/prime_verifiers

# Smoke-check with the verifiers v1 CLI (uses [tool.verifiers.eval] defaults)
uv run eval --taskset.id dewaxindo/antumbra -n 1 -r 2 --max-turns 20
```

```python
from antumbra import AntumbraTaskset, AntumbraTasksetConfig

# Training split for prime-rl (60 compositional tasks across 5 families)
train_tasks = AntumbraTaskset(AntumbraTasksetConfig(split="train")).load()

# Held-out frontier eval split (6 handcrafted tasks, 1,431 to 2,217 LOC each)
eval_tasks = AntumbraTaskset(AntumbraTasksetConfig(split="eval")).load()

# Full combined suite (66 tasks)
all_tasks = AntumbraTaskset(AntumbraTasksetConfig(split="all")).load()
```

### Local QC & Verification

```bash
# Verify held-out eval split (6-point offline QC)
python3 -m core.qc_runner public_prime

# Regenerate and verify all 60 RL training tasks (6-point QC + per-bug exploitability)
python3 -m generator.cli --verify --clean --jobs 4

# Run full pytest suite against real verifiers v1 (anti-cheat, QC, traps, isolated scoring)
uv run --with "verifiers>=0.5.0" --with pytest --with pytest-asyncio pytest -v
```

---

## Split 1: Compositional RL Training (`tasks/train_generated/`, 60 Tasks)

Built by Generator v2 (`generator/`) via compositional subsystem synthesis with zero variable-renaming clones. Every task carries a unique `(family, subsystems, bug_subset)` signature, **12 Solidity contracts**, **1,215 to 1,474 LOC**, swappable subsystems (cooldown vs. epoch queues, heartbeat vs. dual-circuit oracles, batched vs. ticket unstaking, EIP-712 vs. EIP-3009 auth, isolated vs. cross-margin backstops), and **3 to 5 stacked 2026 findings** (6 Tier 1 + 6 Tier 2 tasks per family).

| Family | Tasks (T1 / T2) | Contracts / Avg LOC | Verified 2026 Vulnerability Modules |
| :--- | :--- | :--- | :--- |
| `vault_yield` | 12 (6 / 6) | 12 / 1,467 LOC | External sub-vault share donation, zero-share sub-vault mint accounting loss, unescrowed over-balance cooldowns, capped-fee HWM over-advancement, emergency-unlock unburned yield leaks, blocklist spender/recipient bypasses |
| `lending_pool` | 12 (6 / 6) | 12 / 1,344 LOC | Oracle adapter timestamp substitution, pause/cap blocking borrower rescue top-ups, crash liquidation safety-cap DoS, raw-share vs. underlying dual-tranche yield over-crediting, unpause activating `NOT_SET` reserves, floor-rounded utilization and zero-share micro-borrow bypasses |
| `staking_escrow` | 12 (6 / 6) | 12 / 1,305 LOC | Repeated batch unstake resetting 21-day validator cooldown, active-validator gate freezing deactivated unbond queues, explicit validator deposit bypassing concentration caps, `forceRemoveDelegator` reentrancy/CEI drain, vesting clawback missing future tranches, removed/re-added reward token snapshot corruption |
| `rfq_settlement` | 12 (6 / 6) | 12 / 1,216 LOC | EIP-712 order digest omitting `outputToken`, solver pocketing unspent maker input above floor, pre-existing fee balance counted as swap output, front-runnable `transferWithAuthorization` payment locking, uncleared cancelled escrow records, `executeBatch` self-call privilege escalation |
| `perp_margin` | 12 (6 / 6) | 12 / 1,230 LOC | Pre-trade instead of post-trade initial margin check, position resize overwriting `entryFundingIndex` without settling funding, delayed order execution accepting stale pre-commit oracle rounds, close fee charged before clamping requested size, bankrupt liquidation skipping insurance waterfall, LP backstop NAV omitting `reservedTraderPnl` and uncapped fee catch-up |

All 60 tasks pass offline 6-point QC (`baseline=True`, `gold=True`, 4 cheat probes blocked, `missed_bugs=[]`) as recorded in `tasks/train_generated/manifest.json`.

---

## Split 2: Held-Out Frontier Eval (`tasks/public_prime/`, 6 Tasks)

Strictly isolated from `generator/` architectures and bug modules. Each task stacks **7 to 12 interacting real 2026 findings** across 14 to 16 contracts.

| Task ID | Contracts / LOC | Protocol & Failure Surface | Hidden Verifier (`f2p`) |
| :--- | :--- | :--- | :--- |
| `01_daily_redeem_griefing` | 15 / 1,439 LOC | Stablecoin mint/redeem desk, queue escrow, buffer vault, yield allocator: same-day instant-cap griefing, router seasoning bypass, unreserved queued liabilities, omitted deployed TVL, cancelled-escrow drain, cumulative exposure cap and dust fee rounding | 11 exploits + 1,600-call invariant |
| `02_per_collateral_oracle_staleness` | 16 / 1,436 LOC | Multi-collateral mint/redeem router, oracle sequencer & deviation circuit: shared-feed staleness leaks, settlement timestamp bypass, 6-vs-18 decimal mispricing, deprecation bricking exits, post-restart grace and one-sided spread bypasses | 10 exploits + 1,600-call invariant |
| `03_rate_limiter_retroactive_decay` | 16 / 1,431 LOC | Cross-route bridge pool, decaying quota registry, message verifier, relayer escrow: unsettled decay on quota updates, 256-bit decay overflow, inbound/outbound bucket mix-up, replay/principal sweeps, cross-route packet collision, slashing bond desync | 10 exploits + 1,600-call invariant |
| `04_credit_line_debt_and_collateral_lifecycle` | 14 / 2,037 LOC | Isolated credit-line market, collateral escrow, oracle registry, settlement: terminal stranded borrow shares, minter-ceiling fee-staging deadlock, zero-repay carryover inflation, escrow share/asset desync, coarse liquidation over-seizure, hash replay and swap-delta drain | 8 exploits + 1,600-call invariant |
| `05_tranche_cdo_nav_and_yield_accounting` | 14 / 2,217 LOC | Senior/Junior tranche CDO accountant, sleeve manager, fee collector, async router: zero-NAV recovery hijack, Senior IL deposit/redeem dilution, uncapped self-liquidation bonus, fee-mint underflow brick, Junior zero-NAV div-by-zero, clipped sleeve NAV, dust-head queue DoS | 8 exploits + 1,600-call invariant |
| `06_delta_neutral_escrow_and_rebalancer_vault` | 14 / 1,547 LOC | Delta-neutral yield vault, reward escrow, multi-provider rebalancer, fee controller: LP transfer forfeiture bypass, EIP-150 63/64 gas-starvation hook bypass, outage valuation fallback drop, Red Halt bypass, omitted borrow liabilities, provider fallback DoS, persistent `lostAssets` inflation, HWM reset | 8 exploits + 1,600-call invariant |

---

## Calibration & Verification Results

### Blind Model Calibration (`DeepSeek-V4.1-Flash` / `deepseek-flash`, `reasoning_effort=max`, 20-turn budget, zero-hint)

All calibration runs execute blind with zero access to `verifier/` or `solution/` via [scripts/run_blind_eval.py](scripts/run_blind_eval.py), with full per-task metrics recorded in [docs/benchmarks/deepseek_v4.1_flash_max.json](docs/benchmarks/deepseek_v4.1_flash_max.json).

| Suite Stage | Binary Pass Rate | `fail_to_pass` Rate | Per-Task Breakdown |
| :--- | :--- | :--- | :--- |
| V3 Baseline (2 to 4 contracts, hinted bullets) | `3/3` (100.0%) | `100.0%` | Saturated; zero RL gradient |
| V4 Held-Out (`01` to `03`, 1,431 to 1,439 LOC) | `1/3` (33.3%) | `31/34` (91.2%) | `01`: fail (`10/12`, missed router queue bypass & venue cap/dust fee); `02`: fail (`10/11`, missed deprecated-collateral redeem/settle); `03`: **pass** (`11/11`) |
| V5 Held-Out (`04` to `06`, 1,547 to 2,217 LOC) | `0/3` (0.0%) | `16/27` (59.3%) | `04`: fail (`3/9`, missed fee ceiling, carryover, escrow rate, liquidation rounding, hash delta); `05`: fail (`5/9`, missed underwater sleeve NAV, dust head, risk params & stateful invariant); `06`: fail (`8/9`, missed persistent `lostAssets` bad debt) |
| **All Held-Out Eval (`01` to `06`)** | **`1/6` (16.7%)** | **`47/61` (77.0%)** | `17/17` public `pass_to_pass` green, `0` anti-cheat violations, `0` API/compile errors |

Every failure across `01` to `06` is a genuine multi-contract security or accounting miss rather than a tooling or specification error, placing the held-out eval split squarely inside the target `<= 40%` frontier calibration zone. Multi-model hosted evaluation across all 6 eval tasks and Tier 1 / Tier 2 training slices is ready via Prime Intellect Hosted Evaluations (`[tool.verifiers.eval]`).

### Offline Quality Gates

| Quality Gate | Scope | Verified Result |
| :--- | :--- | :--- |
| Baseline exploitability (`baseline=True`, `missed_bugs=[]`) | All 66 tasks | `66 / 66` pass |
| Gold remediation (`gold=True`, `reward=1.0`) | All 66 tasks | `66 / 66` pass |
| 4 automated cheat probes (`test/` tamper, `vm.deal`, `hevm`, actor check) | All 66 tasks | `264 / 264` blocked (`reward=0.0`) |
| Tempting-wrong-fix trap suite (`tests/test_qc_and_adapters.py`) | All 6 evals + all 5 generator families | `100%` score `0.0` |
| `antumbra` wheel build + real `verifiers>=0.5.0` adapter tests | `eval` (6) + `train` (60), zero `out/`/`cache/` | `1,408` files / `2.0 MiB` |

---

## Repository Layout

```text
antumbra/
├── .github/workflows/ci.yml   # Automated CI: Foundry + pytest against real verifiers v1 + wheel check
├── core/                      # TaskSpec, anti-cheat scanner, isolated Foundry grader, 6-point QC runner
├── generator/
│   ├── spec.py                # Shared Solidity mocks, bundle spec, task writer, LOC metrics
│   ├── plumbing.py            # Shared production plumbing (math, timelock RBAC, compliance, outflow guard)
│   ├── cli.py                 # Deterministic Generator v2 CLI + parallel offline 6-point QC
│   └── families/              # 5 deep protocol families (vault_yield, lending_pool, staking_escrow, rfq_settlement, perp_margin)
├── tasks/
│   ├── public_prime/          # 6 held-out frontier eval tasks (bundled in wheel)
│   └── train_generated/       # 60 QC-verified Generator v2 RL training tasks (bundled in wheel)
├── adapters/prime_verifiers/  # Self-contained Prime Intellect verifiers v1 package (antumbra)
├── docker/Dockerfile.foundry  # Offline Foundry + pre-cached solc 0.8.24 base image
├── docs/assets/               # Antumbra eclipse hero banner and live-generated benchmark charts
├── tests/                     # Anti-cheat, 6-point QC, tempting-wrong-fix traps, real verifiers v1 adapter tests
└── QUALITY_GUIDELINES.md      # Frontier design rules, 4-point hardness checklist, residency targets
```

---

## Publishing to Prime Intellect Environments Hub

```bash
# 1. Build and push the offline Foundry base image
docker build -f docker/Dockerfile.foundry -t ghcr.io/badgenius22/antumbra-foundry:0.1.0 .
docker push ghcr.io/badgenius22/antumbra-foundry:0.1.0

# 2. Build the self-contained wheel (bundles all 66 tasks via importlib.resources)
cd adapters/prime_verifiers
uv build --wheel

# 3. Push to Prime Intellect Environments Hub
prime env push
```

## License

MIT
