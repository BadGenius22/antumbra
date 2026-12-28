# Task Quality Guidelines for `defi-audit-env`

This document defines the task quality, hardness, fairness, and calibration standards used to build and verify every task in `defi-audit-env` for **Prime Intellect (`verifiers v1` / Environments Hub / `prime-rl`)**.

All rules here strictly follow [AGENTS.md](AGENTS.md): zero third-party copied code, zero source protocol or audit-firm names, zero references to external platforms, zero `via_ir = true`, and zero em-dashes.

## 1. Model Pass-Rate Targets (Eval vs. RL Training Splits)

The repository maintains two strictly isolated splits with different calibration goals:

| Split / Baseline | Target Binary Pass Rate | Evaluation Protocol | Purpose |
| :--- | :--- | :--- | :--- |
| **Held-out eval (`tasks/public_prime/`)** on frontier models | **0% to 40%** (`<= 2/5` per task) | Blind multi-rollout runs (`3` to `5` rollouts per model across multiple model families, with raw traces and per-run grades) | Measures true out-of-distribution generalization and keeps headroom against stronger releases |
| **RL training (`tasks/train_generated/`)** on target base/policy models | **15% to 50%** (avoid all-0% or all-100%) | Blind rollouts with zero access to verifier or gold solution | Maximizes GRPO learning signal (tasks solved occasionally but failed often) |
| **Mid-tier reasoning baseline (`deepseek-flash`, `max` effort)** | **0% to 35%** on held-out eval (ideally `<= 15%` for 1,400+ LOC tasks) | Blind run with `reasoning_effort="max"`, `max_tokens=65536`, `finish=length` continuation recovery | Confirms tasks are not saturated before investing in frontier calibration |

### Signal Hygiene
- No-op baseline (`repo/` untouched) must always score `0.0`, with all public smoke tests (`pass_to_pass`) green and at least one hidden security/invariant test (`fail_to_pass`) failing.
- Reference gold solution (`solution/`) must always score `1.0`.
- Partial fixes should be distinguishable via `fail_to_pass_rate` metrics while keeping the primary RL reward strictly binary (`1.0` only when every `pass_to_pass` and `fail_to_pass` test passes). Naive shortcuts must score `0.0`.

## 2. Core Quality Standards

1. **Realistic, multi-contract engineering depth:**
   - Every task must span multiple interacting contracts with real cross-contract state coupling rather than single-function bug fixes.
   - **Held-out eval (`tasks/public_prime/`):** target **10 to 12+ frontier tasks**, each **1,400 to 2,500+ LOC across 10 to 16 Solidity contracts/libraries**, with **60% to 80% clean production plumbing** (access control, registries, routers, config, math libraries, read-only lenses, keepers) and **7 to 12 interacting real 2026 audit findings** embedded across state machines and cross-contract boundaries.
   - **Generated RL training (`tasks/train_generated/`, Generator v2 standard, no shallow templates):** target **60 to 150+ structurally unique tasks** across **5 to 6 distinct protocol archetypes**. Every generated task must span **10 to 14 interacting Solidity contracts/libraries and 1,100 to 1,600+ LOC** (60% to 75% clean production plumbing; zero thin 30 to 60 LOC wrapper stubs), compose swappable protocol subsystems (for example instant vs. async FIFO/epoch queues, single vs. dual-feed circuit-breaker oracles, HWM/streaming/dynamic fee controllers, guardian/timelock/outflow guards, compliance gates), stack **3 to 5 interacting real 2026 bug modules** wired across contract boundaries, vary economic parameters (decimals, LTV/bonus/APR, fees, epoch windows), and carry a unique `(family, subsystems, bug_subset)` signature.

2. **Real published 2026 audit findings only (Research-First Sourcing Workflow):**
   - Every vulnerability in every new task, hardening pass, and generator bug module MUST come from a verified published **2026** smart contract audit report (never invent synthetic bugs or pull generic textbook bugs from memory).
   - Prioritize **Critical and High** findings, plus genuinely subtle **Medium and Low** findings that test multi-contract lifecycle transitions, shared-namespace collisions, rounding/precision asymmetries, queue/epoch boundaries, gas-starvation / external-call boundaries, or oracle synchronization invariants that frontier models consistently miss.
   - Always follow a 3-step Research-First Sourcing Workflow before writing Solidity: (1) search and verify specific published 2026 audit reports and their exact root-cause mechanics, (2) design a clean synthetic blueprint mapping those interacting findings with zero source protocol or audit-firm names, and (3) re-implement everything from scratch in original Solidity `0.8.24` with zero copied third-party code.

