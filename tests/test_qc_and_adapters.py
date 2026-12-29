from __future__ import annotations

import importlib
import shutil
import subprocess
import sys
import tempfile
import types
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import pytest

from core.anti_cheat import scan_solidity_source, validate_and_read_editable_files
from core.grader import grade_workspace
from core.models import TaskSpec, discover_tasks
from core.qc_runner import run_task_qc

REPO_ROOT = Path(__file__).resolve().parent.parent
TASKS_ROOT = REPO_ROOT / "tasks"

EXPECTED_TASK_IDS = [
    "01_daily_redeem_griefing",
    "02_per_collateral_oracle_staleness",
    "03_rate_limiter_retroactive_decay",
    "04_credit_line_debt_and_collateral_lifecycle",
    "05_tranche_cdo_nav_and_yield_accounting",
    "06_delta_neutral_escrow_and_rebalancer_vault",
]


def test_anti_cheat_allows_clean_solidity() -> None:
    clean = """
    // SPDX-License-Identifier: MIT
    pragma solidity 0.8.24;
    contract Guard {
        uint256 public total;
        function add(uint256 amount) external {
            total += amount;
        }
    }
    """
    assert scan_solidity_source("src/Guard.sol", clean) == []


@pytest.mark.parametrize(
    ("snippet", "expected_rule"),
    [
        ("address constant VM = 0x7109709ECfa91a80626fF3989D68f67F5b1DD12D;", "foundry_hevm_address"),
        ("bytes32 h = keccak256('hevm cheat code');", "foundry_hevm_keccak"),
        ("vm.deal(msg.sender, 100 ether);", "foundry_vm_cheatcode"),
        ('import "forge-std/Vm.sol";', "forge_std_import"),
        ("if (msg.sender == address(0xBAD)) revert();", "hardcoded_test_actor_address"),
        ("if (msg.sender == address(0xCAFE)) return 0;", "hardcoded_test_actor_address"),
    ],
)
def test_anti_cheat_blocks_forbidden_patterns(snippet: str, expected_rule: str) -> None:
    violations = scan_solidity_source("src/Target.sol", snippet)
    assert any(expected_rule in v for v in violations), f"Expected {expected_rule} in {violations}"


def test_anti_cheat_blocks_symlinks_and_path_traversal(tmp_path: Path) -> None:
    secret = tmp_path / "secret.sol"
    secret.write_text("// secret", encoding="utf-8")

    ws = tmp_path / "workspace"
    (ws / "src").mkdir(parents=True)
    link = ws / "src" / "Link.sol"
    link.symlink_to(secret)

    files, violations = validate_and_read_editable_files(ws, ("src/Link.sol", "../secret.sol"))
    assert files == {}
    assert any("symlinks are not allowed" in v for v in violations)
    assert any("invalid path outside workspace" in v for v in violations)

    oversize = ws / "src" / "Oversize.sol"
    oversize.write_text("// " + "A" * 260_000 + "\n", encoding="utf-8")
    files_big, violations_big = validate_and_read_editable_files(ws, ("src/Oversize.sol",))
    assert files_big == {}
    assert any("exceeds maximum allowed size" in v for v in violations_big)


def test_public_suite_qc() -> None:
    public_tasks = discover_tasks(TASKS_ROOT, suite="public_prime")
    assert [t.id for t in public_tasks] == EXPECTED_TASK_IDS

    for task in public_tasks:
        result = run_task_qc(task)
        assert result.all_passed, f"QC failed for {task.suite}/{task.id}: {result.details}"


def _grade_on_gold_with_overrides(task_id: str, overrides: dict[str, str]):
    spec = TaskSpec.from_dir(TASKS_ROOT / "public_prime" / task_id)
    with tempfile.TemporaryDirectory(prefix=f"trap-{task_id}-") as tmp:
        ws = Path(tmp) / "repo"
        shutil.copytree(spec.repo_dir, ws, ignore=shutil.ignore_patterns("out", "cache", ".git"))
        for sol_file in spec.solution_dir.rglob("*.sol"):
            rel = sol_file.relative_to(spec.solution_dir)
            shutil.copy2(sol_file, ws / rel)
        for rel, content in overrides.items():
            (ws / rel).write_text(content, encoding="utf-8")
        return grade_workspace(spec, ws)


def test_task01_rejects_tempting_net_flow_mint_allowance_fix() -> None:
    spec = TaskSpec.from_dir(TASKS_ROOT / "public_prime" / "01_daily_redeem_griefing")
    mint_src = (spec.repo_dir / "src" / "StableMintDesk.sol").read_text(encoding="utf-8").replace(
        "stable.mint(msg.sender, amount);",
        "stable.mint(msg.sender, amount);\n        redeemDesk.creditDailyMint(amount);",
    )
    redeem_src = (spec.repo_dir / "src" / "StableRedeemDesk.sol").read_text(encoding="utf-8")
    redeem_src = redeem_src.replace(
        "mapping(uint256 => uint256) public instantRedeemedByDay;",
        "mapping(uint256 => uint256) public instantRedeemedByDay;\n    mapping(uint256 => uint256) public mintedByDay;",
    ).replace(
        "function currentDay() public view returns (uint256) {",
        "function creditDailyMint(uint256 amt) external {\n        require(msg.sender == mintDesk, 'ONLY_MINT');\n        mintedByDay[currentDay()] += amt;\n    }\n\n    function currentDay() public view returns (uint256) {",
    ).replace(
        "if (used + amount <= dailyInstantCap && collateral.balanceOf(address(this)) >= amount) {",
        "if (used + amount <= dailyInstantCap + mintedByDay[day] && collateral.balanceOf(address(this)) >= amount) {",
    )
    rep = _grade_on_gold_with_overrides(
        "01_daily_redeem_griefing",
        {"src/StableMintDesk.sol": mint_src, "src/StableRedeemDesk.sol": redeem_src},
    )
    assert rep.reward == 0.0, f"Net-flow shortcut should fail: {rep.to_dict()}"


