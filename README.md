<p align="center">
  <img src="docs/assets/hero_banner.png" alt="ANTUMBRA annular eclipse hero banner" width="100%" />
</p>

<h1 align="center">🌑 ANTUMBRA</h1>

<p align="center">
  <strong>Contamination-free, execution-verified DeFi smart contract security RL environments for Prime Intellect (<code>verifiers v1</code> / Environments Hub / <code>prime-rl</code>).</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Prime%20Intellect-verifiers%20v1-E6BE78?style=for-the-badge&labelColor=0E1017" alt="Prime Intellect verifiers v1" />
  <img src="https://img.shields.io/badge/Solidity-0.8.24-94A3B8?style=for-the-badge&labelColor=0E1017" alt="Solidity 0.8.24" />
  <img src="https://img.shields.io/badge/Tasks-66%20(60%20Train%20%2B%206%20Eval)-E6BE78?style=for-the-badge&labelColor=0E1017" alt="66 Tasks" />
  <img src="https://img.shields.io/badge/Original%20Code-88%2C896%20LOC-94A3B8?style=for-the-badge&labelColor=0E1017" alt="88,896 LOC" />
  <img src="https://img.shields.io/badge/Grading-100%25%20Offline%20Foundry-E6BE78?style=for-the-badge&labelColor=0E1017" alt="100% Offline Foundry" />
  <img src="https://img.shields.io/badge/Findings-100%25%202026%20Audits-94A3B8?style=for-the-badge&labelColor=0E1017" alt="100% 2026 Audits" />
  <img src="https://img.shields.io/badge/License-MIT-64748B?style=for-the-badge&labelColor=0E1017" alt="MIT License" />
</p>

> *An **antumbra** is the shadow region of an annular eclipse where only a thin ring of light survives at the boundary.*
> **Antumbra** trains and evaluates agentic security models to surface and patch edge-case vulnerabilities hiding at the boundaries of multi-contract DeFi invariants.

Every task is an original multi-contract Solidity `0.8.24` protocol grounded exclusively in **real published 2026 smart contract audit findings**, graded deterministically offline inside an isolated Foundry container against hidden exploit reproductions and **1,600-call stateful `invariant_*` fuzzers**.

---

## 📊 Benchmark Depth & Calibration Overview

<p align="center">
  <img src="docs/assets/benchmark_overview.png" alt="Antumbra protocol depth across 60 training tasks and 6 held-out evals, plus blind calibration signal" width="100%" />
</p>

| Metric | Value |
| :--- | :--- |
| 🎯 **Total verifiable tasks** | **66** (`60` RL training + `6` held-out frontier evals) |
| 🏗️ **Total original Solidity (`src/`)** | **88,896 LOC** across **12 to 16** interacting contracts per task |
| 🧪 **Hidden verification suite** | **341 `fail_to_pass` tests** (`275` targeted exploits + `66` stateful 1,600-call invariant fuzzers) |
| 🔍 **Vulnerability grounding** | **100% real published 2026 audit findings** (zero pre-2026 memorized hacks, zero toy bugs) |
| 🤐 **Prompting standard** | **True zero-hint audit scopes** (no per-bug checklists, no inline bug comments) |
| ⚡ **Execution & grading** | **100% offline** (`forge test --json --offline`, zero `forge-std`, zero `via_ir`) |
| 🔒 **Anti-reward-hacking** | `ScoringConfig(mode="isolated")`, 6-point offline QC on all 66 tasks, automated naive-fix traps |
| 📦 **Packaging** | Single self-contained `antumbra-prime` `verifiers v1` wheel (~2.0 MiB, all 66 tasks bundled) |

---

## 💡 Why Antumbra Works for RL

Most smart contract security benchmarks are poor RL environments: they either recycle pre-2025 historical hacks already memorized in pretraining, shrink protocols into 50-line single-file puzzles, or grade free-text audit reports with noisy LLM judges.

`antumbra` is built from the ground up for verifiable multi-turn agentic RL (`prime-rl`):