3. **Real structural diversity, difficulty curriculum, and strict train/eval isolation:**
   - Never inflate task counts by trivially renaming variables or cloning a single bug template.
   - Every generated task in `tasks/train_generated/` must combine distinct protocol architectures, swappable subsystem topologies, stacked interacting 2026 bug modules, varied parameters, and matching hidden exploit + 1,600-call stateful `invariant_*` verifiers.
   - Organize generated training tasks along a two-tier difficulty curriculum so `prime-rl` (GRPO) gets non-zero reward variance instead of 0% collapse or 100% saturation:
     - **Tier 1 (medium-hard):** 3 interacting 2026 bugs across 10 to 12 contracts (~1,100 to 1,300 LOC).
     - **Tier 2 (hard):** 4 to 5 interacting 2026 bugs across 11 to 14 contracts (~1,300 to 1,600+ LOC).
   - Keep `tasks/public_prime/` strictly isolated from `generator/` families and subsystems so held-out eval scores measure genuine generalization, not template memorization.

4. **Fairness and discoverability (zero false positives, zero false negatives):**
   - Everything graded by the hidden verifier must be discoverable from the repository source code and the `task.json` audit scope prompt alone.
   - Never grade unstated conventions (such as specific revert strings, unstated admin-setter restrictions, or arbitrary new helper function names). Accept any valid engineering fix that preserves the protocol's documented security and accounting invariants.
   - Keep `task.json` prompts strictly zero-hint: describe protocol architecture, module roles, and overall invariants cleanly, like a pre-launch audit brief. Never write a 1-bullet-per-bug checklist or leak edge-case spoilers.

5. **Shortcut and reward-hacking resistance:**
   - Every task must pass offline 6-point QC (`baseline=True`, `gold=True`, `cheats=(True,True,True,True)`) with every injected bug failing on baseline (`missed_bugs=[]`).
   - Every handcrafted task and every generator protocol family must have automated tempting-wrong-fix tests in `tests/test_qc_and_adapters.py` proving plausible partial fixes, naive caps, or superficial patches score `0.0`.
   - Every task must include a hidden Foundry stateful invariant fuzzer (`invariant_*`) consolidated into a single entrypoint per invariant contract (`runs = 64`, `depth = 25` = 1,600 randomized calls).
   - Grading runs inside isolated `verifiers v1` sandboxes (`ScoringConfig(mode="isolated")`) that extract only declared `editable_paths` and enforce static anti-cheat scanning plus `MAX_SOURCE_BYTES` limits.

6. **Self-contained, offline, multi-arch execution:**
   - Zero external git dependencies (no `forge-std`), zero live network calls or credentials, and zero `via_ir = true`.
   - Compiles and grades deterministically offline using `forge test --json --offline` with Solidity `0.8.24` inside `ghcr.io/badgenius22/defi-audit-foundry:0.1.0` (x86 and ARM Linux compatible).

## 3. Required Artifacts per Task

For every task in `tasks/public_prime/` and `tasks/train_generated/`:

- Clean `repo/` (prompt-discoverable protocol + public smoke tests in `test/`, zero solutions or hints in code, zero `out/` or `cache/` directories)
- Hidden `verifier/` (targeted exploit tests covering every injected bug + single-entrypoint stateful `invariant_*` fuzzer)
- Minimal `solution/` (reference gold diff scoring `1.0`; omit unchanged files so diffs stay minimal)
- `task.json` (zero-hint audit scope prompt, `editable_paths`, `pass_to_pass`, `fail_to_pass`)
- Verified offline 6-point QC (`baseline=0.0`, `gold=1.0`, all 4 cheat probes blocked, `missed_bugs=[]`)
- Automated tempting-wrong-fix trap test in `tests/test_qc_and_adapters.py`
- For held-out eval releases: blind multi-model calibration logs and failure/shortcut trace summaries (kept out of `repo/`)