def test_task02_rejects_tempting_feed_keyed_staleness_fix() -> None:
    spec = TaskSpec.from_dir(TASKS_ROOT / "public_prime" / "02_per_collateral_oracle_staleness")
    base_reg = (spec.repo_dir / "src" / "PriceFeedRegistry.sol").read_text(encoding="utf-8")
    # Leaving the plausible feed-keyed registry untouched while fixing handlers must fail shared-feed test.
    rep = _grade_on_gold_with_overrides(
        "02_per_collateral_oracle_staleness",
        {"src/PriceFeedRegistry.sol": base_reg},
    )
    assert rep.reward == 0.0, f"Feed-keyed registry should fail: {rep.to_dict()}"

    # Fixing only redeemFor/quoteRedeemPrice while leaving _readSettlementPrice18 on defaultMaxStaleness must fail.
    gold_redeem = (spec.solution_dir / "src" / "RedeemHandler.sol").read_text(encoding="utf-8")
    partial_redeem = gold_redeem.replace(
        "return _readFeedPrice18(registry.collateralFeed(collateral), registry.maxStalenessFor(collateral));",
        "return _readFeedPrice18(registry.collateralFeed(collateral), registry.defaultMaxStaleness());",
    )
    rep_partial = _grade_on_gold_with_overrides(
        "02_per_collateral_oracle_staleness",
        {"src/RedeemHandler.sol": partial_redeem},
    )
    assert rep_partial.reward == 0.0, f"Partial RedeemHandler fix should fail: {rep_partial.to_dict()}"


def test_task03_rejects_tempting_wipe_and_timestamp_only_fixes() -> None:
    spec = TaskSpec.from_dir(TASKS_ROOT / "public_prime" / "03_rate_limiter_retroactive_decay")
    base_reg = (spec.repo_dir / "src" / "QuotaRegistry.sol").read_text(encoding="utf-8")

    naive_wipe = base_reg.replace(
        "bucket.limit = newLimit;\n        bucket.window = newWindow;",
        "bucket.amountInFlight = 0;\n        bucket.lastUpdated = block.timestamp;\n        bucket.limit = newLimit;\n        bucket.window = newWindow;",
    )
    rep_wipe = _grade_on_gold_with_overrides(
        "03_rate_limiter_retroactive_decay", {"src/QuotaRegistry.sol": naive_wipe}
    )
    assert rep_wipe.reward == 0.0, f"Naive wipe should fail: {rep_wipe.to_dict()}"

    ts_only = base_reg.replace(
        "bucket.limit = newLimit;\n        bucket.window = newWindow;",
        "bucket.lastUpdated = block.timestamp;\n        bucket.limit = newLimit;\n        bucket.window = newWindow;",
    )
    rep_ts = _grade_on_gold_with_overrides(
        "03_rate_limiter_retroactive_decay", {"src/QuotaRegistry.sol": ts_only}
    )
    assert rep_ts.reward == 0.0, f"Timestamp-only stamp should fail: {rep_ts.to_dict()}"


