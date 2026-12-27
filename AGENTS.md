# Agent Guidelines for `defi-audit-env`

This repository hosts contamination-free DeFi smart contract security RL tasks and an isolated Foundry grading harness for **Prime Intellect (`verifiers v1` / Environments Hub)**.

Follow these rules on every change or new task in this repository. For the full pass-rate targets, fairness rules, and 4-point hardness checklist, see [QUALITY_GUIDELINES.md](QUALITY_GUIDELINES.md).

## 1. Task Design Standards (Start Hard From Day One)

- **HARD RULE - Real published 2026 audit findings only (zero exceptions):** Every single vulnerability in every new task and every hardening pass MUST come from a real published **2026** smart contract audit report (verified via live research before writing code; never invent synthetic bugs). Prioritize **Critical and High** findings, plus genuinely subtle **Medium and Low** findings that test multi-contract lifecycle transitions, shared-namespace collisions, rounding/precision asymmetries, queue/epoch boundaries, or oracle synchronization invariants that frontier models consistently miss. Follow a strict **Research-First Sourcing Workflow**: (1) search and verify specific published 2026 audit findings first, (2) map the verified interacting findings into an original synthetic architecture stripped of source names, and (3) re-implement everything from scratch in Solidity `0.8.24` with zero copied third-party code and zero source protocol or audit-firm names anywhere in the repo.
- **HARD RULE - Real structural diversity only (never fake clones):** Never inflate task counts by trivially renaming variables or cloning a single bug template. Every generated training task MUST combine genuinely distinct protocol architectures, stacked real 2026 vulnerability modules (2 to 4 interacting bugs per repo), varying economic/accounting parameters (decimals, fee/rounding modes, routers, collateral/liquidation regimes), and matching hidden exploit + stateful `invariant_*` verifiers, and MUST pass automated offline 6-point QC (`baseline=True`, `gold=True`, `cheats=(True,True,True,True)`). Keep the held-out eval split (`tasks/public_prime/`) strictly isolated from generator templates so eval scores measure real generalization.
- **Multi-contract architecture:** Every task must span multiple interacting contracts with realistic cross-contract state coupling. For frontier-grade held-out eval tasks, target 1,400 to 2,500+ LOC across 10 to 16 contracts/libraries where 60% to 80% is clean production plumbing.
- **Stack real interacting traps:** Include secondary bugs and tempting-shortcut traps (for example naive net-flow capping, feed-keyed mappings that leak across shared feeds, duplicate validation paths, or 512-bit overflow edge cases) rather than empty stub giveaways.
- **Never use `via_ir = true`:** Always split large Solidity functions into clean internal helpers to avoid stack-too-deep errors. Never enable `via_ir = true` in `foundry.toml`.
- **True zero-hint prompts:** Write `task.json` prompts as high-level audit scopes or operational summaries stating protocol architecture and overall invariants. Never give a 1-bullet-per-bug checklist or slip parenthetical edge-case spoilers into prompts.
- **Offline determinism + stateful fuzzing:** Use zero external git dependencies (no `forge-std`). All tests must compile and run cleanly with `forge test --offline` using Solidity `0.8.24`, combining targeted exploit verifiers with hidden Foundry stateful invariant fuzzers (`invariant_*`).

## 2. Verification & Calibration Requirements

Before committing or pushing any new or modified task:

1. **6-point QC:** Run `python3 -m core.qc_runner` and confirm `baseline=True gold=True cheats=(True,True,True,True)` on every task.
2. **Full pytest suite + trap checks:** Run `pytest -v`. Every new task must include at least one automated tempting-wrong-fix test in `tests/test_qc_and_adapters.py` proving naive AI shortcuts score `0.0`.
3. **Wheel packaging check:** Verify `uv build --wheel` inside `adapters/prime_verifiers` cleanly bundles all `tasks/public_prime/` Solidity files and `task.json` specs.
4. **Blind empirical calibration:** Stage clean `repo/` copies (no `solution/`, `verifier/`, or `task.json`) in a temp directory, run blind calibration with `deepseek-flash` (`reasoning_effort="max"`, `max_tokens=65536`, `finish=length` continuation recovery), inspect every failure to confirm genuine security/math misses rather than unclear specs, and remove the temp directory afterward.

## 3. Repository Hygiene & Style

- **Strict scope:** Keep this repository strictly focused on Prime Intellect (`verifiers v1`). Never include references to other RL platforms, private client work, employer names, or real source protocol/audit-firm names.
- **Plain English, no em-dashes:** Keep READMEs, docs, and prompts in plain, direct English with zero em-dashes.
- **Pre-push check:** Run a leak scan across all tracked files before pushing to `origin main`.