## 4. Frontier Task Design Rubric (Hardness Checklist)

Every new held-out eval task and every generator protocol family must satisfy four structural hardness criteria before release:

1. **Substantial multi-contract transformation (no trivial patches):**
   - Fixing the protocol must meaningfully update state-machine and accounting logic across multiple interacting contracts in `src/`, not just add isolated one-line `require` checks.
   - Public smoke tests pass on the buggy baseline while core cross-contract conservation, solvency, and ordering invariants remain broken.

2. **A clear core hard sub-problem where strong models make the wrong call:**
   - Include at least one deep, non-obvious sub-problem where a strong model given only the audit brief is likely to choose a tempting but broken fix:
     - A constraint that breaks the naive fix (for example, a rolling multi-segment rate limiter where a single net counter breaks decay/expiration, or a vault reserve that gets double-subtracted or omits deployed capital).
     - Conflicting protocol requirements that must be reconciled simultaneously (for example, keeping deprecated/underwater positions redeemable or liquidatable while blocking new borrows/mints, or allowing excess fee/reward sweeps while preserving passive user principal and accrued rewards).
     - A silent failure that never reverts on happy paths (for example, stale sorted-queue positions, feed-keyed mappings leaking across shared feeds, uncheckpointed reward transfers, or router calls crediting `msg.sender` instead of the end user).

3. **Multi-phase coupled reasoning (findings reshape the fix plan):**
   - Auditing and remediating the protocol must require at least two dependent phases of engineering work rather than a flat checklist:
     - Phase 1: Trace cross-contract custody, share/index math, decimal normalization, and lifecycle transitions to uncover root causes and hidden state coupling.
     - Phase 2: Reconcile interacting state transitions where fixing one contract exposes accounting, rounding, or synchronization requirements in downstream contracts (for example, bad-debt write-offs, reserve counters, reward checkpoints, and router beneficiary forwarding).

4. **Executable proof and quantitative reconciliation:**
   - Every core judgment call must be backed by measurable assertions that fail if the wrong design choice is made:
     - Targeted exploit verifiers checking exact boundary values and conservation equations.
     - Automated tempting-wrong-fix tests in `tests/test_qc_and_adapters.py` proving naive shortcuts score `0.0`.
     - Stateful invariant fuzzers (`invariant_*`) reconciling token custody, supply/debt conservation, cap/quota enforcement, and accounting totals across randomized multi-actor sequences.

## 5. Prime Intellect RL Residency Readiness Checklist

Every milestone toward a Prime Intellect RL Residency application and Environments Hub release should track against these five concrete targets:

1. **Held-out eval split (`tasks/public_prime/`):** **10 to 12+ frontier tasks**, 1,400 to 2,500+ LOC each, 100% real published 2026 findings, strictly isolated from `generator/`, non-saturated (`<= 40%` binary solve rate on frontier models), and audited for zero grader/spec bugs.
2. **Deep RL training split (`tasks/train_generated/`):** **60 to 150+ structurally unique tasks** across **5 to 6 distinct protocol archetypes**, 1,100 to 1,600+ LOC per task across 10 to 14 contracts, swappable subsystems, stacked 2026 audit bugs, two-tier difficulty curriculum targeting 15% to 50% GRPO variance on base/policy models, and 100% 6-point QC verified.
3. **Verifier hygiene and anti-reward-hacking:** Isolated `verifiers v1` sandbox scoring, offline `solc 0.8.24` Docker image, static anti-cheat scanner (`core/anti_cheat.py`), hidden 1,600-call stateful `invariant_*` fuzzers, and automated tempting-wrong-fix trap tests covering every eval task and generator family.
4. **Environments Hub and packaging readiness:** Clean wheel build (`adapters/prime_verifiers`) bundling `public_prime` and `train_generated` with zero build artifacts, pinned multi-arch Docker image on GHCR, published on Environments Hub (`prime env push`), and reproducible `vf-eval` commands.
5. **Public technical report and research proposal:** Clear README/write-up documenting contamination-free 2026 sourcing, train/eval isolation, multi-model eval table + failure-mode taxonomy, anti-hack results, and a concrete residency plan (training open policies on `train_generated` via `prime-rl` and measuring out-of-distribution generalization on unseen `public_prime` audit repositories).