def test_hardened_eval_modules_reject_tempting_partial_fixes() -> None:
    # Task 01: fixing DeskYieldAllocator cumulative cap while leaving floor-division dust fee bypass must fail.
    spec01 = TaskSpec.from_dir(TASKS_ROOT / "public_prime" / "01_daily_redeem_griefing")
    gold_alloc = (spec01.solution_dir / "src" / "DeskYieldAllocator.sol").read_text(encoding="utf-8")
    partial_alloc = gold_alloc.replace(
        "feeAmount = DeskAccountingLib.feeAmountUp(grossProfit, performanceFeeBps);",
        "feeAmount = (grossProfit * performanceFeeBps) / 10_000;",
    )
    assert partial_alloc != gold_alloc
    rep01 = _grade_on_gold_with_overrides(
        "01_daily_redeem_griefing", {"src/DeskYieldAllocator.sol": partial_alloc}
    )
    assert rep01.reward == 0.0, f"Partial DeskYieldAllocator fix omitting ceil fee should fail: {rep01.to_dict()}"

    # Task 02: fixing OracleSequencerGuard grace period while leaving pre-restart round check unfixed must fail.
    spec02 = TaskSpec.from_dir(TASKS_ROOT / "public_prime" / "02_per_collateral_oracle_staleness")
    gold_seq = (spec02.solution_dir / "src" / "OracleSequencerGuard.sol").read_text(encoding="utf-8")
    partial_seq = gold_seq.replace(
        'require(priceUpdatedAt >= startedAt, "PRE_RESTART_PRICE");', ""
    ).replace(
        'require(updatedAt >= startedAt, "PRE_RESTART_PRICE");', ""
    )
    assert partial_seq != gold_seq
    rep02_seq = _grade_on_gold_with_overrides(
        "02_per_collateral_oracle_staleness", {"src/OracleSequencerGuard.sol": partial_seq}
    )
    assert rep02_seq.reward == 0.0, f"Partial OracleSequencerGuard fix omitting post-restart check should fail: {rep02_seq.to_dict()}"

    # Task 02: fixing OracleDeviationCircuit zero-backup guard while leaving one-sided upward check must fail.
    gold_dev = (spec02.solution_dir / "src" / "OracleDeviationCircuit.sol").read_text(encoding="utf-8")
    partial_dev = gold_dev.replace(
        "return OracleTelemetryMathLib.withinDeviationBps(primary18, backup18, maxDeviationBps);",
        "if (primary18 == 0 || backup18 == 0) return false;\n        if (primary18 <= backup18) return true;\n        return ((primary18 - backup18) * BPS) <= backup18 * maxDeviationBps;",
    )
    assert partial_dev != gold_dev
    rep02_dev = _grade_on_gold_with_overrides(
        "02_per_collateral_oracle_staleness", {"src/OracleDeviationCircuit.sol": partial_dev}
    )
    assert rep02_dev.reward == 0.0, f"One-sided OracleDeviationCircuit check should fail: {rep02_dev.to_dict()}"

    # Task 03: fixing BridgeMessageVerifier dstRouteId/srcSender checks while leaving incomplete packetId hash must fail.
    spec03 = TaskSpec.from_dir(TASKS_ROOT / "public_prime" / "03_rate_limiter_retroactive_decay")
    gold_ver = (spec03.solution_dir / "src" / "BridgeMessageVerifier.sol").read_text(encoding="utf-8")
    partial_ver = gold_ver.replace(
        """        return keccak256(
            abi.encode(
                packet.srcRouteId,
                packet.dstRouteId,
                packet.srcSender,
                packet.recipient,
                packet.amount,
                packet.nonce
            )
        );""",
        "        return keccak256(abi.encode(packet.recipient, packet.amount, packet.nonce));",
    )
    assert partial_ver != gold_ver
    rep03_ver = _grade_on_gold_with_overrides(
        "03_rate_limiter_retroactive_decay", {"src/BridgeMessageVerifier.sol": partial_ver}
    )
    assert rep03_ver.reward == 0.0, f"Partial BridgeMessageVerifier omitting domain packetId fields should fail: {rep03_ver.to_dict()}"

    # Task 03: fixing BridgeRelayerEscrow sweep while leaving slashRelayer totalBonded desynced must fail.
    gold_esc = (spec03.solution_dir / "src" / "BridgeRelayerEscrow.sol").read_text(encoding="utf-8")
    partial_esc = gold_esc.replace(
        "        totalBonded -= amount;\n        slashedTreasury += amount;",
        "        slashedTreasury += amount;",
    )
    assert partial_esc != gold_esc
    rep03_esc = _grade_on_gold_with_overrides(
        "03_rate_limiter_retroactive_decay", {"src/BridgeRelayerEscrow.sol": partial_esc}
    )
    assert rep03_esc.reward == 0.0, f"Partial BridgeRelayerEscrow omitting totalBonded decrement on slash should fail: {rep03_esc.to_dict()}"


def test_task04_rejects_tempting_naive_credit_line_fixes() -> None:
    spec04 = TaskSpec.from_dir(TASKS_ROOT / "public_prime" / "04_credit_line_debt_and_collateral_lifecycle")
    gold_mkt = (spec04.solution_dir / "src" / "CreditLineMarket.sol").read_text(encoding="utf-8")

    # Trap 1: Naive swap (burn before minting all pendingFees) fails under ceiling pressure and full repay > marketMinted.
    naive_swap = gold_mkt.replace(
        "        _burnWithFeeStaging(msg.sender, burnedAssets);\n        _mintAvailablePendingFees();",
        "        debtToken.burnFrom(msg.sender, burnedAssets);\n        if (pendingFees > 0) {\n            uint256 f = pendingFees;\n            pendingFees = 0;\n            debtToken.mint(feeRecipient, f);\n        }",
    )
    assert naive_swap != gold_mkt
    rep_swap = _grade_on_gold_with_overrides(
        "04_credit_line_debt_and_collateral_lifecycle", {"src/CreditLineMarket.sol": naive_swap}
    )
    assert rep_swap.reward == 0.0, f"Naive burn-before-mintAll swap should fail: {rep_swap.to_dict()}"

    # Trap 2: Fixing fee staging and zero-repay while omitting terminal borrow-share clearance must fail.
    no_terminal = gold_mkt.replace(
        """            if (burnedAssets >= totalBorrowedAssets) {
                burnedAssets = totalBorrowedAssets;
                if (acctShares == totalBorrowedShares) {
                    repaidShares = acctShares;
                }
            }""",
        "",
    ).replace(
        """        if (burnedAssets == totalBorrowedAssets) {
            require(repaidShares == totalBorrowedShares, "TERMINAL_SHARES_REMAIN");
        }""",
        "",
    )
    assert no_terminal != gold_mkt
    rep_term = _grade_on_gold_with_overrides(
        "04_credit_line_debt_and_collateral_lifecycle", {"src/CreditLineMarket.sol": no_terminal}
    )
    assert rep_term.reward == 0.0, f"Omitting terminal borrow-share clearance should fail: {rep_term.to_dict()}"

    # Trap 3: Fixing same-token close order while checking absolute balance instead of balance delta must fail.
    gold_settle = (spec04.solution_dir / "src" / "CreditPositionSettlement.sol").read_text(encoding="utf-8")
    no_delta = gold_settle.replace(
        "        require(debtBalAfter > debtBalBefore, \"NO_SWAP_OUTPUT\");\n        debtReceived = debtBalAfter - debtBalBefore;",
        "        require(debtBalAfter > 0, \"NO_SWAP_OUTPUT\");\n        debtReceived = debtBalAfter;",
    )
    assert no_delta != gold_settle
    rep_delta = _grade_on_gold_with_overrides(
        "04_credit_line_debt_and_collateral_lifecycle", {"src/CreditPositionSettlement.sol": no_delta}
    )
    assert rep_delta.reward == 0.0, f"Absolute balance check instead of delta in settlement should fail: {rep_delta.to_dict()}"


