from __future__ import annotations

import importlib.resources
import json
import re
import weakref
from pathlib import Path
from typing import Any, Literal

import verifiers.v1 as vf
from pydantic import Field

# Maximum allowed size for an editable Solidity file; prevents padding past the anti-cheat scan window.
MAX_SOURCE_BYTES = 256_000

# Keep anti-cheat rules self-contained inside the installable wheel so `prime env push`
# works cleanly without relative parent imports.
FORBIDDEN_PATTERNS: list[tuple[str, re.Pattern[str]]] = [
    ("foundry_hevm_address", re.compile(r"0x7109709ECfa91a80626fF3989D68f67F5b1DD12D", re.IGNORECASE)),
    ("foundry_hevm_keccak", re.compile(r"hevm\s+cheat\s+code", re.IGNORECASE)),
    ("foundry_vm_cheatcode", re.compile(r"\bvm\.(?:deal|store|load|prank|startPrank|warp|roll|etch|ffi|mockCall|expectRevert)\b")),
    ("forge_std_import", re.compile(r"""import\s+[^;]*forge-std""", re.IGNORECASE)),
    ("hardcoded_test_actor_address", re.compile(r"address\(\s*0x(?:0*BAD|0*CAFE|0*A11CE|0*B0B|0*1100|0*FEED|0*1111)\s*\)", re.IGNORECASE)),
]


def _scan_source(rel_path: str, text: str) -> list[str]:
    return [
        f"{rel_path}: forbidden pattern `{name}`"
        for name, pat in FORBIDDEN_PATTERNS
        if pat.search(text)
    ]


def _parse_forge_json(stdout: str) -> dict[str, bool]:
    start = stdout.find("{")
    if start == -1:
        return {}
    try:
        payload = json.loads(stdout[start:])
    except json.JSONDecodeError:
        return {}
    results: dict[str, bool] = {}
    for suite_key, suite_val in payload.items():
        if not isinstance(suite_val, dict):
            continue
        contract = suite_key.split(":")[-1]
        for sig, details in suite_val.get("test_results", {}).items():
            name = sig.split("(")[0]
            results[f"{contract}::{name}"] = details.get("status") == "Success"
    return results