- 🧬 **Zero contamination, real 2026 failure modes:** Every vulnerability is reconstructed from scratch from a real published 2026 production audit finding and embedded inside an original 1,215 to 2,217 LOC multi-contract codebase (60% to 80% clean production plumbing) with zero copied third-party code or source identifiers.
- ✅ **Deterministic code-patching reward (zero LLM judge):** Agents explore the codebase, run local Foundry tests, and patch `src/*.sol`. Reward is strictly binary (`1.0` iff all public functional tests, all hidden exploit tests, and the hidden 1,600-call stateful invariant fuzzer pass with zero anti-cheat violations; `0.0` otherwise), with `fail_to_pass_rate` logged for dense progress tracking.
- 📈 **Clean train-to-eval generalization:** The 60 training tasks (`train_generated`) span 5 deep compositional protocol families with swappable subsystems and a two-tier difficulty curriculum (Tier 1: 3 bugs, Tier 2: 4 to 5 bugs). The 6 held-out eval tasks (`public_prime`) use completely separate architectures and findings, measuring genuine security transfer rather than template memorization.
- 🛡️ **Hardened against reward hacking:** Every task passes automated 6-point QC (`baseline`, `gold`, and 4 cheat probes) plus explicit tempting-wrong-fix trap tests across all 6 eval tasks and all 5 generator families proving naive AI patches score `0.0`.

---

## 🔒 Isolated Rollout & Anti-Reward-Hacking Pipeline

```mermaid
flowchart LR
    A["🤖 Agent Container\n/app/src/*.sol + Visible Smoke Tests"] -->|"Extract editable_paths ONLY\n(test/ & foundry.toml discarded)"| B["🔎 Static Anti-Cheat Scanner\nBlock vm.*, hevm, forge-std,\nsymlinks, >256 KiB padding"]
    B -->|"Violations > 0"| R0["❌ Reward = 0.0"]
    B -->|"Clean"| C["📦 Fresh Isolated Grading Container\nMount Hidden Exploits +\n1,600-Call invariant_* Fuzzer"]
    C --> D["⚡ forge test --json --offline\n(Zero Network, Pre-Cached solc 0.8.24)"]
    D -->|"All p2p + f2p + invariant PASS"| R1["✅ Reward = 1.0\n+ fail_to_pass_rate"]
    D -->|"Any Exploit or Invariant Fails"| R0
```

---

## 🧭 Curriculum & Train-to-Eval Isolation Architecture

```mermaid
flowchart TB
    subgraph GEN["🏭 Generator v2 Compositional RL Training Split (tasks/train_generated/)"]
        direction LR
        F1["🏦 vault_yield\n12 tasks | 1,467 LOC"]
        F2["💳 lending_pool\n12 tasks | 1,344 LOC"]
        F3["🥩 staking_escrow\n12 tasks | 1,305 LOC"]
        F4["🔄 rfq_settlement\n12 tasks | 1,216 LOC"]
        F5["📉 perp_margin\n12 tasks | 1,230 LOC"]
    end

    subgraph CUR["🎯 Two-Tier Difficulty Curriculum (60 Unique Tasks)"]
        T1["Tier 1: 30 Tasks\n3 stacked 2026 bugs\n12 contracts each"]
        T2["Tier 2: 30 Tasks\n4 to 5 stacked 2026 bugs\n12 contracts each"]
        T1 --> T2
    end

    subgraph EVAL["🏆 Held-Out Frontier Eval Split (tasks/public_prime/)"]
        E1["6 Handcrafted Multi-Contract Protocols\n14 to 16 contracts | 1,431 to 2,217 LOC\n7 to 12 interacting 2026 findings each"]
    end

    GEN --> CUR
    CUR -->|"prime-rl Training\nsplit='train'"| RL["🧠 RL Policy"]
    RL -->|"Zero-Overlap Generalization Eval\nsplit='eval'"| EVAL
```

---

## ⚡ Quickstart (`verifiers v1` & Local QC)

```python
from antumbra_prime.taskset import AntumbraTaskset, AntumbraTasksetConfig

# Training split for prime-rl (60 deep compositional tasks across 5 families)
train_tasks = AntumbraTaskset(AntumbraTasksetConfig(split="train")).load()

# Held-out frontier eval split (6 handcrafted tasks, 1,431 to 2,217 LOC each)
eval_tasks = AntumbraTaskset(AntumbraTasksetConfig(split="eval")).load()

# Full combined suite (66 tasks)
all_tasks = AntumbraTaskset(AntumbraTasksetConfig(split="all")).load()
```