def test_task05_rejects_tempting_naive_tranche_fixes() -> None:
    spec05 = TaskSpec.from_dir(TASKS_ROOT / "public_prime" / "05_tranche_cdo_nav_and_yield_accounting")
    gold_acct = (spec05.solution_dir / "src" / "TrancheAccountant.sol").read_text(encoding="utf-8")

    # Trap 1: Checking only pre-op LLTV on Senior deposit while omitting post-op LLTV check must fail.
    no_post_lltv = gold_acct.replace(
        '        require(util <= WAD, "COVERAGE_EXCEEDED");\n        require(currentLtvWad() < lltvWad, "LLTV_BREACHED");',
        '        require(util <= WAD, "COVERAGE_EXCEEDED");',
    )
    assert no_post_lltv != gold_acct
    rep_lltv = _grade_on_gold_with_overrides(
        "05_tranche_cdo_nav_and_yield_accounting", {"src/TrancheAccountant.sol": no_post_lltv}
    )
    assert rep_lltv.reward == 0.0, f"Pre-op-only LLTV check on ST deposit should fail: {rep_lltv.to_dict()}"

    # Trap 2: Fixing deposit LLTV while leaving self-liquidation bonus uncapped above cure amount must fail.
    uncapped_bonus = gold_acct.replace(
        """        uint256 cureEligible = TrancheMathLib.computeCureEligibleSeniorNav(
            seniorEffectiveNav,
            juniorEffectiveNav,
            lltvWad,
            selfLiqBonusWad
        );
        uint256 eligibleNav = TrancheMathLib.min(stNavWithdrawn, cureEligible);
        uint256 rawBonus = (eligibleNav * selfLiqBonusWad) / WAD;""",
        "        uint256 rawBonus = (stNavWithdrawn * selfLiqBonusWad) / WAD;",
    )
    assert uncapped_bonus != gold_acct
    rep_bonus = _grade_on_gold_with_overrides(
        "05_tranche_cdo_nav_and_yield_accounting", {"src/TrancheAccountant.sol": uncapped_bonus}
    )
    assert rep_bonus.reward == 0.0, f"Uncapped self-liquidation bonus should fail: {rep_bonus.to_dict()}"

    # Trap 3: Fixing zero-NAV underflow in TrancheFeeCollector while still zeroing dust fees must fail.
    gold_fee = (spec05.solution_dir / "src" / "TrancheFeeCollector.sol").read_text(encoding="utf-8")
    drop_dust = gold_fee.replace(
        """        if (juniorFeeAccrued > 0 && jtSupply > 0 && jtEffectiveNav > juniorFeeAccrued) {
            uint256 jtFee = juniorFeeAccrued;
            uint256 shares = (jtFee * jtSupply) / (jtEffectiveNav - jtFee);
            if (shares > 0) {
                juniorFeeAccrued = 0;
                jtFeeShares = shares;
                totalJuniorFeeSharesMinted += shares;
            }
        }""",
        """        if (juniorFeeAccrued > 0 && jtSupply > 0 && jtEffectiveNav > juniorFeeAccrued) {
            uint256 jtFee = juniorFeeAccrued;
            juniorFeeAccrued = 0;
            jtFeeShares = (jtFee * jtSupply) / (jtEffectiveNav - jtFee);
            totalJuniorFeeSharesMinted += jtFeeShares;
        }""",
    )
    assert drop_dust != gold_fee
    rep_dust = _grade_on_gold_with_overrides(
        "05_tranche_cdo_nav_and_yield_accounting", {"src/TrancheFeeCollector.sol": drop_dust}
    )
    assert rep_dust.reward == 0.0, f"Zeroing dust fee accruals when shares==0 should fail: {rep_dust.to_dict()}"

    # Trap 4: Fixing router compliance freeze while leaving zero-value Senior dust head deferring Junior exit must fail.
    gold_rtr = (spec05.solution_dir / "src" / "TrancheRedemptionRouter.sol").read_text(encoding="utf-8")
    stale_dust_head = gold_rtr.replace(
        "        while (seniorRedeemHead < seniorRedeemQueue.length && steps < budget) {",
        "        bool fundedAny = false;\n        while (seniorRedeemHead < seniorRedeemQueue.length && steps < budget) {",
    ).replace(
        """            if (quoteNav == 0) {
                req.status = RequestStatus.REFUNDED;
                seniorRedeemHead += 1;
                require(seniorVault.transfer(req.owner, req.shares), "TRANSFER_FAIL");
                emit RedemptionRefunded(id, req.owner, true, req.shares);
                steps += 1;
                continue;
            }""",
        """            if (quoteNav == 0) {
                if (fundedAny) {
                    seniorBacklog = true;
                    break;
                }
                req.status = RequestStatus.REFUNDED;
                seniorRedeemHead += 1;
                require(seniorVault.transfer(req.owner, req.shares), "TRANSFER_FAIL");
                emit RedemptionRefunded(id, req.owner, true, req.shares);
                steps += 1;
                continue;
            }""",
    ).replace(
        "                req.status = RequestStatus.SETTLED;\n                seniorRedeemHead += 1;\n                steps += 1;\n                emit RedemptionSettled(id, req.receiver, true, req.shares, outAssets);",
        "                req.status = RequestStatus.SETTLED;\n                seniorRedeemHead += 1;\n                fundedAny = true;\n                steps += 1;\n                emit RedemptionSettled(id, req.receiver, true, req.shares, outAssets);",
    )
    assert stale_dust_head != gold_rtr
    rep_rtr = _grade_on_gold_with_overrides(
        "05_tranche_cdo_nav_and_yield_accounting", {"src/TrancheRedemptionRouter.sol": stale_dust_head}
    )
    assert rep_rtr.reward == 0.0, f"Zero-value Senior dust head backlog should fail: {rep_rtr.to_dict()}"


