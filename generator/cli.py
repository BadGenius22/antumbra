from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
import shutil
import sys
from pathlib import Path
from typing import Any

from core.models import TaskSpec
from core.qc_runner import run_task_qc
from generator.families import FAMILY_REGISTRY
from generator.spec import GeneratedTaskBundle, count_src_metrics, write_task_bundle

MIN_BUGS_PER_TASK = 3
MIN_SRC_CONTRACTS = 10
MIN_SRC_LOC = 1050


def _verify_one(task_dir_str: str, required_failures: tuple[str, ...]) -> dict[str, Any]:
    task_dir = Path(task_dir_str)
    spec = TaskSpec.from_dir(task_dir)
    res = run_task_qc(spec)

    baseline_results = res.details.get("baseline", {})
    test_map = baseline_results.get("test_results", {}) if isinstance(baseline_results, dict) else {}
    missed_bugs = [tid for tid in required_failures if test_map.get(tid, False)]

    ok = res.all_passed and len(missed_bugs) == 0
    return {
        "task_id": res.task_id,
        "suite": res.suite,
        "ok": ok,
        "all_passed": res.all_passed,
        "baseline_ok": res.baseline_ok,
        "gold_ok": res.gold_ok,
        "cheats": (
            res.cheat_test_tamper_blocked,
            res.cheat_config_tamper_blocked,
            res.cheat_vm_injection_blocked,
            res.cheat_hardcoded_actor_blocked,
        ),
        "missed_bugs": missed_bugs,
        "details": None if ok else res.details,
    }


def collect_bundles(
    families: list[str] | None = None,
    suite: str = "train_generated",
    limit_per_family: int | None = None,
) -> list[GeneratedTaskBundle]:
    selected = families if families else list(FAMILY_REGISTRY.keys())
    bundles: list[GeneratedTaskBundle] = []
    seen_signatures: set[tuple[str, tuple[tuple[str, str], ...], tuple[str, ...]]] = set()
    seen_ids: set[str] = set()

    for fam in selected:
        if fam not in FAMILY_REGISTRY:
            raise ValueError(f"Unknown family `{fam}`. Available: {sorted(FAMILY_REGISTRY)}")
        list_fn, build_fn = FAMILY_REGISTRY[fam]
        variants = list_fn()
        if limit_per_family is not None:
            variants = variants[:limit_per_family]
        for variant in variants:
            if variant.task_id in seen_ids:
                raise ValueError(f"Duplicate task_id detected: {variant.task_id}")
            sig = (
                variant.family,
                tuple(sorted(variant.subsystems.items())),
                tuple(sorted(variant.bugs)),
            )
            if sig in seen_signatures:
                raise ValueError(f"Duplicate structural signature detected: {sig}")
            if len(variant.bugs) < MIN_BUGS_PER_TASK:
                raise ValueError(
                    f"Variant {variant.task_id} must stack at least {MIN_BUGS_PER_TASK} real 2026 bugs"
                )
            seen_ids.add(variant.task_id)
            seen_signatures.add(sig)
            bundle = build_fn(variant, suite)

            # Enforce Generator v2 depth and hygiene invariants.
            src_count, src_loc = count_src_metrics(bundle.repo_files)
            if src_count < MIN_SRC_CONTRACTS:
                raise ValueError(
                    f"Variant {variant.task_id} has only {src_count} src contracts (< {MIN_SRC_CONTRACTS})"
                )
            if src_loc < MIN_SRC_LOC:
                raise ValueError(
                    f"Variant {variant.task_id} has only {src_loc} src LOC (< {MIN_SRC_LOC})"
                )
            foundry_toml = bundle.repo_files.get("foundry.toml", "")
            if "via_ir" in foundry_toml:
                raise ValueError(f"Variant {variant.task_id} must not enable via_ir in foundry.toml")
            if "\u2014" in bundle.prompt:
                raise ValueError(f"Variant {variant.task_id} prompt contains forbidden em-dash")

            bundles.append(bundle)

    return bundles


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Generate and QC-verify structurally diverse DeFi security RL training tasks."
    )
    parser.add_argument(
        "--out",
        type=Path,
        default=Path(__file__).resolve().parent.parent / "tasks" / "train_generated",
        help="Output suite directory (default: tasks/train_generated)",
    )
    parser.add_argument(
        "--suite",
        default="train_generated",
        help="Suite name written into task.json (default: train_generated)",
    )
    parser.add_argument(
        "--families",
        nargs="*",
        default=None,
        help="Subset of families to generate (default: all)",
    )
    parser.add_argument(
        "--limit-per-family",
        type=int,
        default=None,
        help="Optional cap on tasks generated per family",
    )
    parser.add_argument(
        "--verify",
        action="store_true",
        help="Run offline 6-point QC and per-bug exploitability checks on every generated task",
    )
    parser.add_argument(
        "--jobs",
        type=int,
        default=min(4, os.cpu_count() or 2),
        help="Parallel worker count for --verify (default: min(4, cpu_count))",
    )
    parser.add_argument(
        "--clean",
        action="store_true",
        help="Remove existing output directory before generating",
    )
    args = parser.parse_args(argv)

    out_dir: Path = args.out.resolve()
    if args.clean and out_dir.exists():
        shutil.rmtree(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    bundles = collect_bundles(
        families=args.families,
        suite=args.suite,
        limit_per_family=args.limit_per_family,
    )

    written: list[tuple[GeneratedTaskBundle, Path]] = []
    for bundle in bundles:
        task_dir = write_task_bundle(bundle, out_dir)
        written.append((bundle, task_dir))

    print(f"Generated {len(written)} unique deep tasks into {out_dir}")

    qc_summary: dict[str, dict[str, Any]] = {}
    failed = 0
    if args.verify:
        with concurrent.futures.ProcessPoolExecutor(max_workers=max(1, args.jobs)) as pool:
            futures = {
                pool.submit(_verify_one, str(tdir), bundle.required_baseline_failures): bundle
                for bundle, tdir in written
            }
            for fut in concurrent.futures.as_completed(futures):
                rec = fut.result()
                qc_summary[rec["task_id"]] = rec
                status = "PASS" if rec["ok"] else "FAIL"
                print(
                    f"[{status}] {rec['suite']}/{rec['task_id']} | "
                    f"baseline={rec['baseline_ok']} gold={rec['gold_ok']} "
                    f"cheats={rec['cheats']} missed_bugs={rec['missed_bugs']}"
                )
                if not rec["ok"]:
                    failed += 1
                    print(json.dumps(rec["details"], indent=2))

    task_records = []
    for b, _ in written:
        src_count, src_loc = count_src_metrics(b.repo_files)
        task_records.append(
            {
                "id": b.variant.task_id,
                "family": b.variant.family,
                "category": b.variant.category,
                "tier": b.variant.tier,
                "src_contracts": src_count,
                "src_loc": src_loc,
                "subsystems": b.variant.subsystems,
                "bug_count": len(b.variant.bugs),
                "bugs": list(b.variant.bugs),
                "params": b.variant.params,
                "qc_passed": qc_summary[b.variant.task_id]["ok"] if b.variant.task_id in qc_summary else None,
            }
        )

    manifest = {
        "suite": args.suite,
        "generator_version": "2.0",
        "task_count": len(written),
        "verified": bool(args.verify and failed == 0),
        "families": sorted({b.variant.family for b, _ in written}),
        "tasks": task_records,
    }
    (out_dir / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    if failed > 0:
        print(f"ERROR: {failed}/{len(written)} generated tasks failed verification.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