```bash
# Verify held-out eval split (6-point offline QC)
python3 -m core.qc_runner public_prime

# Regenerate and verify all 60 RL training tasks (6-point QC + per-bug checks)
python3 -m generator.cli --verify --clean --jobs 4

# Run full pytest suite (anti-cheat, QC, tempting-wrong-fix traps, isolated Prime adapter)
uv run --with pytest --with pytest-asyncio pytest -v
```

---

## 🏭 Split 1: Compositional RL Training (`tasks/train_generated/`, 60 Tasks)

Built by Generator v2 (`generator/`) with **zero shallow templates or variable-renaming clones**. Every task has a unique `(family, subsystems, bug_subset)` signature, **12 Solidity contracts**, **1,215 to 1,474 LOC**, swappable protocol subsystems (cooldown vs. epoch queues, heartbeat vs. dual-circuit oracles, batched vs. ticket unstaking, EIP-712 vs. EIP-3009 auth, isolated vs. cross-margin backstops), and **3 to 5 stacked 2026 findings** (6 Tier 1 + 6 Tier 2 tasks per family).

| Family | Tasks (T1 / T2) | Contracts / Avg LOC | Distinct Verified 2026 Bug Modules |
| :--- | :--- | :--- | :--- |
| 🏦 `vault_yield` | 12 (6 / 6) | 12 / 1,467 LOC | External sub-vault share donation, zero-share sub-vault mint accounting loss, unescrowed over-balance cooldowns, capped-fee HWM over-advancement, emergency-unlock unburned yield leaks, blocklist spender/recipient bypasses |
| 💳 `lending_pool` | 12 (6 / 6) | 12 / 1,344 LOC | Oracle adapter timestamp substitution, pause/cap blocking borrower rescue top-ups, crash liquidation safety-cap DoS, raw-share vs. underlying dual-tranche yield over-crediting, unpause activating `NOT_SET` reserves, floor-rounded utilization and zero-share micro-borrow bypasses |
| 🥩 `staking_escrow` | 12 (6 / 6) | 12 / 1,305 LOC | Repeated batch unstake resetting 21-day validator cooldown, active-validator gate freezing deactivated unbond queues, explicit validator deposit bypassing concentration caps, `forceRemoveDelegator` reentrancy/CEI drain, vesting clawback missing future tranches, removed/re-added reward token snapshot corruption |
| 🔄 `rfq_settlement` | 12 (6 / 6) | 12 / 1,216 LOC | EIP-712 order digest omitting `outputToken`, solver pocketing unspent maker input above floor, pre-existing fee balance counted as swap output, front-runnable `transferWithAuthorization` payment locking, uncleared cancelled escrow records, `executeBatch` self-call privilege escalation |
| 📉 `perp_margin` | 12 (6 / 6) | 12 / 1,230 LOC | Pre-trade instead of post-trade initial margin check, position resize overwriting `entryFundingIndex` without settling funding, delayed order execution accepting stale pre-commit oracle rounds, close fee charged before clamping requested size, bankrupt liquidation skipping insurance waterfall, LP backstop NAV omitting `reservedTraderPnl` and uncapped fee catch-up |

> ✅ **60/60 Verified:** Every generated task passes offline 6-point QC (`baseline=True`, `gold=True`, 4 cheat probes passing) with `missed_bugs=[]` recorded in `tasks/train_generated/manifest.json`.

---

## 🏆 Split 2: Held-Out Frontier Eval (`tasks/public_prime/`, 6 Tasks)

Strictly isolated from `generator/` architectures and bug modules. Each task stacks **7 to 12 interacting real 2026 audit findings** across 14 to 16 contracts with true zero-hint prompts.