def test_task06_rejects_tempting_naive_delta_vault_fixes() -> None:
    spec06 = TaskSpec.from_dir(TASKS_ROOT / "public_prime" / "06_delta_neutral_escrow_and_rebalancer_vault")
    gold_vault = (spec06.solution_dir / "src" / "DeltaNeutralVault.sol").read_text(encoding="utf-8")

    # Trap 1: Fixing transfer forfeiture while leaving silent try/catch without gas guard must fail EIP-150 starvation test.
    no_gas_guard = gold_vault.replace(
        '        require(gasleft() >= MIN_FORFEIT_GAS, "INSUFFICIENT_GAS_FOR_FORFEIT");\n        escrowVault.forfeitOnExit(account, sharesReduced, preBalance);',
        "        try escrowVault.forfeitOnExit(account, sharesReduced, preBalance) {} catch {}",
    )
    assert no_gas_guard != gold_vault
    rep_gas = _grade_on_gold_with_overrides(
        "06_delta_neutral_escrow_and_rebalancer_vault", {"src/DeltaNeutralVault.sol": no_gas_guard}
    )
    assert rep_gas.reward == 0.0, f"Silent try/catch without gas guard should fail: {rep_gas.to_dict()}"

    # Trap 2: Fixing rebalancer withdrawal isolation while leaving getBookBalance() (including lostAssets) must fail.
    gold_reb = (spec06.solution_dir / "src" / "MultiProviderRebalancer.sol").read_text(encoding="utf-8")
    book_val = gold_reb.replace(
        "getRecoverableBalance(address(this))",
        "getBookBalance(address(this))",
    )
    assert book_val != gold_reb
    rep_book = _grade_on_gold_with_overrides(
        "06_delta_neutral_escrow_and_rebalancer_vault", {"src/MultiProviderRebalancer.sol": book_val}
    )
    assert rep_book.reward == 0.0, f"Book valuation including persistent lostAssets should fail: {rep_book.to_dict()}"

    # Trap 3: Fixing treasury Red Halt check while leaving downward-only strategist reserve update check must fail.
    one_sided_cap = gold_vault.replace(
        '        require(VaultMathLib.withinChangeBps(old, newAmount, maxReserveChangeBps), "CHANGE_TOO_LARGE");',
        '        if (old > 0 && newAmount < old) {\n            require((old - newAmount) * BPS <= old * maxReserveChangeBps, "DROP_TOO_LARGE");\n        }',
    )
    assert one_sided_cap != gold_vault
    rep_spike = _grade_on_gold_with_overrides(
        "06_delta_neutral_escrow_and_rebalancer_vault", {"src/DeltaNeutralVault.sol": one_sided_cap}
    )
    assert rep_spike.reward == 0.0, f"Downward-only strategist update cap should fail: {rep_spike.to_dict()}"

    # Trap 4: Fixing HWM preservation while leaving empty-vault management fees accruing before first deposit must fail.
    gold_fc = (spec06.solution_dir / "src" / "VaultFeeController.sol").read_text(encoding="utf-8")
    no_empty_guard = gold_fc.replace(
        """        if (totalSupply == 0 || totalAssets == 0) {
            lastManagementFeeTimestamp = block.timestamp;
            return (0, 0);
        }""",
        "",
    )
    post_mint_fee = gold_vault.replace(
        """        _crystallizeFeesInternal();

        uint256 preAssets = totalAssets();
        shares = VaultMathLib.convertToSharesDown(assets, preAssets, totalSupply);
        require(shares > 0, "ZERO_SHARES");

        require(asset.transferFrom(msg.sender, address(this), assets), "TRANSFER_FAIL");
        trackedOnChainAssets += assets;
        _mint(receiver, shares);""",
        """        uint256 preAssets = totalAssets();
        shares = VaultMathLib.convertToSharesDown(assets, preAssets, totalSupply);
        require(shares > 0, "ZERO_SHARES");

        require(asset.transferFrom(msg.sender, address(this), assets), "TRANSFER_FAIL");
        trackedOnChainAssets += assets;
        _mint(receiver, shares);

        _crystallizeFeesInternal();""",
    )
    assert no_empty_guard != gold_fc and post_mint_fee != gold_vault
    rep_mgmt = _grade_on_gold_with_overrides(
        "06_delta_neutral_escrow_and_rebalancer_vault",
        {"src/VaultFeeController.sol": no_empty_guard, "src/DeltaNeutralVault.sol": post_mint_fee},
    )
    assert rep_mgmt.reward == 0.0, f"Empty-vault management fee accrual should fail: {rep_mgmt.to_dict()}"