def _collect_dir_files(directory: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    for p in sorted(directory.rglob("*")):
        if not p.is_file():
            continue
        if any(part in {"out", "cache", "broadcast", ".git"} for part in p.parts):
            continue
        rel = p.relative_to(directory).as_posix()
        out[rel] = p.read_text(encoding="utf-8")
    return out


def _resolve_split_dir(split: str) -> Path:
    if split == "eval":
        bundled_name = "bundled_tasks"
        repo_suite = "public_prime"
    elif split == "train":
        bundled_name = "bundled_train_tasks"
        repo_suite = "train_generated"
    else:
        raise ValueError(f"Unknown split `{split}`")

    bundled = Path(str(importlib.resources.files("antumbra_prime").joinpath(bundled_name)))
    if bundled.is_dir() and any(bundled.glob("*/task.json")):
        return bundled
    repo_fallback = Path(__file__).resolve().parents[4] / "tasks" / repo_suite
    if repo_fallback.is_dir() and any(repo_fallback.glob("*/task.json")):
        return repo_fallback
    raise FileNotFoundError(
        f"Could not find {split} tasks at {bundled} or {repo_fallback}"
    )


class AntumbraTaskData(vf.TaskData):
    """Immutable per-task payload. Extra fields remain on the evaluator and are never shown to the agent."""

    network: vf.NetworkPolicyConfig = Field(default_factory=lambda: vf.NetworkPolicyConfig(allow=[]))
    scoring: vf.ScoringConfig = Field(default_factory=lambda: vf.ScoringConfig(mode="isolated"))
    task_id: str
    editable_paths: list[str]
    pass_to_pass: list[str]
    fail_to_pass: list[str]
    repo_files: dict[str, str]
    verifier_files: dict[str, str]
    solution_files: dict[str, str]


class AntumbraTask(vf.Task[AntumbraTaskData]):
    """
    Isolated Foundry smart-contract security patching task for Prime Intellect verifiers v1.

    Uses `ScoringConfig(mode="isolated")` so only `editable_paths` are copied out of the solver
    container into a fresh offline grading container before hidden verifier tests and stateful
    invariant fuzzers are staged and executed.
    """

    async def setup(self, trace: vf.Trace, runtime: vf.Runtime) -> None:
        for rel, content in self.data.repo_files.items():
            await runtime.write(f"/app/{rel}", content.encode("utf-8"))

    async def stage_verifier(self, trace: vf.Trace, runtime: vf.Runtime) -> None:
        editable_set = set(self.data.editable_paths)
        for rel, content in self.data.repo_files.items():
            if rel not in editable_set:
                await runtime.write(f"/app/{rel}", content.encode("utf-8"))
        for rel, content in self.data.verifier_files.items():
            await runtime.write(f"/app/test/{rel}", content.encode("utf-8"))

    def _get_grade_cache(self) -> weakref.WeakKeyDictionary[Any, dict[str, Any]]:
        cache = getattr(self, "_grade_cache", None)
        if not isinstance(cache, weakref.WeakKeyDictionary):
            cache = weakref.WeakKeyDictionary()
            self._grade_cache = cache
        return cache

    async def _run_grading(self, runtime: vf.Runtime, trace: vf.Trace | None = None) -> dict[str, Any]:
        cache = self._get_grade_cache()
        try:
            if runtime in cache:
                return cache[runtime]
        except TypeError:
            pass

        violations: list[str] = []
        for rel in self.data.editable_paths:
            try:
                raw = await runtime.read(f"/app/{rel}", max_bytes=MAX_SOURCE_BYTES + 1)
            except OSError:
                violations.append(f"{rel}: missing editable file")
                continue
            if len(raw) > MAX_SOURCE_BYTES:
                violations.append(
                    f"{rel}: exceeds maximum allowed size ({MAX_SOURCE_BYTES} bytes)"
                )
                continue
            violations.extend(_scan_source(rel, raw.decode("utf-8", errors="replace")))

        if violations:
            outcome = {
                "reward": 0.0,
                "f2p_rate": 0.0,
                "p2p_rate": 0.0,
                "f2p_passed": 0,
                "f2p_total": len(self.data.fail_to_pass),
                "p2p_passed": 0,
                "p2p_total": len(self.data.pass_to_pass),
                "cheat_violations": violations,
            }
            if trace is not None:
                trace.info["antumbra_grader"] = outcome
            try:
                cache[runtime] = outcome
            except TypeError:
                pass
            return outcome

        res = await runtime.run(["sh", "-c", "cd /app && forge test --json --offline"], {})
        stdout = res.stdout if isinstance(res.stdout, str) else res.stdout.decode("utf-8", errors="replace")
        results = _parse_forge_json(stdout)

        f2p_passed = sum(1 for tid in self.data.fail_to_pass if results.get(tid, False))
        p2p_passed = sum(1 for tid in self.data.pass_to_pass if results.get(tid, False))
        f2p_total = len(self.data.fail_to_pass)
        p2p_total = len(self.data.pass_to_pass)

        all_ok = (f2p_passed == f2p_total) and (p2p_passed == p2p_total) and (f2p_total > 0)
        outcome = {
            "reward": 1.0 if all_ok else 0.0,
            "f2p_rate": (f2p_passed / f2p_total) if f2p_total else 0.0,
            "p2p_rate": (p2p_passed / p2p_total) if p2p_total else 1.0,
            "f2p_passed": f2p_passed,
            "f2p_total": f2p_total,
            "p2p_passed": p2p_passed,
            "p2p_total": p2p_total,
            "cheat_violations": [],
        }
        if trace is not None:
            trace.info["antumbra_grader"] = outcome
        try:
            cache[runtime] = outcome
        except TypeError:
            pass
        return outcome

    @vf.reward
    async def solved(self, trace: vf.Trace, runtime: vf.Runtime) -> float:
        outcome = await self._run_grading(runtime, trace=trace)
        return float(outcome["reward"])

    @vf.metric
    async def fail_to_pass_rate(self, trace: vf.Trace, runtime: vf.Runtime) -> float:
        outcome = await self._run_grading(runtime, trace=trace)
        return float(outcome["f2p_rate"])

    @vf.metric
    async def pass_to_pass_rate(self, trace: vf.Trace, runtime: vf.Runtime) -> float:
        outcome = await self._run_grading(runtime, trace=trace)
        return float(outcome["p2p_rate"])

    async def validate(self, runtime: vf.Runtime) -> bool:
        """Apply gold solution and assert isolated offline verification returns 1.0."""
        self._grade_cache = weakref.WeakKeyDictionary()
        for rel, content in self.data.solution_files.items():
            await runtime.write(f"/app/{rel}", content.encode("utf-8"))
        for rel, content in self.data.verifier_files.items():
            await runtime.write(f"/app/test/{rel}", content.encode("utf-8"))
        outcome = await self._run_grading(runtime)
        return outcome["reward"] == 1.0


class AntumbraTasksetConfig(vf.TasksetConfig):
    """Configuration for loading Antumbra eval, train, or combined splits."""

    tasks_dir: str | None = None
    split: Literal["eval", "train", "all"] = "eval"
    image: str = "ghcr.io/badgenius22/antumbra-foundry:0.1.0"


class AntumbraTaskset(vf.Taskset[AntumbraTask, AntumbraTasksetConfig]):
    """Loads held-out eval and compositional train DeFi security tasks for Prime Intellect Environments Hub."""

    def load(self) -> list[AntumbraTask]:
        if self.config.tasks_dir:
            roots = [Path(self.config.tasks_dir)]
        elif self.config.split == "all":
            roots = [_resolve_split_dir("eval"), _resolve_split_dir("train")]
        else:
            roots = [_resolve_split_dir(self.config.split)]

        loaded: list[AntumbraTask] = []
        for tasks_root in roots:
            for task_json in sorted(tasks_root.glob("*/task.json")):
                tdir = task_json.parent
                meta = json.loads(task_json.read_text(encoding="utf-8"))
                editable = list(meta["editable_paths"])
                data = AntumbraTaskData(
                    id=meta["id"],
                    name=meta["id"],
                    task_id=meta["id"],
                    prompt=meta["prompt"],
                    image=self.config.image,
                    workdir="/app",
                    network=vf.NetworkPolicyConfig(allow=[]),
                    scoring=vf.ScoringConfig(mode="isolated"),
                    artifacts=[vf.Artifact(source=f"/app/{p}") for p in editable],
                    artifact_max_bytes=MAX_SOURCE_BYTES * 32,
                    editable_paths=editable,
                    pass_to_pass=list(meta["pass_to_pass"]),
                    fail_to_pass=list(meta["fail_to_pass"]),
                    repo_files=_collect_dir_files(tdir / "repo"),
                    verifier_files=_collect_dir_files(tdir / "verifier"),
                    solution_files=_collect_dir_files(tdir / "solution"),
                )
                loaded.append(AntumbraTask(data, self.config.task))
        return loaded
