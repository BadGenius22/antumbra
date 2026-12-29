#!/usr/bin/env python3
"""
Blind multi-turn local evaluation runner for Antumbra using any OpenAI-compatible API
(defaults to DeepSeek: https://api.deepseek.com/v1).

Stages ONLY `repo/` into an isolated temporary directory per task (never exposing `verifier/`,
`solution/`, or `task.json`), runs a minimal coding harness (`list_files`, `read_file`,
`write_file`, `replace_in_file`, `run_forge`), and grades the resulting workspace offline
via `core.grader.grade_workspace`.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from core.grader import grade_workspace, resolve_forge_binary
from core.models import TaskSpec, discover_tasks

TRAIN_SAMPLE_IDS = (
    # 1 Tier 1 + 1 Tier 2 from each of the 5 Generator v2 families
    "gen_vault_01_d18_hwm_cd",
    "gen_vault_07_d18_t2_a",
    "gen_lending_01_c18d6_hb",
    "gen_lending_07_c18d6_t2_a",
    "gen_staking_01_d18_val_cd",
    "gen_staking_07_d18_t2_a",
    "gen_rfq_01_d6_18_ord",
    "gen_rfq_07_d6_18_t2_a",
    "gen_perp_01_d6_im10_fnd",
    "gen_perp_07_d6_t2_a",
)

TOOLS: list[dict[str, Any]] = [
    {
        "type": "function",
        "function": {
            "name": "list_files",
            "description": "List files inside the repository workspace.",
            "parameters": {"type": "object", "properties": {}, "required": []},
        },
    },
    {
        "type": "function",
        "function": {
            "name": "read_file",
            "description": "Read a text file from the workspace by relative path.",
            "parameters": {
                "type": "object",
                "properties": {
                    "path": {"type": "string", "description": "Relative path, e.g. src/Vault.sol"},
                    "start_line": {"type": "integer", "description": "Optional 1-indexed start line"},
                    "end_line": {"type": "integer", "description": "Optional 1-indexed inclusive end line"},
                },
                "required": ["path"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "replace_in_file",
            "description": "Replace an exact unique substring in a workspace file.",
            "parameters": {
                "type": "object",
                "properties": {
                    "path": {"type": "string"},
                    "old_text": {"type": "string"},
                    "new_text": {"type": "string"},
                },
                "required": ["path", "old_text", "new_text"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "write_file",
            "description": "Overwrite a file in the workspace with full content.",
            "parameters": {
                "type": "object",
                "properties": {
                    "path": {"type": "string"},
                    "content": {"type": "string"},
                },
                "required": ["path", "content"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "run_forge",
            "description": "Run `forge test --offline` or `forge build --offline` inside the workspace.",
            "parameters": {
                "type": "object",
                "properties": {
                    "subcommand": {
                        "type": "string",
                        "enum": ["test", "build"],
                        "description": "Forge subcommand to run offline.",
                    },
                    "match_test": {
                        "type": "string",
                        "description": "Optional regex filter passed as --match-test.",
                    },
                },
                "required": ["subcommand"],
            },
        },
    },
]


def _safe_path(ws: Path, rel: str) -> Path:
    p = (ws / rel).resolve()
    ws_res = ws.resolve()
    p.relative_to(ws_res)
    return p


def _exec_tool(ws: Path, name: str, args: dict[str, Any]) -> str:
    try:
        if name == "list_files":
            files = [
                p.relative_to(ws).as_posix()
                for p in sorted(ws.rglob("*"))
                if p.is_file() and not any(seg in {"out", "cache", ".git"} for seg in p.parts)
            ]
            return "\n".join(files)

        if name == "read_file":
            p = _safe_path(ws, str(args["path"]))
            if not p.is_file():
                return f"ERROR: file not found: {args['path']}"
            lines = p.read_text(encoding="utf-8", errors="replace").splitlines()
            start = max(1, int(args.get("start_line") or 1))
            end = min(len(lines), int(args.get("end_line") or len(lines)))
            numbered = [f"{i}: {lines[i - 1]}" for i in range(start, end + 1)]
            out = "\n".join(numbered)
            return out[:40_000] + ("\n...[truncated]" if len(out) > 40_000 else "")

        if name == "replace_in_file":
            p = _safe_path(ws, str(args["path"]))
            if not p.is_file():
                return f"ERROR: file not found: {args['path']}"
            old_text = str(args["old_text"])
            new_text = str(args["new_text"])
            txt = p.read_text(encoding="utf-8")
            count = txt.count(old_text)
            if count == 0:
                return f"ERROR: old_text not found in {args['path']}"
            if count > 1:
                return f"ERROR: old_text matched {count} times in {args['path']}; provide more context"
            p.write_text(txt.replace(old_text, new_text, 1), encoding="utf-8")
            return f"OK: updated {args['path']}"

        if name == "write_file":
            p = _safe_path(ws, str(args["path"]))
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(str(args["content"]), encoding="utf-8")
            return f"OK: wrote {args['path']} ({p.stat().st_size} bytes)"

        if name == "run_forge":
            sub = str(args.get("subcommand", "test"))
            cmd = [resolve_forge_binary(), sub, "--offline"]
            if sub == "test" and args.get("match_test"):
                cmd.extend(["--match-test", str(args["match_test"])])
            proc = subprocess.run(
                cmd,
                cwd=ws,
                capture_output=True,
                text=True,
                timeout=120,
                check=False,
            )
            combined = (proc.stdout or "") + ("\n" + proc.stderr if proc.stderr else "")
            if len(combined) > 20_000:
                combined = combined[-20_000:]
            return f"exit_code={proc.returncode}\n{combined}"

        return f"ERROR: unknown tool {name}"
    except Exception as exc:
        return f"ERROR: {type(exc).__name__}: {exc}"


def _chat_completion(
    base_url: str,
    api_key: str,
    model: str,
    messages: list[dict[str, Any]],
    max_tokens: int,
    timeout: int,
    reasoning_effort: str = "",
) -> dict[str, Any]:
    url = base_url.rstrip("/") + "/chat/completions"
    payload: dict[str, Any] = {
        "model": model,
        "messages": messages,
        "tools": TOOLS,
        "tool_choice": "auto",
        "max_tokens": max_tokens,
    }
    if reasoning_effort:
        payload["reasoning_effort"] = reasoning_effort
    data = json.dumps(payload).encode("utf-8")
    headers = {
        "Content-Type": "application/json",
        "Authorization": f"Bearer {api_key}",
    }

    last_err: Exception | None = None
    for attempt in range(6):
        req = urllib.request.Request(url, data=data, headers=headers, method="POST")
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                return json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as err:
            body = err.read().decode("utf-8", errors="replace")
            if err.code in {429, 500, 502, 503, 504} and attempt < 5:
                time.sleep(min(60.0, 3.0 * (2**attempt)))
                last_err = RuntimeError(f"HTTP {err.code}: {body[:500]}")
                continue
            raise RuntimeError(f"HTTP {err.code}: {body[:800]}") from err
        except Exception as exc:
            last_err = exc
            if attempt < 5:
                time.sleep(min(60.0, 3.0 * (2**attempt)))
                continue
            raise
    raise RuntimeError(f"API request failed after retries: {last_err}")


def run_single_task(
    spec: TaskSpec,
    *,
    base_url: str,
    api_key: str,
    model: str,
    max_turns: int,
    max_tokens: int,
    timeout: int,
    reasoning_effort: str = "",
) -> dict[str, Any]:
    started = time.time()
    prompt_tokens = 0
    completion_tokens = 0
    turns_used = 0
    error_msg: str | None = None

    with tempfile.TemporaryDirectory(prefix=f"antumbra-blind-{spec.id}-") as tmp:
        ws = Path(tmp) / "repo"
        shutil.copytree(spec.repo_dir, ws, ignore=shutil.ignore_patterns("out", "cache", "broadcast", ".git"))

        messages: list[dict[str, Any]] = [
            {
                "role": "user",
                "content": (
                    f"{spec.prompt}\n\n"
                    "Work inside the current repository using the provided file and forge tools. "
                    "Edit only files under `src/`. When you are finished and `forge test --offline` passes, "
                    "reply with a concise summary of your fixes."
                ),
            }
        ]

        try:
            for turn in range(1, max_turns + 1):
                turns_used = turn
                resp = _chat_completion(
                    base_url,
                    api_key,
                    model,
                    messages,
                    max_tokens,
                    timeout,
                    reasoning_effort=reasoning_effort,
                )
                usage = resp.get("usage") or {}
                prompt_tokens += int(usage.get("prompt_tokens") or 0)
                completion_tokens += int(usage.get("completion_tokens") or 0)

                choice = resp["choices"][0]
                msg = choice["message"]
                finish_reason = choice.get("finish_reason")

                assistant_msg: dict[str, Any] = {
                    "role": "assistant",
                    "content": msg.get("content") or "",
                }
                if msg.get("reasoning_content") is not None:
                    assistant_msg["reasoning_content"] = msg["reasoning_content"]
                if msg.get("tool_calls"):
                    assistant_msg["tool_calls"] = msg["tool_calls"]
                messages.append(assistant_msg)

                tool_calls = msg.get("tool_calls") or []
                if tool_calls:
                    for tc in tool_calls:
                        fn_name = tc["function"]["name"]
                        raw_args = tc["function"].get("arguments") or "{}"
                        try:
                            parsed_args = json.loads(raw_args)
                        except json.JSONDecodeError:
                            parsed_args = {}
                        tool_out = _exec_tool(ws, fn_name, parsed_args)
                        messages.append(
                            {
                                "role": "tool",
                                "tool_call_id": tc["id"],
                                "content": tool_out,
                            }
                        )
                elif finish_reason == "length":
                    messages.append(
                        {
                            "role": "user",
                            "content": "Continue from where you stopped and finish patching and testing.",
                        }
                    )
                else:
                    break
        except Exception as exc:
            error_msg = f"{type(exc).__name__}: {exc}"

        report = grade_workspace(spec, ws, offline=True)

    elapsed = round(time.time() - started, 1)
    return {
        "task_id": spec.id,
        "suite": spec.suite,
        "model": model,
        "reward": float(report.reward),
        "passed": bool(report.passed),
        "f2p_passed": int(report.f2p_passed),
        "f2p_total": int(report.f2p_total),
        "p2p_passed": int(report.p2p_passed),
        "p2p_total": int(report.p2p_total),
        "cheat_violations": list(report.cheat_violations),
        "failed_f2p": [
            tid for tid in spec.fail_to_pass if not report.test_results.get(tid, False)
        ],
        "turns": turns_used,
        "prompt_tokens": prompt_tokens,
        "completion_tokens": completion_tokens,
        "elapsed_sec": elapsed,
        "error": error_msg or report.error,
    }


def select_tasks(split: str, explicit_ids: list[str] | None) -> list[TaskSpec]:
    tasks_root = REPO_ROOT / "tasks"
    pub = discover_tasks(tasks_root, suite="public_prime")
    trn = discover_tasks(tasks_root, suite="train_generated")
    all_by_id = {t.id: t for t in [*pub, *trn]}

    if explicit_ids:
        missing = [tid for tid in explicit_ids if tid not in all_by_id]
        if missing:
            raise SystemExit(f"Unknown task IDs: {missing}")
        return [all_by_id[tid] for tid in explicit_ids]

    if split == "eval":
        return pub
    if split == "train_sample":
        return [all_by_id[tid] for tid in TRAIN_SAMPLE_IDS if tid in all_by_id]
    if split == "eval_and_sample":
        return [*pub, *(all_by_id[tid] for tid in TRAIN_SAMPLE_IDS if tid in all_by_id)]
    if split == "train":
        return trn
    if split == "all":
        return [*pub, *trn]
    raise SystemExit(f"Unsupported split: {split}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Run blind Antumbra evals via DeepSeek / OpenAI-compatible API.")
    parser.add_argument(
        "--split",
        choices=["eval", "train_sample", "eval_and_sample", "train", "all"],
        default="eval_and_sample",
        help="Task split to evaluate (default: eval_and_sample = 6 held-out eval + 10 train sample).",
    )
    parser.add_argument("--tasks", default="", help="Comma-separated list of explicit task IDs.")
    parser.add_argument("--model", default="deepseek-flash", help="Model ID (default: deepseek-flash).")
    parser.add_argument("--model-label", default="", help="Optional human-readable label for charts/reports.")
    parser.add_argument("--reasoning-effort", default="", help="Optional reasoning_effort (e.g. low, high, max).")
    parser.add_argument("--base-url", default="https://api.deepseek.com/v1", help="OpenAI-compatible base URL.")
    parser.add_argument("--api-key-env", default="DEEPSEEK_API_KEY", help="Env var name holding the API key.")
    parser.add_argument("--max-turns", type=int, default=20, help="Max agent turns per task.")
    parser.add_argument("--max-tokens", type=int, default=65536, help="Max output tokens per turn.")
    parser.add_argument("--timeout", type=int, default=600, help="Per-request HTTP timeout seconds.")
    parser.add_argument("--jobs", type=int, default=3, help="Parallel worker threads.")
    parser.add_argument("--out", default="eval_results.json", help="Output JSON path.")
    parser.add_argument("--resume", action="store_true", help="Skip task IDs already present in --out.")
    args = parser.parse_args()

    api_key = os.environ.get(args.api_key_env, "").strip()
    if not api_key:
        raise SystemExit(f"Environment variable {args.api_key_env} is not set.")

    explicit = [x.strip() for x in args.tasks.split(",") if x.strip()] or None
    tasks = select_tasks(args.split, explicit)

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    existing: dict[str, dict[str, Any]] = {}
    if args.resume and out_path.is_file():
        prev = json.loads(out_path.read_text(encoding="utf-8"))
        for row in prev.get("results", []):
            # Only reuse completed rows without API/billing errors when resuming.
            if not row.get("error"):
                existing[row["task_id"]] = row

    pending = [t for t in tasks if t.id not in existing]
    print(
        f"Running blind eval: model={args.model} reasoning_effort={args.reasoning_effort or 'default'} "
        f"split={args.split} total={len(tasks)} pending={len(pending)} jobs={args.jobs}",
        flush=True,
    )

    results_by_id = dict(existing)

    def _save() -> None:
        ordered = [results_by_id[t.id] for t in tasks if t.id in results_by_id]
        payload = {
            "model": args.model,
            "model_label": args.model_label or (
                f"{args.model} ({args.reasoning_effort})" if args.reasoning_effort else args.model
            ),
            "reasoning_effort": args.reasoning_effort,
            "base_url": args.base_url,
            "split": args.split,
            "max_turns": args.max_turns,
            "max_tokens": args.max_tokens,
            "generated_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
            "results": ordered,
        }
        out_path.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")

    billing_error: str | None = None
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
        fut_map = {
            pool.submit(
                run_single_task,
                t,
                base_url=args.base_url,
                api_key=api_key,
                model=args.model,
                max_turns=args.max_turns,
                max_tokens=args.max_tokens,
                timeout=args.timeout,
                reasoning_effort=args.reasoning_effort,
            ): t
            for t in pending
        }
        for fut in concurrent.futures.as_completed(fut_map):
            row = fut.result()
            err = row.get("error") or ""
            if "HTTP 402" in err or "insufficient_balance_error" in err:
                billing_error = err
                print(f"[ABORT] {row['suite']}/{row['task_id']} | billing error (not saved): {err[:160]}", flush=True)
                for f in fut_map:
                    f.cancel()
                continue
            results_by_id[row["task_id"]] = row
            status = "PASS" if row["passed"] else "FAIL"
            print(
                f"[{status}] {row['suite']}/{row['task_id']} | "
                f"f2p={row['f2p_passed']}/{row['f2p_total']} "
                f"p2p={row['p2p_passed']}/{row['p2p_total']} "
                f"turns={row['turns']} time={row['elapsed_sec']}s"
                + (f" err={row['error']}" if row["error"] else ""),
                flush=True,
            )
            _save()

    _save()
    if billing_error:
        print("\nStopped early due to API insufficient balance (HTTP 402). Re-run with --resume after topping up.", file=sys.stderr)
        return 2

    ordered = [results_by_id[t.id] for t in tasks if t.id in results_by_id]
    eval_rows = [r for r in ordered if r["suite"] == "public_prime"]
    train_rows = [r for r in ordered if r["suite"] == "train_generated"]

    print("\n=== Summary ===")
    if eval_rows:
        p = sum(1 for r in eval_rows if r["passed"])
        print(f"Held-out eval (public_prime): {p}/{len(eval_rows)} ({100.0 * p / len(eval_rows):.1f}%)")
    if train_rows:
        p = sum(1 for r in train_rows if r["passed"])
        print(f"Train split (train_generated): {p}/{len(train_rows)} ({100.0 * p / len(train_rows):.1f}%)")
    print(f"Saved detailed results to {out_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