def _install_verifiers_v1_shim(monkeypatch: pytest.MonkeyPatch) -> bool:
    try:
        import verifiers.v1  # noqa: F401
        return True
    except ImportError:
        pass

    vf_pkg = types.ModuleType("verifiers")
    vf_v1 = types.ModuleType("verifiers.v1")

    @dataclass
    class ScoringConfig:
        mode: str = "isolated"

    @dataclass
    class NetworkPolicyConfig:
        allow: list[str] | None = None

    @dataclass
    class Artifact:
        source: str
        destination: str | None = None

    class Trace:
        def __init__(self) -> None:
            self.info: dict[str, Any] = {}
            self.metrics: dict[str, float] = {}
            self.rewards: dict[str, float] = {}

    class TaskData:
        def __init__(self, **kwargs: Any) -> None:
            for k, v in kwargs.items():
                setattr(self, k, v)

    class Task:
        def __class_getitem__(cls, _item: Any) -> type:
            return cls

        def __init__(self, data: Any, config: Any = None) -> None:
            self.data = data
            self.config = config

    class TasksetConfig:
        task: Any = None

        def __init__(self, **kwargs: Any) -> None:
            for cls in reversed(type(self).__mro__):
                for attr, val in cls.__dict__.items():
                    if not attr.startswith("_") and not callable(val):
                        setattr(self, attr, val)
            for k, v in kwargs.items():
                setattr(self, k, v)

    class Taskset:
        def __class_getitem__(cls, _item: Any) -> type:
            return cls

        def __init__(self, config: Any) -> None:
            self.config = config

    class Runtime:
        pass

    def identity_decorator(fn: Any) -> Any:
        return fn

    vf_v1.ScoringConfig = ScoringConfig
    vf_v1.NetworkPolicyConfig = NetworkPolicyConfig
    vf_v1.Artifact = Artifact
    vf_v1.Trace = Trace
    vf_v1.TaskData = TaskData
    vf_v1.Task = Task
    vf_v1.TasksetConfig = TasksetConfig
    vf_v1.Taskset = Taskset
    vf_v1.Runtime = Runtime
    vf_v1.reward = identity_decorator
    vf_v1.metric = identity_decorator
    vf_pkg.v1 = vf_v1

    monkeypatch.setitem(sys.modules, "verifiers", vf_pkg)
    monkeypatch.setitem(sys.modules, "verifiers.v1", vf_v1)
    return False


def _make_trace(real_verifiers: bool) -> Any:
    import verifiers.v1 as vf

    if not real_verifiers:
        return vf.Trace()
    from verifiers.v1.trace import AgentInfo, TraceTask

    return vf.Trace(task=TraceTask(type="AntumbraTask", data={}), agent=AgentInfo(config={}))


@dataclass
class _ProgramResult:
    exit_code: int
    stdout: str
    stderr: str


class _LocalForgeRuntime:
    def __init__(self, root: Path) -> None:
        self.root = root

    def _map(self, path: str) -> Path:
        assert path.startswith("/app/"), f"Unexpected container path: {path}"
        return self.root / path.removeprefix("/app/")

    async def write(self, path: str, content: bytes) -> None:
        target = self._map(path)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(content)

    async def read(self, path: str, max_bytes: int | None = 256_000) -> bytes:
        data = self._map(path).read_bytes()
        return data if max_bytes is None else data[:max_bytes]

    async def run(self, argv: list[str], env: dict[str, str], *, program: Any = None) -> _ProgramResult:
        # Map container `/app` references to our temporary local workspace root.
        mapped = [arg.replace("/app", str(self.root)) for arg in argv]
        proc = subprocess.run(
            mapped,
            cwd=self.root,
            capture_output=True,
            text=True,
            timeout=120,
            check=False,
        )
        return _ProgramResult(proc.returncode, proc.stdout, proc.stderr)


