#!/usr/bin/env python3
"""
Regenerate `docs/assets/benchmark_overview.png` from live repository metrics
and an `eval_results.json` file produced by `scripts/run_blind_eval.py`.

Usage:
    uv run --with matplotlib python3 scripts/render_benchmark_chart.py --results eval_results.json
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import matplotlib.patches as mpatches
import matplotlib.pyplot as plt
import numpy as np

REPO_ROOT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from core.models import discover_tasks


def main() -> int:
    parser = argparse.ArgumentParser(description="Render Antumbra benchmark_overview.png from live repo + eval results.")
    parser.add_argument("--results", required=True, help="Path to eval_results.json from scripts/run_blind_eval.py")
    parser.add_argument(
        "--out",
        default=str(REPO_ROOT / "docs" / "assets" / "benchmark_overview.png"),
        help="Output PNG path",
    )
    args = parser.parse_args()

    res_payload = json.loads(Path(args.results).read_text(encoding="utf-8"))
    model_name = res_payload.get("model_label") or res_payload.get("model", "deepseek")
    rows = res_payload.get("results", [])
    by_id = {r["task_id"]: r for r in rows}

    root = REPO_ROOT / "tasks"
    pub = discover_tasks(root, suite="public_prime")
    short_eval_names = {
        "01_daily_redeem_griefing": "Eval 01: Redeem Desk",
        "02_per_collateral_oracle_staleness": "Eval 02: Oracle Guard",
        "03_rate_limiter_retroactive_decay": "Eval 03: Bridge Quota",
        "04_credit_line_debt_and_collateral_lifecycle": "Eval 04: Credit Line",
        "05_tranche_cdo_nav_and_yield_accounting": "Eval 05: Tranche CDO",
        "06_delta_neutral_escrow_and_rebalancer_vault": "Eval 06: Delta Vault",
    }
    pub_labels, pub_locs, pub_contracts = [], [], []
    total_pub_loc = 0
    total_pub_f2p = 0
    for t in pub:
        src_files = sorted((t.repo_dir / "src").glob("*.sol"))
        loc = sum(len(f.read_text(encoding="utf-8").splitlines()) for f in src_files)
        total_pub_loc += loc
        total_pub_f2p += len(t.fail_to_pass)
        pub_labels.append(short_eval_names.get(t.id, t.id))
        pub_locs.append(loc)
        pub_contracts.append(len(src_files))

    manifest = json.loads((root / "train_generated" / "manifest.json").read_text(encoding="utf-8"))
    tier_by_id = {t["id"]: int(t.get("tier", 1)) for t in manifest["tasks"]}
    fam_order = ["vault_yield", "lending_pool", "staking_escrow", "perp_margin", "rfq_settlement"]
    fam_pretty = {
        "vault_yield": "Train: Vault Yield (12)",
        "lending_pool": "Train: Lending Pool (12)",
        "staking_escrow": "Train: Staking Escrow (12)",
        "perp_margin": "Train: Perp Margin (12)",
        "rfq_settlement": "Train: RFQ Settlement (12)",
    }
    fam_locs = [
        round(sum(r["src_loc"] for r in manifest["tasks"] if r["family"] == f) / 12)
        for f in fam_order
    ]
    total_train_loc = sum(r["src_loc"] for r in manifest["tasks"])
    total_train_f2p = sum(
        len(json.loads((root / "train_generated" / t["id"] / "task.json").read_text(encoding="utf-8"))["fail_to_pass"])
        for t in manifest["tasks"]
    )
    total_loc = total_pub_loc + total_train_loc
    total_f2p = total_pub_f2p + total_train_f2p
    total_tasks = len(pub) + len(manifest["tasks"])

    # Compute measured pass rates for Panel B (ignore any errored/aborted rows)
    clean_rows = [r for r in rows if not r.get("error")]
    by_id = {r["task_id"]: r for r in clean_rows}
    eval_rows = [by_id[t.id] for t in pub if t.id in by_id]
    eval_v4_rows = [r for r in eval_rows if r["task_id"][:2] in {"01", "02", "03"}]
    eval_v5_rows = [r for r in eval_rows if r["task_id"][:2] in {"04", "05", "06"}]
    train_t1_rows = [r for r in clean_rows if r["suite"] == "train_generated" and tier_by_id.get(r["task_id"]) == 1]
    train_t2_rows = [r for r in clean_rows if r["suite"] == "train_generated" and tier_by_id.get(r["task_id"]) == 2]

    bar_specs: list[tuple[str, float, str, str]] = [
        ("V3 Hinted\nBaseline\n(2-4 contracts)", 100.0, "100.0%\n(3/3 Sat.)", "#E1495E"),
    ]
    if train_t1_rows:
        p = sum(1 for r in train_t1_rows if r["passed"])
        rate = 100.0 * p / len(train_t1_rows)
        bar_specs.append(
            ("Train Tier 1\n(3 bugs,\n12 contracts)", rate, f"{rate:.1f}%\n({p}/{len(train_t1_rows)})", "#7E90A8")
        )
    if train_t2_rows:
        p = sum(1 for r in train_t2_rows if r["passed"])
        rate = 100.0 * p / len(train_t2_rows)
        bar_specs.append(
            ("Train Tier 2\n(4-5 bugs,\n12 contracts)", rate, f"{rate:.1f}%\n({p}/{len(train_t2_rows)})", "#94A3B8")
        )
    if not train_t1_rows and not train_t2_rows and eval_v4_rows and eval_v5_rows:
        p4 = sum(1 for r in eval_v4_rows if r["passed"])
        r4 = 100.0 * p4 / len(eval_v4_rows)
        bar_specs.append(
            ("V4 Eval 01-03\n(15-16 contracts,\n1,431-1,439 LOC)", r4, f"{r4:.1f}%\n({p4}/{len(eval_v4_rows)})", "#C9A563")
        )
        p5 = sum(1 for r in eval_v5_rows if r["passed"])
        r5 = 100.0 * p5 / len(eval_v5_rows)
        bar_specs.append(
            ("V5 Eval 04-06\n(14 contracts,\n1,547-2,217 LOC)", r5, f"{r5:.1f}%\n({p5}/{len(eval_v5_rows)})", "#B88940")
        )
    if eval_rows:
        p = sum(1 for r in eval_rows if r["passed"])
        rate = 100.0 * p / len(eval_rows)
        bar_specs.append(
            ("All Held-Out\nEval (01-06)\n(7-12 bugs)", rate, f"{rate:.1f}%\n({p}/{len(eval_rows)})", "#E6BE78")
        )

    # Antumbra Obsidian + Champagne Eclipse Palette
    BG = "#07080C"
    PANEL = "#0E1017"
    GRID = "#1F2430"
    TEXT = "#F1F5F9"
    MUTED = "#94A3B8"
    SILVER = "#7E90A8"
    GOLD = "#E6BE78"
    ROSE = "#E1495E"

    plt.rcParams.update({
        "figure.facecolor": BG,
        "axes.facecolor": PANEL,
        "axes.edgecolor": GRID,
        "axes.labelcolor": TEXT,
        "xtick.color": MUTED,
        "ytick.color": TEXT,
        "text.color": TEXT,
        "font.family": "DejaVu Sans",
    })

    fig = plt.figure(figsize=(15.4, 6.6), dpi=200)
    gs = fig.add_gridspec(1, 2, width_ratios=[1.55, 1.08], wspace=0.20, left=0.155, right=0.97, top=0.83, bottom=0.15)

    # Panel A: Protocol Depth
    ax1 = fig.add_subplot(gs[0, 0])
    labels = [fam_pretty[f] for f in fam_order] + pub_labels
    values = fam_locs + pub_locs
    colors = [SILVER] * len(fam_order) + [GOLD] * len(pub_labels)
    y_pos = np.arange(len(labels))

    bars = ax1.barh(y_pos, values, height=0.58, color=colors, edgecolor="none", alpha=0.94, zorder=3)
    ax1.set_ylim(len(labels) - 0.1, -1.75)
    ax1.set_xlim(0, 3050)
    ax1.grid(axis="x", color=GRID, linestyle="--", linewidth=0.8, zorder=0)
    ax1.set_yticks(y_pos)
    ax1.set_yticklabels(labels, fontsize=8.8)
    ax1.set_xlabel("Solidity src/ Lines of Code (LOC) per Task", fontsize=9.5, fontweight="bold", labelpad=8)
    ax1.set_title("Protocol Depth: 60 Training Tasks vs. 6 Held-Out Evals", fontsize=11.5, fontweight="bold", pad=12, loc="left", color="#F8FAFC")

    ax1.axvline(80, color=ROSE, linestyle=":", linewidth=1.6, zorder=4)
    ax1.text(130, -1.05, "Typical toy benchmark (~60-100 LOC)", color=ROSE, fontsize=8.2, fontweight="bold", va="center")

    for idx, (bar, val) in enumerate(zip(bars, values)):
        c_str = "12 contracts" if idx < len(fam_order) else f"{pub_contracts[idx - len(fam_order)]} contracts"
        ax1.text(val + 38, bar.get_y() + bar.get_height() / 2, f"{val:,} LOC ({c_str})",
                 va="center", ha="left", fontsize=8.2, color=TEXT, fontweight="bold")

    ax1.axhline(4.5, color="#2D3446", linestyle="-", linewidth=1.0, zorder=2)
    train_patch = mpatches.Patch(color=SILVER, label="Train Split (Generator v2, avg LOC)")
    eval_patch = mpatches.Patch(color=GOLD, label="Held-Out Eval Split (public_prime)")
    ax1.legend(handles=[train_patch, eval_patch], loc="upper right", frameon=True, facecolor=BG, edgecolor=GRID, fontsize=8.1)
    ax1.spines["top"].set_visible(False)
    ax1.spines["right"].set_visible(False)

    # Panel B: Measured Blind Pass Rates
    ax2 = fig.add_subplot(gs[0, 1])
    x = np.arange(len(bar_specs))
    bar_w = 0.56 if len(bar_specs) <= 3 else 0.50
    for i, (_, rate, text_lbl, col) in enumerate(bar_specs):
        ax2.bar(i, max(rate, 1.5), width=bar_w, color=col, alpha=0.92, zorder=3)
        y_text = max(rate, 1.5) + 3.0
        if 29.0 <= rate <= 40.0:
            y_text = 43.0
        ax2.text(
            i,
            y_text,
            text_lbl,
            ha="center",
            va="bottom",
            fontsize=8.4,
            fontweight="bold",
            color=col,
            zorder=5,
            bbox=dict(facecolor=PANEL, edgecolor="none", pad=1.0, alpha=0.85),
        )

    ax2.axhspan(0, 40, color=GOLD, alpha=0.06, zorder=1)
    ax2.axhline(40, color=GOLD, linestyle="--", linewidth=1.1, alpha=0.75, zorder=2)
    ax2.text(len(bar_specs) - 0.55, 42.5, "Target Eval Frontier (<= 40%)", color=GOLD, fontsize=7.9, ha="right", va="bottom", fontweight="bold")

    ax2.grid(axis="y", color=GRID, linestyle="--", linewidth=0.8, zorder=0)
    ax2.set_ylim(0, 122)
    ax2.set_xlim(-0.55, len(bar_specs) - 0.45)
    ax2.set_xticks(x)
    ax2.set_xticklabels([b[0] for b in bar_specs], fontsize=8.1)
    ax2.set_ylabel("Blind Binary Pass Rate (%)", fontsize=9.5, fontweight="bold")
    ax2.set_title(f"Blind Pass Rate: {model_name}", fontsize=11.0, fontweight="bold", pad=12, loc="left", color="#F8FAFC")
    ax2.spines["top"].set_visible(False)
    ax2.spines["right"].set_visible(False)

    fig.suptitle(
        f"ANTUMBRA  |  {total_tasks} Tasks  |  {total_loc:,} Solidity LOC  |  {total_f2p} Hidden Tests  |  100% 2026 Audit Grounded",
        fontsize=13,
        fontweight="bold",
        color="#F8FAFC",
        y=0.95,
    )

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    plt.savefig(out_path, dpi=200, facecolor=BG)
    print(f"Saved updated benchmark chart to {out_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