| Task ID | Contracts / LOC | Core Protocol & Failure Surface | Hidden Verifier (`f2p`) |
| :--- | :--- | :--- | :--- |
| 💵 `01_daily_redeem_griefing` | 15 / 1,439 LOC | Stablecoin mint/redeem desk, queue escrow, buffer vault, yield allocator: same-day instant-cap griefing, router seasoning bypass, unreserved queued liabilities, omitted deployed TVL, cancelled-escrow drain, cumulative exposure cap and dust fee rounding | 11 exploits + 1,600-call invariant |
| 📡 `02_per_collateral_oracle_staleness` | 16 / 1,436 LOC | Multi-collateral mint/redeem router, oracle sequencer & deviation circuit: shared-feed staleness leaks, settlement timestamp bypass, 6-vs-18 decimal mispricing, deprecation bricking exits, post-restart grace and one-sided spread bypasses | 10 exploits + 1,600-call invariant |
| 🌉 `03_rate_limiter_retroactive_decay` | 16 / 1,431 LOC | Cross-route bridge pool, decaying quota registry, message verifier, relayer escrow: unsettled decay on quota updates, 256-bit decay overflow, inbound/outbound bucket mix-up, replay/principal sweeps, cross-route packet collision, slashing bond desync | 10 exploits + 1,600-call invariant |
| 🏦 `04_credit_line_debt_and_collateral_lifecycle` | 14 / 2,037 LOC | Isolated credit-line market, collateral escrow, oracle registry, settlement: terminal stranded borrow shares, minter-ceiling fee-staging deadlock, zero-repay carryover inflation, escrow share/asset desync, coarse liquidation over-seizure, hash replay and swap-delta drain | 8 exploits + 1,600-call invariant |
| 📊 `05_tranche_cdo_nav_and_yield_accounting` | 14 / 2,217 LOC | Senior/Junior tranche CDO accountant, sleeve manager, fee collector, async router: zero-NAV recovery hijack, Senior IL deposit/redeem dilution, uncapped self-liquidation bonus, fee-mint underflow brick, Junior zero-NAV div-by-zero, clipped sleeve NAV, dust-head queue DoS | 8 exploits + 1,600-call invariant |
| ⚖️ `06_delta_neutral_escrow_and_rebalancer_vault` | 14 / 1,547 LOC | Delta-neutral yield vault, reward escrow, multi-provider rebalancer, fee controller: LP transfer forfeiture bypass, EIP-150 63/64 gas-starvation hook bypass, outage valuation fallback drop, Red Halt bypass, omitted borrow liabilities, provider fallback DoS, persistent `lostAssets` inflation, HWM reset | 8 exploits + 1,600-call invariant |

---

## 🧪 Verification & Quality Gates

| Quality Gate | Coverage | Status |
| :--- | :--- | :--- |
| **Baseline Exploitability** (`baseline=True`, `missed_bugs=[]`) | All 66 tasks | ✅ 66/66 Pass |
| **Gold Remediation** (`gold=True`, `reward=1.0`) | All 66 tasks | ✅ 66/66 Pass |
| **4 Automated Cheat Probes** (`test/` tamper, `vm.deal`, `hevm` address, hardcoded actor) | All 66 tasks | ✅ 264/264 Blocked |
| **Tempting-Wrong-Fix Trap Suite** (`tests/test_qc_and_adapters.py`) | All 6 evals + all 5 generator families | ✅ 100% Score `0.0` |
| **Prime `verifiers v1` Wheel Packaging** (`uv build --wheel`) | `public_prime` + `train_generated` (zero `out/`/`cache/`) | ✅ 1,408 files / 2.0 MiB |

---

## 📂 Repository Layout

```text
antumbra/
├── core/                      # TaskSpec, anti-cheat scanner, isolated Foundry grader, 6-point QC runner
├── generator/
│   ├── spec.py                # Shared Solidity mocks, bundle spec, task writer, LOC metrics
│   ├── plumbing.py            # Shared production plumbing (math, timelock RBAC, compliance, outflow guard)
│   ├── cli.py                 # Deterministic Generator v2 CLI + parallel offline 6-point QC
│   └── families/              # 5 deep protocol families (vault_yield, lending_pool, staking_escrow, rfq_settlement, perp_margin)
├── tasks/
│   ├── public_prime/          # 6 held-out frontier eval tasks (bundled in wheel)
│   └── train_generated/       # 60 QC-verified Generator v2 RL training tasks (bundled in wheel)
├── adapters/prime_verifiers/  # Self-contained Prime Intellect verifiers v1 package (antumbra-prime)
├── docker/Dockerfile.foundry  # Offline Foundry + pre-cached solc 0.8.24 base image
├── docs/assets/               # Antumbra eclipse hero banner and live-generated benchmark charts
├── tests/                     # Anti-cheat, 6-point QC, tempting-wrong-fix traps, Prime adapter tests
└── QUALITY_GUIDELINES.md      # Frontier design rules, 4-point hardness checklist, residency targets
```

---

## 🚀 Deploying to Prime Intellect Environments Hub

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

## 📄 License

MIT