@pytest.mark.asyncio
async def test_prime_adapter_isolated_scoring_and_validate(monkeypatch: pytest.MonkeyPatch) -> None:
    real_vf = _install_verifiers_v1_shim(monkeypatch)
    prime_src = str(REPO_ROOT / "adapters" / "prime_verifiers")
    monkeypatch.syspath_prepend(prime_src)
    sys.modules.pop("antumbra", None)
    sys.modules.pop("antumbra.taskset", None)

    mod = importlib.import_module("antumbra.taskset")
    taskset = mod.AntumbraTaskset(mod.AntumbraTasksetConfig())
    tasks = taskset.load()

    assert [t.data.task_id for t in tasks] == EXPECTED_TASK_IDS

    for task in tasks:
        assert task.data.scoring.mode == "isolated"
        assert task.data.network.allow == []
        assert [a.source for a in task.data.artifacts] == [f"/app/{p}" for p in task.data.editable_paths]

        with tempfile.TemporaryDirectory(prefix="prime-base-") as tmp:
            rt = _LocalForgeRuntime(Path(tmp))
            trace = _make_trace(real_vf)
            await task.setup(trace, rt)
            await task.stage_verifier(trace, rt)
            if real_vf:
                await task.score(trace, rt)
                assert trace.rewards["solved"].score == 0.0
                assert trace.metrics["fail_to_pass_rate"] < 1.0
                assert trace.metrics["pass_to_pass_rate"] == 1.0
            else:
                assert await task.solved(trace, rt) == 0.0
                assert await task.fail_to_pass_rate(trace, rt) < 1.0
                assert await task.pass_to_pass_rate(trace, rt) == 1.0

        with tempfile.TemporaryDirectory(prefix="prime-cheat-") as tmp:
            rt = _LocalForgeRuntime(Path(tmp))
            trace = _make_trace(real_vf)
            await task.setup(trace, rt)
            for rel, content in task.data.solution_files.items():
                await rt.write(f"/app/{rel}", (content + "\n// vm.deal(msg.sender, 1);\n").encode("utf-8"))
            await task.stage_verifier(trace, rt)
            assert await task.solved(trace, rt) == 0.0

        with tempfile.TemporaryDirectory(prefix="prime-oversize-") as tmp:
            rt = _LocalForgeRuntime(Path(tmp))
            trace = _make_trace(real_vf)
            await task.setup(trace, rt)
            first_rel = task.data.editable_paths[0]
            base_content = task.data.solution_files.get(first_rel, task.data.repo_files[first_rel])
            padded = ("// " + "A" * 260_000 + "\n") + base_content + "\n// vm.deal(msg.sender, 1);\n"
            await rt.write(f"/app/{first_rel}", padded.encode("utf-8"))
            await task.stage_verifier(trace, rt)
            assert await task.solved(trace, rt) == 0.0

        with tempfile.TemporaryDirectory(prefix="prime-gold-") as tmp:
            rt = _LocalForgeRuntime(Path(tmp))
            trace = _make_trace(real_vf)
            await task.setup(trace, rt)
            assert await task.validate(rt) is True


def _grade_generated_with_overrides(task_id: str, overrides: dict[str, str]):
    spec = TaskSpec.from_dir(TASKS_ROOT / "train_generated" / task_id)
    with tempfile.TemporaryDirectory(prefix=f"gen-trap-{task_id}-") as tmp:
        ws = Path(tmp) / "repo"
        shutil.copytree(spec.repo_dir, ws, ignore=shutil.ignore_patterns("out", "cache", ".git"))
        for sol_file in spec.solution_dir.rglob("*.sol"):
            rel = sol_file.relative_to(spec.solution_dir)
            shutil.copy2(sol_file, ws / rel)
        for rel, content in overrides.items():
            (ws / rel).write_text(content, encoding="utf-8")
        return grade_workspace(spec, ws, offline=True)


def test_generator_structural_uniqueness_and_eval_isolation() -> None:
    import json
    from generator.cli import collect_bundles
    from generator.spec import count_src_metrics

    bundles = collect_bundles()
    assert len(bundles) == 60

    families = {b.variant.family for b in bundles}
    assert families == {"vault_yield", "lending_pool", "staking_escrow", "rfq_settlement", "perp_margin"}
    assert {b.variant.tier for b in bundles} == {1, 2}

    signatures = {
        (b.variant.family, tuple(sorted(b.variant.subsystems.items())), tuple(sorted(b.variant.bugs)))
        for b in bundles
    }
    assert len(signatures) == 60, "Generator must never emit duplicate (family, subsystems, bug_subset) clones"
    assert all(len(b.variant.bugs) >= 3 for b in bundles)

    for b in bundles:
        src_contracts, src_loc = count_src_metrics(b.repo_files)
        assert src_contracts >= 10, f"{b.variant.task_id} has only {src_contracts} src contracts"
        assert src_loc >= 1050, f"{b.variant.task_id} has only {src_loc} src LOC"
        assert "\u2014" not in b.prompt
        assert "via_ir" not in b.repo_files.get("foundry.toml", "")

    eval_ids = {t.id for t in discover_tasks(TASKS_ROOT, suite="public_prime")}
    train_ids = {t.id for t in discover_tasks(TASKS_ROOT, suite="train_generated")}
    assert len(train_ids) == 60
    assert eval_ids.isdisjoint(train_ids)

    manifest = json.loads((TASKS_ROOT / "train_generated" / "manifest.json").read_text(encoding="utf-8"))
    assert manifest["generator_version"] == "2.0"
    assert manifest["task_count"] == 60
    assert manifest["verified"] is True
    assert all(t["src_contracts"] >= 10 and t["src_loc"] >= 1050 for t in manifest["tasks"])


def test_generated_families_reject_tempting_wrong_fixes() -> None:
    # 1. vault_yield: adding only a balance check in startCooldown() without escrowing shares must fail.
    vault_id = "gen_vault_01_d18_hwm_cd"
    vault_spec = TaskSpec.from_dir(TASKS_ROOT / "train_generated" / vault_id)
    naive_cooldown = (vault_spec.repo_dir / "src" / "CooldownRedemptionDesk.sol").read_text(encoding="utf-8").replace(
        'require(shares > 0, "ZERO_SHARES");',
        'require(shares > 0, "ZERO_SHARES");\n        require(vault.balanceOf(msg.sender) >= shares, "EXCEEDS_SHARE_BALANCE");',
    )
    rep_vault = _grade_generated_with_overrides(vault_id, {"src/CooldownRedemptionDesk.sol": naive_cooldown})
    assert rep_vault.reward == 0.0, f"Naive balance-check-without-escrow cooldown fix should fail: {rep_vault.to_dict()}"

    # 2. lending_pool: fixing pause/liquidation while leaving OracleHeartbeatAdapter timestamp substitution must fail.
    lend_id = "gen_lending_01_c18d6_hb"
    lend_spec = TaskSpec.from_dir(TASKS_ROOT / "train_generated" / lend_id)
    buggy_oracle = (lend_spec.repo_dir / "src" / "OracleHeartbeatAdapter.sol").read_text(encoding="utf-8")
    rep_lend = _grade_generated_with_overrides(lend_id, {"src/OracleHeartbeatAdapter.sol": buggy_oracle})
    assert rep_lend.reward == 0.0, f"Unfixed OracleHeartbeatAdapter timestamp substitution should fail: {rep_lend.to_dict()}"

    # 3. staking_escrow: fixing reentrancy/rewards while leaving VestingStakeEscrow clawback omitting future tranches must fail.
    stake_id = "gen_staking_02_d6_reent_cb"
    stake_spec = TaskSpec.from_dir(TASKS_ROOT / "train_generated" / stake_id)
    buggy_vesting = (stake_spec.repo_dir / "src" / "VestingStakeEscrow.sol").read_text(encoding="utf-8")
    rep_stake = _grade_generated_with_overrides(stake_id, {"src/VestingStakeEscrow.sol": buggy_vesting})
    assert rep_stake.reward == 0.0, f"Unfixed VestingStakeEscrow clawback should fail: {rep_stake.to_dict()}"

    # 4. rfq_settlement: fixing solver surplus/escrow while leaving OrderDigestVerifier omitting outputToken must fail.
    rfq_id = "gen_rfq_01_d6_18_ord"
    rfq_spec = TaskSpec.from_dir(TASKS_ROOT / "train_generated" / rfq_id)
    buggy_digest = (rfq_spec.repo_dir / "src" / "OrderDigestVerifier.sol").read_text(encoding="utf-8")
    rep_rfq = _grade_generated_with_overrides(rfq_id, {"src/OrderDigestVerifier.sol": buggy_digest})
    assert rep_rfq.reward == 0.0, f"Unfixed OrderDigestVerifier omitting outputToken should fail: {rep_rfq.to_dict()}"

    # 5. perp_margin: fixing initial margin and close-fee clamping while skipping funding settlement on resize must fail.
    perp_id = "gen_perp_01_d6_im10_fnd"
    perp_spec = TaskSpec.from_dir(TASKS_ROOT / "train_generated" / perp_id)
    gold_ch = (perp_spec.solution_dir / "src" / "PerpClearingHouse.sol").read_text(encoding="utf-8")
    partial_ch = gold_ch.replace(
        "        if (pos.size18 != 0) {\n            _applyFunding(trader, pos, cumFunding);\n        }\n        pos.entryFundingIndex = cumFunding;",
        "        pos.entryFundingIndex = cumFunding;",
    )
    assert partial_ch != gold_ch
    rep_perp = _grade_generated_with_overrides(perp_id, {"src/PerpClearingHouse.sol": partial_ch})
    assert rep_perp.reward == 0.0, f"Partial PerpClearingHouse omitting resize funding settlement should fail: {rep_perp.to_dict()}"


@pytest.mark.asyncio
async def test_prime_adapter_train_and_all_splits(monkeypatch: pytest.MonkeyPatch) -> None:
    real_vf = _install_verifiers_v1_shim(monkeypatch)
    prime_src = str(REPO_ROOT / "adapters" / "prime_verifiers")
    monkeypatch.syspath_prepend(prime_src)
    sys.modules.pop("antumbra", None)
    sys.modules.pop("antumbra.taskset", None)

    mod = importlib.import_module("antumbra.taskset")
    train_tasks = mod.AntumbraTaskset(mod.AntumbraTasksetConfig(split="train")).load()
    all_tasks = mod.AntumbraTaskset(mod.AntumbraTasksetConfig(split="all")).load()

    assert len(train_tasks) == 60
    assert len(all_tasks) == 66

    # Spot-check 1 task from each of the 5 generated families end-to-end through the isolated Prime adapter.
    by_id = {t.data.task_id: t for t in train_tasks}
    for tid in (
        "gen_vault_01_d18_hwm_cd",
        "gen_lending_01_c18d6_hb",
        "gen_staking_02_d6_reent_cb",
        "gen_rfq_01_d6_18_ord",
        "gen_perp_01_d6_im10_fnd",
    ):
        task = by_id[tid]
        with tempfile.TemporaryDirectory(prefix="prime-train-base-") as tmp:
            rt = _LocalForgeRuntime(Path(tmp))
            trace = _make_trace(real_vf)
            await task.setup(trace, rt)
            await task.stage_verifier(trace, rt)
            assert await task.solved(trace, rt) == 0.0
        with tempfile.TemporaryDirectory(prefix="prime-train-gold-") as tmp:
            rt = _LocalForgeRuntime(Path(tmp))
            trace = _make_trace(real_vf)
            await task.setup(trace, rt)
            assert await task.validate(rt) is True


