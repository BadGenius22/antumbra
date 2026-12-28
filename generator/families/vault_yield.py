from __future__ import annotations

from generator.plumbing import (
    render_access_control,
    render_compliance_registry,
    render_math_lib,
    render_outflow_guard,
)
from generator.spec import (
    FOUNDRY_TOML,
    MOCK_ERC20_SOL,
    TEST_BASE_SOL,
    GeneratedTaskBundle,
    GeneratorVariant,
)

ALL_VAULT_BUGS = (
    "external_position_donation",
    "zero_share_subvault_mint",
    "cooldown_over_balance",
    "watermark_ignores_max_fee",
    "emergency_unlock_forfeit_leak",
    "blocklist_spender_bypass",
)


def list_vault_yield_variants() -> list[GeneratorVariant]:
    specs = [
        # Tier 1: 3 stacked interacting 2026 bugs
        (
            "gen_vault_01_d18_hwm_cd",
            1,
            ("external_position_donation", "cooldown_over_balance", "watermark_ignores_max_fee"),
            {"redemption_mode": "cooldown_escrow", "fee_mode": "hwm_watermark", "guard_mode": "blocklist_gate"},
            {"decimals": 18, "perf_fee_bps": 2000, "max_fee_bps": 500, "cooldown_sec": 3 * 86400, "alloc_cap_bps": 8000},
        ),
        (
            "gen_vault_02_d6_eq_bl",
            1,
            ("external_position_donation", "zero_share_subvault_mint", "blocklist_spender_bypass"),
            {"redemption_mode": "epoch_queue", "fee_mode": "hwm_watermark", "guard_mode": "blocklist_gate"},
            {"decimals": 6, "perf_fee_bps": 1500, "max_fee_bps": 400, "cooldown_sec": 7 * 86400, "alloc_cap_bps": 7500},
        ),
        (
            "gen_vault_03_d8_emg_cd",
            1,
            ("cooldown_over_balance", "emergency_unlock_forfeit_leak", "zero_share_subvault_mint"),
            {"redemption_mode": "cooldown_escrow", "fee_mode": "split_exit", "guard_mode": "outflow_cap"},
            {"decimals": 8, "perf_fee_bps": 2000, "max_fee_bps": 600, "cooldown_sec": 5 * 86400, "alloc_cap_bps": 8500},
        ),
        (
            "gen_vault_04_d18_wm_emg",
            1,
            ("watermark_ignores_max_fee", "emergency_unlock_forfeit_leak", "blocklist_spender_bypass"),
            {"redemption_mode": "epoch_queue", "fee_mode": "hwm_watermark", "guard_mode": "blocklist_gate"},
            {"decimals": 18, "perf_fee_bps": 2500, "max_fee_bps": 500, "cooldown_sec": 2 * 86400, "alloc_cap_bps": 7000},
        ),
        (
            "gen_vault_05_d6_don_emg",
            1,
            ("external_position_donation", "emergency_unlock_forfeit_leak", "watermark_ignores_max_fee"),
            {"redemption_mode": "cooldown_escrow", "fee_mode": "hwm_watermark", "guard_mode": "outflow_cap"},
            {"decimals": 6, "perf_fee_bps": 2000, "max_fee_bps": 400, "cooldown_sec": 4 * 86400, "alloc_cap_bps": 8000},
        ),
        (
            "gen_vault_06_d8_sub_bl",
            1,
            ("zero_share_subvault_mint", "cooldown_over_balance", "blocklist_spender_bypass"),
            {"redemption_mode": "epoch_queue", "fee_mode": "split_exit", "guard_mode": "blocklist_gate"},
            {"decimals": 8, "perf_fee_bps": 1800, "max_fee_bps": 500, "cooldown_sec": 6 * 86400, "alloc_cap_bps": 9000},
        ),
        # Tier 2: 4 to 5 stacked interacting 2026 bugs
        (
            "gen_vault_07_d18_t2_a",
            2,
            ("external_position_donation", "zero_share_subvault_mint", "cooldown_over_balance", "watermark_ignores_max_fee"),
            {"redemption_mode": "cooldown_escrow", "fee_mode": "hwm_watermark", "guard_mode": "blocklist_gate"},
            {"decimals": 18, "perf_fee_bps": 2000, "max_fee_bps": 500, "cooldown_sec": 7 * 86400, "alloc_cap_bps": 8000},
        ),
        (
            "gen_vault_08_d6_t2_b",
            2,
            ("external_position_donation", "cooldown_over_balance", "emergency_unlock_forfeit_leak", "blocklist_spender_bypass"),
            {"redemption_mode": "epoch_queue", "fee_mode": "split_exit", "guard_mode": "blocklist_gate"},
            {"decimals": 6, "perf_fee_bps": 1500, "max_fee_bps": 300, "cooldown_sec": 3 * 86400, "alloc_cap_bps": 7500},
        ),
        (
            "gen_vault_09_d8_t2_c",
            2,
            ("zero_share_subvault_mint", "watermark_ignores_max_fee", "emergency_unlock_forfeit_leak", "blocklist_spender_bypass"),
            {"redemption_mode": "cooldown_escrow", "fee_mode": "hwm_watermark", "guard_mode": "blocklist_gate"},
            {"decimals": 8, "perf_fee_bps": 2200, "max_fee_bps": 450, "cooldown_sec": 5 * 86400, "alloc_cap_bps": 8500},
        ),
        (
            "gen_vault_10_d18_t2_d",
            2,
            ("external_position_donation", "zero_share_subvault_mint", "emergency_unlock_forfeit_leak", "watermark_ignores_max_fee"),
            {"redemption_mode": "epoch_queue", "fee_mode": "hwm_watermark", "guard_mode": "outflow_cap"},
            {"decimals": 18, "perf_fee_bps": 2000, "max_fee_bps": 400, "cooldown_sec": 4 * 86400, "alloc_cap_bps": 8000},
        ),
        (
            "gen_vault_11_d6_t2_e",
            2,
            (
                "external_position_donation",
                "zero_share_subvault_mint",
                "cooldown_over_balance",
                "watermark_ignores_max_fee",
                "emergency_unlock_forfeit_leak",
            ),
            {"redemption_mode": "cooldown_escrow", "fee_mode": "hwm_watermark", "guard_mode": "outflow_cap"},
            {"decimals": 6, "perf_fee_bps": 2000, "max_fee_bps": 500, "cooldown_sec": 7 * 86400, "alloc_cap_bps": 8000},
        ),
        (
            "gen_vault_12_d18_t2_f",
            2,
            (
                "external_position_donation",
                "cooldown_over_balance",
                "watermark_ignores_max_fee",
                "emergency_unlock_forfeit_leak",
                "blocklist_spender_bypass",
            ),
            {"redemption_mode": "epoch_queue", "fee_mode": "hwm_watermark", "guard_mode": "blocklist_gate"},
            {"decimals": 18, "perf_fee_bps": 2500, "max_fee_bps": 500, "cooldown_sec": 6 * 86400, "alloc_cap_bps": 8500},
        ),
    ]
    variants: list[GeneratorVariant] = []
    for task_id, tier, bugs, subsystems, params in specs:
        variants.append(
            GeneratorVariant(
                task_id=task_id,
                family="vault_yield",
                title=f"Multi-Strategy Yield Vault & Cooldown Accounting ({params['decimals']}d, T{tier})",
                category="yield-vault-accounting",
                bugs=bugs,
                params=params,
                subsystems=subsystems,
                tier=tier,
            )
        )
    return variants


def _render_sub_vault() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./VaultMathLib.sol";

contract NestedYieldSubVault {
    using VaultMathLib for uint256;

    MockERC20 public immutable asset;
    uint256 public totalSubShares;
    uint256 public totalManagedAssets;
    uint256 public cumulativeYieldAccrued;

    mapping(address => uint256) public subSharesOf;

    event SubDeposit(address indexed caller, address indexed beneficiary, uint256 assets, uint256 shares);
    event SubWithdraw(address indexed owner, address indexed receiver, uint256 assets, uint256 sharesBurned);
    event SubYieldAccrued(uint256 amount, uint256 newManagedAssets);

    constructor(address asset_) {
        require(asset_ != address(0), "ZERO_ASSET");
        asset = MockERC20(asset_);
    }

    function subSharePriceWad() public view returns (uint256) {
        if (totalSubShares == 0) return VaultMathLib.WAD;
        return VaultMathLib.wdivDown(totalManagedAssets, totalSubShares);
    }

    function previewSubDeposit(uint256 assets) public view returns (uint256) {
        if (totalSubShares == 0 || totalManagedAssets == 0) return assets;
        return VaultMathLib.mulDivDown(assets, totalSubShares, totalManagedAssets);
    }

    function previewSubRedeem(uint256 shares) public view returns (uint256) {
        if (totalSubShares == 0) return 0;
        return VaultMathLib.mulDivDown(shares, totalManagedAssets, totalSubShares);
    }

    function assetsOf(address owner) public view returns (uint256) {
        return previewSubRedeem(subSharesOf[owner]);
    }

    function deposit(uint256 assets, address receiver) external returns (uint256 shares) {
        require(receiver != address(0), "ZERO_RECEIVER");
        require(assets > 0, "ZERO_ASSETS");
        shares = previewSubDeposit(assets);
        require(asset.transferFrom(msg.sender, address(this), assets), "TRANSFER_FAIL");
        totalManagedAssets += assets;
        totalSubShares += shares;
        subSharesOf[receiver] += shares;
        emit SubDeposit(msg.sender, receiver, assets, shares);
    }

    /// @notice Permissionlessly supplies collateral/assets into the sub-vault on behalf of a target account.
    function supplyOnBehalf(address beneficiary, uint256 assets) external returns (uint256 shares) {
        require(beneficiary != address(0), "ZERO_BENEFICIARY");
        require(assets > 0, "ZERO_ASSETS");
        shares = previewSubDeposit(assets);
        require(asset.transferFrom(msg.sender, address(this), assets), "TRANSFER_FAIL");
        totalManagedAssets += assets;
        totalSubShares += shares;
        subSharesOf[beneficiary] += shares;
        emit SubDeposit(msg.sender, beneficiary, assets, shares);
    }

    function withdraw(uint256 assets, address receiver) external returns (uint256 sharesBurned) {
        require(receiver != address(0), "ZERO_RECEIVER");
        require(assets > 0, "ZERO_ASSETS");
        require(totalManagedAssets >= assets, "INSUFFICIENT_SUB_LIQ");
        sharesBurned = VaultMathLib.mulDivUp(assets, totalSubShares, totalManagedAssets);
        require(subSharesOf[msg.sender] >= sharesBurned, "INSUFFICIENT_SUB_SHARES");
        subSharesOf[msg.sender] -= sharesBurned;
        totalSubShares -= sharesBurned;
        totalManagedAssets -= assets;
        require(asset.transfer(receiver, assets), "TRANSFER_FAIL");
        emit SubWithdraw(msg.sender, receiver, assets, sharesBurned);
    }

    function redeemAll(address receiver) external returns (uint256 assetsOut) {
        require(receiver != address(0), "ZERO_RECEIVER");
        uint256 shares = subSharesOf[msg.sender];
        if (shares == 0) return 0;
        assetsOut = previewSubRedeem(shares);
        subSharesOf[msg.sender] = 0;
        totalSubShares -= shares;
        totalManagedAssets -= assetsOut;
        require(asset.transfer(receiver, assetsOut), "TRANSFER_FAIL");
        emit SubWithdraw(msg.sender, receiver, assetsOut, shares);
    }

    function accrueYield(uint256 yieldAssets) external {
        require(yieldAssets > 0, "ZERO_YIELD");
        require(asset.transferFrom(msg.sender, address(this), yieldAssets), "TRANSFER_FAIL");
        totalManagedAssets += yieldAssets;
        cumulativeYieldAccrued += yieldAssets;
        emit SubYieldAccrued(yieldAssets, totalManagedAssets);
    }
}
"""


def _render_strategy_router(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    alloc_cap_bps = int(variant.params["alloc_cap_bps"])
    bug_zero_share = "zero_share_subvault_mint" in bugs
    bug_donation = "external_position_donation" in bugs

    if bug_zero_share:
        deploy_block = """        uint256 mintedSubShares = subVault.deposit(amount, address(this));
        allocatedPrincipal += amount;
        trackedSubShares += mintedSubShares;
        emit CapitalDeployed(amount, mintedSubShares, allocatedPrincipal);"""
    else:
        deploy_block = """        uint256 mintedSubShares = subVault.deposit(amount, address(this));
        require(mintedSubShares > 0, "ZERO_SUB_SHARES");
        uint256 creditedAssets = subVault.previewSubRedeem(mintedSubShares);
        require(creditedAssets > 0, "ZERO_CREDITED_ASSETS");
        allocatedPrincipal += creditedAssets;
        trackedSubShares += mintedSubShares;
        emit CapitalDeployed(amount, mintedSubShares, allocatedPrincipal);"""

    if bug_donation:
        managed_fn = """    function managedAssets() public view returns (uint256) {
        return subVault.assetsOf(address(this));
    }"""
    else:
        managed_fn = """    function managedAssets() public view returns (uint256) {
        if (trackedSubShares == 0) return 0;
        uint256 ownedShares = subVault.subSharesOf(address(this));
        uint256 accountableShares = ownedShares < trackedSubShares ? ownedShares : trackedSubShares;
        return subVault.previewSubRedeem(accountableShares);
    }"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./NestedYieldSubVault.sol";
import "./VaultAccessControl.sol";
import "./VaultMathLib.sol";

contract StrategyAllocationRouter {{
    using VaultMathLib for uint256;

    MockERC20 public immutable asset;
    VaultAccessControl public immutable accessControl;
    NestedYieldSubVault public immutable subVault;

    address public vault;
    uint256 public maxAllocationBps;
    uint256 public allocatedPrincipal;
    uint256 public trackedSubShares;
    uint256 public lastRebalanceAt;
    uint256 public totalYieldHarvested;

    event VaultBound(address indexed vault);
    event MaxAllocationUpdated(uint256 maxAllocationBps);
    event CapitalDeployed(uint256 assets, uint256 subSharesMinted, uint256 allocatedPrincipal);
    event CapitalRecalled(uint256 assets, uint256 subSharesBurned, uint256 allocatedPrincipal);
    event YieldHarvested(uint256 realizedProfit, uint256 totalYieldHarvested);

    modifier onlyAdmin() {{
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }}

    modifier onlyVault() {{
        require(msg.sender == vault, "ONLY_VAULT");
        _;
    }}

    constructor(address asset_, address accessControl_, address subVault_) {{
        require(asset_ != address(0) && accessControl_ != address(0) && subVault_ != address(0), "ZERO_ADDR");
        asset = MockERC20(asset_);
        accessControl = VaultAccessControl(accessControl_);
        subVault = NestedYieldSubVault(subVault_);
        maxAllocationBps = {alloc_cap_bps};
    }}

    function setVault(address vault_) external onlyAdmin {{
        require(vault_ != address(0), "ZERO_VAULT");
        vault = vault_;
        emit VaultBound(vault_);
    }}

    function setMaxAllocationBps(uint256 nextBps) external onlyAdmin {{
        require(nextBps <= VaultMathLib.BPS, "INVALID_CAP");
        maxAllocationBps = nextBps;
        emit MaxAllocationUpdated(nextBps);
    }}

{managed_fn}

    function deployToStrategy(uint256 amount, uint256 totalVaultAssets) external onlyVault returns (uint256) {{
        require(amount > 0, "ZERO_AMOUNT");
        uint256 currentManaged = managedAssets();
        uint256 maxAllowed = VaultMathLib.bpsMulDown(totalVaultAssets, maxAllocationBps);
        require(currentManaged + amount <= maxAllowed, "ALLOCATION_CAP_EXCEEDED");

        require(asset.transferFrom(msg.sender, address(this), amount), "PULL_FAIL");
        asset.approve(address(subVault), amount);
{deploy_block}
        lastRebalanceAt = block.timestamp;
        return amount;
    }}

    function recallFromStrategy(uint256 amount, address receiver) external onlyVault returns (uint256 recalled) {{
        require(receiver != address(0), "ZERO_RECEIVER");
        if (amount == 0) return 0;
        uint256 avail = managedAssets();
        recalled = amount > avail ? avail : amount;
        if (recalled == 0) return 0;
        uint256 burned = subVault.withdraw(recalled, receiver);
        if (burned >= trackedSubShares) {{
            trackedSubShares = 0;
        }} else {{
            trackedSubShares -= burned;
        }}
        if (recalled >= allocatedPrincipal) {{
            allocatedPrincipal = 0;
        }} else {{
            allocatedPrincipal -= recalled;
        }}
        lastRebalanceAt = block.timestamp;
        emit CapitalRecalled(recalled, burned, allocatedPrincipal);
    }}

    function harvestYield(address receiver) external onlyVault returns (uint256 profit) {{
        uint256 liveAssets = managedAssets();
        if (liveAssets <= allocatedPrincipal) return 0;
        profit = liveAssets - allocatedPrincipal;
        uint256 burned = subVault.withdraw(profit, receiver);
        if (burned >= trackedSubShares) {{
            trackedSubShares = 0;
        }} else {{
            trackedSubShares -= burned;
        }}
        totalYieldHarvested += profit;
        lastRebalanceAt = block.timestamp;
        emit YieldHarvested(profit, totalYieldHarvested);
    }}

    function emergencyWithdrawAll(address receiver) external onlyVault returns (uint256 recovered) {{
        require(receiver != address(0), "ZERO_RECEIVER");
        recovered = subVault.redeemAll(receiver);
        trackedSubShares = 0;
        allocatedPrincipal = 0;
        lastRebalanceAt = block.timestamp;
    }}
}}
"""


def _render_fee_controller(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    perf_fee_bps = int(variant.params["perf_fee_bps"])
    max_fee_bps = int(variant.params["max_fee_bps"])
    fee_mode = variant.subsystems["fee_mode"]
    bug_wm = "watermark_ignores_max_fee" in bugs

    if bug_wm:
        wm_update = """        if (feeAssets > maxFeeAssets) {
            feeAssets = maxFeeAssets;
        }
        highWaterMarkWad = currentSharePriceWad;"""
    else:
        wm_update = """        if (feeAssets > maxFeeAssets) {
            feeAssets = maxFeeAssets;
            uint256 coveredGainAssets = VaultMathLib.mulDivDown(feeAssets, VaultMathLib.BPS, performanceFeeBps);
            uint256 coveredGainPerShare = VaultMathLib.wdivDown(coveredGainAssets, totalSupply);
            uint256 nextHwm = highWaterMarkWad + coveredGainPerShare;
            highWaterMarkWad = nextHwm < currentSharePriceWad ? nextHwm : currentSharePriceWad;
        } else {
            highWaterMarkWad = currentSharePriceWad;
        }"""

    exit_fee_default = 50 if fee_mode == "split_exit" else 0
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./VaultAccessControl.sol";
import "./VaultMathLib.sol";

contract VaultFeeController {{
    using VaultMathLib for uint256;

    VaultAccessControl public immutable accessControl;

    address public vault;
    address public feeRecipient;
    uint256 public performanceFeeBps;
    uint256 public maxFeeBps;
    uint256 public exitFeeBps;
    uint256 public highWaterMarkWad;
    uint256 public totalFeeSharesMinted;
    uint256 public totalExitFeesAccrued;
    uint256 public lastCrystallizedAt;

    event VaultBound(address indexed vault);
    event FeeConfigUpdated(uint256 performanceFeeBps, uint256 maxFeeBps, uint256 exitFeeBps);
    event FeeRecipientUpdated(address indexed recipient);
    event PerformanceFeeCrystallized(uint256 feeAssets, uint256 feeShares, uint256 newHighWaterMarkWad);
    event ExitFeeRecorded(uint256 feeAssets);

    modifier onlyAdmin() {{
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }}

    modifier onlyVault() {{
        require(msg.sender == vault, "ONLY_VAULT");
        _;
    }}

    constructor(address accessControl_, address feeRecipient_) {{
        require(accessControl_ != address(0) && feeRecipient_ != address(0), "ZERO_ADDR");
        accessControl = VaultAccessControl(accessControl_);
        feeRecipient = feeRecipient_;
        performanceFeeBps = {perf_fee_bps};
        maxFeeBps = {max_fee_bps};
        exitFeeBps = {exit_fee_default};
        highWaterMarkWad = VaultMathLib.WAD;
        lastCrystallizedAt = block.timestamp;
    }}

    function setVault(address vault_) external onlyAdmin {{
        require(vault_ != address(0), "ZERO_VAULT");
        vault = vault_;
        emit VaultBound(vault_);
    }}

    function setFeeRecipient(address nextRecipient) external onlyAdmin {{
        require(nextRecipient != address(0), "ZERO_RECIPIENT");
        feeRecipient = nextRecipient;
        emit FeeRecipientUpdated(nextRecipient);
    }}

    function configureFees(uint256 nextPerfBps, uint256 nextMaxFeeBps, uint256 nextExitFeeBps) external onlyAdmin {{
        require(nextPerfBps <= 5_000, "PERF_FEE_HIGH");
        require(nextMaxFeeBps > 0 && nextMaxFeeBps <= 2_500, "MAX_FEE_RANGE");
        require(nextExitFeeBps <= 500, "EXIT_FEE_HIGH");
        performanceFeeBps = nextPerfBps;
        maxFeeBps = nextMaxFeeBps;
        exitFeeBps = nextExitFeeBps;
        emit FeeConfigUpdated(nextPerfBps, nextMaxFeeBps, nextExitFeeBps);
    }}

    function previewExitFee(uint256 grossAssets) external view returns (uint256) {{
        if (exitFeeBps == 0 || grossAssets == 0) return 0;
        return VaultMathLib.bpsMulUp(grossAssets, exitFeeBps);
    }}

    function recordExitFee(uint256 feeAssets) external onlyVault {{
        totalExitFeesAccrued += feeAssets;
        emit ExitFeeRecorded(feeAssets);
    }}

    function crystallizePerformanceFee(
        uint256 totalAssets,
        uint256 totalSupply
    ) external onlyVault returns (uint256 feeShares, uint256 feeAssets) {{
        lastCrystallizedAt = block.timestamp;
        if (totalSupply == 0 || totalAssets == 0 || performanceFeeBps == 0) {{
            return (0, 0);
        }}

        uint256 currentSharePriceWad = VaultMathLib.wdivDown(totalAssets, totalSupply);
        if (currentSharePriceWad <= highWaterMarkWad) {{
            return (0, 0);
        }}

        uint256 priceGainWad = currentSharePriceWad - highWaterMarkWad;
        uint256 totalGainAssets = VaultMathLib.wmulDown(priceGainWad, totalSupply);
        feeAssets = VaultMathLib.bpsMulDown(totalGainAssets, performanceFeeBps);
        uint256 maxFeeAssets = VaultMathLib.bpsMulDown(totalAssets, maxFeeBps);

{wm_update}

        if (feeAssets == 0 || feeAssets >= totalAssets) {{
            return (0, 0);
        }}
        feeShares = VaultMathLib.mulDivDown(feeAssets, totalSupply, totalAssets - feeAssets);
        totalFeeSharesMinted += feeShares;
        emit PerformanceFeeCrystallized(feeAssets, feeShares, highWaterMarkWad);
    }}
}}
"""


def _render_cooldown_desk(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    cooldown_sec = int(variant.params["cooldown_sec"])
    redemption_mode = variant.subsystems["redemption_mode"]
    bug_cd = "cooldown_over_balance" in bugs
    bug_emg = "emergency_unlock_forfeit_leak" in bugs

    if bug_cd:
        start_cd_body = """        require(shares > 0, "ZERO_SHARES");
        CooldownRequest storage req = requests[msg.sender];
        require(!req.active, "COOLDOWN_ACTIVE");
        uint256 unlockAt = block.timestamp + cooldownDuration;
        req.shares = shares;
        req.epoch = currentRedemptionEpoch;
        req.unlockAt = unlockAt;
        req.active = true;
        totalCoolingShares += shares;
        emit CooldownStarted(msg.sender, shares, unlockAt, currentRedemptionEpoch);"""
        finalize_cd_body = """        CooldownRequest storage req = requests[msg.sender];
        require(req.active, "NO_ACTIVE_COOLDOWN");
        require(block.timestamp >= req.unlockAt, "COOLDOWN_NOT_MATURED");
        uint256 shares = req.shares;
        req.active = false;
        req.shares = 0;
        totalCoolingShares -= shares;
        assetsOut = vault.settleRedemption(msg.sender, receiver, shares, false);
        emit CooldownFinalized(msg.sender, receiver, shares, assetsOut);"""
        cancel_cd_body = """        CooldownRequest storage req = requests[msg.sender];
        require(req.active, "NO_ACTIVE_COOLDOWN");
        uint256 shares = req.shares;
        req.active = false;
        req.shares = 0;
        totalCoolingShares -= shares;
        emit CooldownCancelled(msg.sender, shares);"""
    else:
        start_cd_body = """        require(shares > 0, "ZERO_SHARES");
        require(vault.balanceOf(msg.sender) >= shares, "EXCEEDS_SHARE_BALANCE");
        CooldownRequest storage req = requests[msg.sender];
        require(!req.active, "COOLDOWN_ACTIVE");
        vault.escrowSharesForCooldown(msg.sender, address(this), shares);
        uint256 unlockAt = block.timestamp + cooldownDuration;
        req.shares = shares;
        req.epoch = currentRedemptionEpoch;
        req.unlockAt = unlockAt;
        req.active = true;
        totalCoolingShares += shares;
        emit CooldownStarted(msg.sender, shares, unlockAt, currentRedemptionEpoch);"""
        finalize_cd_body = """        CooldownRequest storage req = requests[msg.sender];
        require(req.active, "NO_ACTIVE_COOLDOWN");
        require(block.timestamp >= req.unlockAt, "COOLDOWN_NOT_MATURED");
        uint256 shares = req.shares;
        req.active = false;
        req.shares = 0;
        totalCoolingShares -= shares;
        assetsOut = vault.settleRedemption(address(this), receiver, shares, true);
        emit CooldownFinalized(msg.sender, receiver, shares, assetsOut);"""
        cancel_cd_body = """        CooldownRequest storage req = requests[msg.sender];
        require(req.active, "NO_ACTIVE_COOLDOWN");
        uint256 shares = req.shares;
        req.active = false;
        req.shares = 0;
        totalCoolingShares -= shares;
        vault.releaseEscrowedShares(address(this), msg.sender, shares);
        emit CooldownCancelled(msg.sender, shares);"""

    if bug_emg:
        emergency_body = """        LockPosition storage pos = locks[msg.sender];
        require(pos.active && pos.shares > 0, "NO_ACTIVE_LOCK");
        uint256 currentVal = vault.convertToAssets(pos.shares);
        uint256 payoutAssets = currentVal > pos.principal ? pos.principal : currentVal;
        uint256 sharesForPayout = vault.convertToShares(payoutAssets);
        if (sharesForPayout > pos.shares) {
            sharesForPayout = pos.shares;
        }
        uint256 leftoverShares = pos.shares - sharesForPayout;
        pos.active = false;
        pos.shares = 0;
        pos.principal = 0;
        totalLockedShares -= (sharesForPayout + leftoverShares);
        assetsOut = vault.settleEmergencyExit(address(this), receiver, sharesForPayout, payoutAssets);
        if (leftoverShares > 0) {
            vault.releaseEscrowedShares(address(this), msg.sender, leftoverShares);
        }
        emit EmergencyUnlocked(msg.sender, receiver, assetsOut, 0);"""
    else:
        emergency_body = """        LockPosition storage pos = locks[msg.sender];
        require(pos.active && pos.shares > 0, "NO_ACTIVE_LOCK");
        uint256 totalPosShares = pos.shares;
        uint256 currentVal = vault.convertToAssets(totalPosShares);
        uint256 payoutAssets = currentVal > pos.principal ? pos.principal : currentVal;
        uint256 forfeitedYield = currentVal > payoutAssets ? currentVal - payoutAssets : 0;
        pos.active = false;
        pos.shares = 0;
        pos.principal = 0;
        totalLockedShares -= totalPosShares;
        assetsOut = vault.settleEmergencyExit(address(this), receiver, totalPosShares, payoutAssets);
        totalForfeitedYieldAssets += forfeitedYield;
        emit EmergencyUnlocked(msg.sender, receiver, assetsOut, forfeitedYield);"""

    is_epoch_mode = "true" if redemption_mode == "epoch_queue" else "false"
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./VaultAccessControl.sol";

interface IManagedYieldVaultDesk {{
    function balanceOf(address account) external view returns (uint256);
    function convertToAssets(uint256 shares) external view returns (uint256);
    function convertToShares(uint256 assets) external view returns (uint256);
    function escrowSharesForCooldown(address from, address to, uint256 shares) external;
    function releaseEscrowedShares(address from, address to, uint256 shares) external;
    function settleRedemption(address shareOwner, address receiver, uint256 shares, bool escrowed) external returns (uint256);
    function settleEmergencyExit(address shareOwner, address receiver, uint256 sharesToBurn, uint256 maxAssetsOut) external returns (uint256);
}}

contract CooldownRedemptionDesk {{
    VaultAccessControl public immutable accessControl;
    IManagedYieldVaultDesk public vault;

    bool public immutable epochQueueMode;
    uint256 public cooldownDuration;
    uint256 public currentRedemptionEpoch;
    uint256 public totalCoolingShares;
    uint256 public totalLockedShares;
    uint256 public totalForfeitedYieldAssets;

    struct CooldownRequest {{
        uint256 shares;
        uint256 epoch;
        uint256 unlockAt;
        bool active;
    }}

    struct LockPosition {{
        uint256 shares;
        uint256 principal;
        uint256 unlockAt;
        bool active;
    }}

    mapping(address => CooldownRequest) public requests;
    mapping(address => LockPosition) public locks;

    event VaultBound(address indexed vault);
    event CooldownDurationUpdated(uint256 cooldownDuration);
    event RedemptionEpochAdvanced(uint256 indexed newEpoch);
    event CooldownStarted(address indexed owner, uint256 shares, uint256 unlockAt, uint256 epoch);
    event CooldownCancelled(address indexed owner, uint256 shares);
    event CooldownFinalized(address indexed owner, address indexed receiver, uint256 shares, uint256 assetsOut);
    event PositionLocked(address indexed owner, uint256 shares, uint256 principal, uint256 unlockAt);
    event PositionUnlocked(address indexed owner, address indexed receiver, uint256 shares, uint256 assetsOut);
    event EmergencyUnlocked(address indexed owner, address indexed receiver, uint256 assetsOut, uint256 forfeitedYield);

    modifier onlyAdmin() {{
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }}

    constructor(address accessControl_) {{
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = VaultAccessControl(accessControl_);
        epochQueueMode = {is_epoch_mode};
        cooldownDuration = {cooldown_sec};
        currentRedemptionEpoch = 1;
    }}

    function setVault(address vault_) external onlyAdmin {{
        require(vault_ != address(0), "ZERO_VAULT");
        vault = IManagedYieldVaultDesk(vault_);
        emit VaultBound(vault_);
    }}

    function setCooldownDuration(uint256 nextDuration) external onlyAdmin {{
        require(nextDuration >= 1 hours && nextDuration <= 60 days, "INVALID_COOLDOWN");
        cooldownDuration = nextDuration;
        emit CooldownDurationUpdated(nextDuration);
    }}

    function advanceRedemptionEpoch() external {{
        require(
            accessControl.hasRole(accessControl.KEEPER_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_KEEPER"
        );
        currentRedemptionEpoch += 1;
        emit RedemptionEpochAdvanced(currentRedemptionEpoch);
    }}

    function startCooldown(uint256 shares) external {{
{start_cd_body}
    }}

    function cancelCooldown() external {{
{cancel_cd_body}
    }}

    function finalizeCooldown(address receiver) external returns (uint256 assetsOut) {{
        require(receiver != address(0), "ZERO_RECEIVER");
{finalize_cd_body}
    }}

    function lockPosition(uint256 shares, uint256 lockDuration) external {{
        require(shares > 0, "ZERO_SHARES");
        require(lockDuration >= cooldownDuration, "LOCK_TOO_SHORT");
        require(!locks[msg.sender].active, "LOCK_ACTIVE");
        uint256 principal = vault.convertToAssets(shares);
        vault.escrowSharesForCooldown(msg.sender, address(this), shares);
        locks[msg.sender] = LockPosition({{
            shares: shares,
            principal: principal,
            unlockAt: block.timestamp + lockDuration,
            active: true
        }});
        totalLockedShares += shares;
        emit PositionLocked(msg.sender, shares, principal, block.timestamp + lockDuration);
    }}

    function unlockMatured(address receiver) external returns (uint256 assetsOut) {{
        require(receiver != address(0), "ZERO_RECEIVER");
        LockPosition storage pos = locks[msg.sender];
        require(pos.active && pos.shares > 0, "NO_ACTIVE_LOCK");
        require(block.timestamp >= pos.unlockAt, "LOCK_NOT_MATURED");
        uint256 shares = pos.shares;
        pos.active = false;
        pos.shares = 0;
        pos.principal = 0;
        totalLockedShares -= shares;
        assetsOut = vault.settleRedemption(address(this), receiver, shares, true);
        emit PositionUnlocked(msg.sender, receiver, shares, assetsOut);
    }}

    function emergencyUnlock(address receiver) external returns (uint256 assetsOut) {{
        require(receiver != address(0), "ZERO_RECEIVER");
{emergency_body}
    }}
}}
"""


def _render_managed_vault(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    decimals = int(variant.params["decimals"])
    guard_mode = variant.subsystems["guard_mode"]
    bug_don = "external_position_donation" in bugs
    bug_bl = "blocklist_spender_bypass" in bugs

    if bug_don:
        conv_shares = """    function convertToShares(uint256 assets) public view returns (uint256) {
        uint256 supply = totalSupply;
        uint256 nav = totalAssets();
        if (supply == 0 || nav == 0) return assets;
        return VaultMathLib.mulDivDown(assets, supply, nav);
    }

    function convertToAssets(uint256 shares) public view returns (uint256) {
        uint256 supply = totalSupply;
        if (supply == 0) return shares;
        return VaultMathLib.mulDivDown(shares, totalAssets(), supply);
    }"""
    else:
        conv_shares = """    function convertToShares(uint256 assets) public view returns (uint256) {
        return VaultMathLib.mulDivDown(assets, totalSupply + VIRTUAL_SHARES, totalAssets() + VIRTUAL_ASSETS);
    }

    function convertToAssets(uint256 shares) public view returns (uint256) {
        return VaultMathLib.mulDivDown(shares, totalAssets() + VIRTUAL_ASSETS, totalSupply + VIRTUAL_SHARES);
    }"""

    if bug_bl:
        transfer_from_check = """        require(compliance.checkAccount(from), "BLOCKED_SENDER");"""
        transfer_check = """        require(compliance.checkAccount(msg.sender), "BLOCKED_SENDER");"""
    else:
        transfer_from_check = """        require(compliance.checkTransferActors(msg.sender, from, to), "COMPLIANCE_BLOCKED");"""
        transfer_check = """        require(compliance.checkTransferActors(msg.sender, msg.sender, to), "COMPLIANCE_BLOCKED");"""

    use_outflow_guard = "true" if guard_mode == "outflow_cap" else "false"
    min_dep = 1000 if decimals >= 6 else 10
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./StrategyAllocationRouter.sol";
import "./VaultAccessControl.sol";
import "./VaultComplianceRegistry.sol";
import "./VaultFeeController.sol";
import "./VaultMathLib.sol";
import "./VaultOutflowGuard.sol";

contract ManagedYieldVault {{
    using VaultMathLib for uint256;

    uint256 public constant VIRTUAL_SHARES = 1e6;
    uint256 public constant VIRTUAL_ASSETS = 1e6;
    uint256 public constant MIN_DEPOSIT = {min_dep};

    string public name;
    string public symbol;
    uint8 public immutable decimals;

    MockERC20 public immutable asset;
    VaultAccessControl public immutable accessControl;
    VaultComplianceRegistry public immutable compliance;
    VaultOutflowGuard public immutable outflowGuard;
    StrategyAllocationRouter public immutable strategyRouter;
    VaultFeeController public immutable feeController;

    address public cooldownDesk;
    bool public immutable enforceOutflowGuard;

    uint256 public totalSupply;
    uint256 public idleTrackedAssets;
    uint256 public totalDepositsVolume;
    uint256 public totalRedemptionsVolume;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    event Deposited(address indexed caller, address indexed receiver, uint256 assets, uint256 shares);
    event Redeemed(address indexed owner, address indexed receiver, uint256 shares, uint256 assetsOut, uint256 exitFee);
    event CooldownDeskBound(address indexed desk);

    modifier notPaused() {{
        require(!accessControl.paused(), "VAULT_PAUSED");
        _;
    }}

    modifier onlyAdmin() {{
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }}

    modifier onlyDesk() {{
        require(msg.sender == cooldownDesk, "ONLY_DESK");
        _;
    }}

    constructor(
        string memory name_,
        string memory symbol_,
        address asset_,
        address accessControl_,
        address compliance_,
        address outflowGuard_,
        address strategyRouter_,
        address feeController_
    ) {{
        name = name_;
        symbol = symbol_;
        asset = MockERC20(asset_);
        decimals = MockERC20(asset_).decimals();
        accessControl = VaultAccessControl(accessControl_);
        compliance = VaultComplianceRegistry(compliance_);
        outflowGuard = VaultOutflowGuard(outflowGuard_);
        strategyRouter = StrategyAllocationRouter(strategyRouter_);
        feeController = VaultFeeController(feeController_);
        enforceOutflowGuard = {use_outflow_guard};
    }}

    function setCooldownDesk(address desk_) external onlyAdmin {{
        require(desk_ != address(0), "ZERO_DESK");
        cooldownDesk = desk_;
        emit CooldownDeskBound(desk_);
    }}

    function totalAssets() public view returns (uint256) {{
        return idleTrackedAssets + strategyRouter.managedAssets();
    }}

{conv_shares}

    function previewDeposit(uint256 assets) external view returns (uint256) {{
        return convertToShares(assets);
    }}

    function previewRedeem(uint256 shares) external view returns (uint256) {{
        uint256 gross = convertToAssets(shares);
        uint256 fee = feeController.previewExitFee(gross);
        return gross > fee ? gross - fee : 0;
    }}

    function approve(address spender, uint256 amount) external returns (bool) {{
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }}

    function transfer(address to, uint256 amount) external notPaused returns (bool) {{
{transfer_check}
        _transfer(msg.sender, to, amount);
        return true;
    }}

    function transferFrom(address from, address to, uint256 amount) external notPaused returns (bool) {{
{transfer_from_check}
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) {{
            require(allowed >= amount, "INSUFFICIENT_ALLOWANCE");
            unchecked {{
                allowance[from][msg.sender] = allowed - amount;
            }}
        }}
        _transfer(from, to, amount);
        return true;
    }}

    function deposit(uint256 assets, address receiver) external notPaused returns (uint256 shares) {{
        require(receiver != address(0), "ZERO_RECEIVER");
        require(assets >= MIN_DEPOSIT, "BELOW_MIN_DEPOSIT");
        require(compliance.checkTransferActors(msg.sender, msg.sender, receiver), "COMPLIANCE_BLOCKED");

        shares = convertToShares(assets);
        require(shares > 0, "ZERO_SHARES");

        require(asset.transferFrom(msg.sender, address(this), assets), "TRANSFER_FAIL");
        idleTrackedAssets += assets;
        totalDepositsVolume += assets;
        _mint(receiver, shares);
        emit Deposited(msg.sender, receiver, assets, shares);
    }}

    function redeem(uint256 shares, address receiver) external notPaused returns (uint256 assetsOut) {{
        require(receiver != address(0), "ZERO_RECEIVER");
        require(shares > 0, "ZERO_SHARES");
        require(compliance.checkTransferActors(msg.sender, msg.sender, receiver), "COMPLIANCE_BLOCKED");
        assetsOut = _executeRedeem(msg.sender, receiver, shares);
    }}

    function escrowSharesForCooldown(address from, address to, uint256 shares) external onlyDesk {{
        require(compliance.checkAccount(from), "COMPLIANCE_BLOCKED");
        _transfer(from, to, shares);
    }}

    function releaseEscrowedShares(address from, address to, uint256 shares) external onlyDesk {{
        _transfer(from, to, shares);
    }}

    function settleRedemption(
        address shareOwner,
        address receiver,
        uint256 shares,
        bool
    ) external onlyDesk returns (uint256 assetsOut) {{
        require(compliance.checkAccount(receiver), "COMPLIANCE_BLOCKED");
        assetsOut = _executeRedeem(shareOwner, receiver, shares);
    }}

    function settleEmergencyExit(
        address shareOwner,
        address receiver,
        uint256 sharesToBurn,
        uint256 maxAssetsOut
    ) external onlyDesk returns (uint256 assetsOut) {{
        require(compliance.checkAccount(receiver), "COMPLIANCE_BLOCKED");
        uint256 fullValue = convertToAssets(sharesToBurn);
        assetsOut = fullValue > maxAssetsOut ? maxAssetsOut : fullValue;
        _burn(shareOwner, sharesToBurn);
        _ensureIdleLiquidity(assetsOut);
        idleTrackedAssets -= assetsOut;
        totalRedemptionsVolume += assetsOut;
        require(asset.transfer(receiver, assetsOut), "TRANSFER_FAIL");
        emit Redeemed(shareOwner, receiver, sharesToBurn, assetsOut, 0);
    }}

    function allocateToStrategy(uint256 amount) external notPaused {{
        require(
            accessControl.hasRole(accessControl.STRATEGIST_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_STRATEGIST"
        );
        require(amount > 0 && amount <= idleTrackedAssets, "INSUFFICIENT_IDLE");
        uint256 nav = totalAssets();
        idleTrackedAssets -= amount;
        asset.approve(address(strategyRouter), amount);
        strategyRouter.deployToStrategy(amount, nav);
    }}

    function recallFromStrategy(uint256 amount) external {{
        require(
            accessControl.hasRole(accessControl.STRATEGIST_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_STRATEGIST"
        );
        uint256 recalled = strategyRouter.recallFromStrategy(amount, address(this));
        idleTrackedAssets += recalled;
    }}

    function crystallizeFees() external returns (uint256 feeShares, uint256 feeAssets) {{
        require(
            accessControl.hasRole(accessControl.FEE_MANAGER_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.KEEPER_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_FEE_MANAGER"
        );
        (feeShares, feeAssets) = feeController.crystallizePerformanceFee(totalAssets(), totalSupply);
        if (feeShares > 0) {{
            _mint(feeController.feeRecipient(), feeShares);
        }}
    }}

    function _executeRedeem(address owner, address receiver, uint256 shares) internal returns (uint256 assetsOut) {{
        uint256 grossAssets = convertToAssets(shares);
        require(grossAssets > 0, "ZERO_ASSETS_OUT");
        if (enforceOutflowGuard) {{
            outflowGuard.consumeOutflow(grossAssets, totalAssets());
        }}
        uint256 exitFee = feeController.previewExitFee(grossAssets);
        assetsOut = grossAssets - exitFee;

        _burn(owner, shares);
        _ensureIdleLiquidity(grossAssets);
        idleTrackedAssets -= grossAssets;
        totalRedemptionsVolume += assetsOut;

        if (exitFee > 0) {{
            feeController.recordExitFee(exitFee);
            require(asset.transfer(feeController.feeRecipient(), exitFee), "FEE_TRANSFER_FAIL");
        }}
        require(asset.transfer(receiver, assetsOut), "TRANSFER_FAIL");
        emit Redeemed(owner, receiver, shares, assetsOut, exitFee);
    }}

    function _ensureIdleLiquidity(uint256 needed) internal {{
        if (idleTrackedAssets >= needed) return;
        uint256 shortfall = needed - idleTrackedAssets;
        uint256 recalled = strategyRouter.recallFromStrategy(shortfall, address(this));
        idleTrackedAssets += recalled;
        require(idleTrackedAssets >= needed, "INSUFFICIENT_VAULT_LIQUIDITY");
    }}

    function _mint(address to, uint256 amount) internal {{
        require(to != address(0), "ZERO_TO");
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }}

    function _burn(address from, uint256 amount) internal {{
        uint256 bal = balanceOf[from];
        require(bal >= amount, "INSUFFICIENT_SHARES");
        unchecked {{
            balanceOf[from] = bal - amount;
        }}
        totalSupply -= amount;
        emit Transfer(from, address(0), amount);
    }}

    function _transfer(address from, address to, uint256 amount) internal {{
        require(to != address(0), "ZERO_TO");
        uint256 bal = balanceOf[from];
        require(bal >= amount, "INSUFFICIENT_SHARES");
        unchecked {{
            balanceOf[from] = bal - amount;
        }}
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
    }}
}}
"""


def _render_ops_router() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./CooldownRedemptionDesk.sol";
import "./ManagedYieldVault.sol";
import "./MockERC20.sol";

contract VaultOperationsRouter {
    MockERC20 public immutable asset;
    ManagedYieldVault public immutable vault;
    CooldownRedemptionDesk public immutable desk;

    uint256 public routedDeposits;
    uint256 public routedRedemptions;

    event RoutedDeposit(address indexed sender, address indexed receiver, uint256 assets, uint256 shares);
    event RoutedRedeem(address indexed sender, address indexed receiver, uint256 shares, uint256 assetsOut);

    constructor(address asset_, address vault_, address desk_) {
        require(asset_ != address(0) && vault_ != address(0) && desk_ != address(0), "ZERO_ADDR");
        asset = MockERC20(asset_);
        vault = ManagedYieldVault(vault_);
        desk = CooldownRedemptionDesk(desk_);
    }

    function depositWithSlippage(
        uint256 assets,
        address receiver,
        uint256 minSharesOut
    ) external returns (uint256 shares) {
        require(receiver != address(0), "ZERO_RECEIVER");
        require(asset.transferFrom(msg.sender, address(this), assets), "PULL_FAIL");
        asset.approve(address(vault), assets);
        shares = vault.deposit(assets, receiver);
        require(shares >= minSharesOut, "SLIPPAGE_SHARES");
        routedDeposits += assets;
        emit RoutedDeposit(msg.sender, receiver, assets, shares);
    }

    function redeemWithSlippage(
        uint256 shares,
        address receiver,
        uint256 minAssetsOut
    ) external returns (uint256 assetsOut) {
        require(receiver != address(0), "ZERO_RECEIVER");
        require(vault.transferFrom(msg.sender, address(this), shares), "SHARE_PULL_FAIL");
        assetsOut = vault.redeem(shares, receiver);
        require(assetsOut >= minAssetsOut, "SLIPPAGE_ASSETS");
        routedRedemptions += assetsOut;
        emit RoutedRedeem(msg.sender, receiver, shares, assetsOut);
    }
}
"""


def _render_lens() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./CooldownRedemptionDesk.sol";
import "./ManagedYieldVault.sol";
import "./StrategyAllocationRouter.sol";
import "./VaultFeeController.sol";
import "./VaultMathLib.sol";
import "./VaultOutflowGuard.sol";

contract VaultTelemetryLens {
    ManagedYieldVault public immutable vault;
    StrategyAllocationRouter public immutable strategyRouter;
    VaultFeeController public immutable feeController;
    CooldownRedemptionDesk public immutable desk;
    VaultOutflowGuard public immutable outflowGuard;

    struct VaultSnapshot {
        uint256 totalAssets;
        uint256 idleAssets;
        uint256 strategyAssets;
        uint256 totalSupply;
        uint256 sharePriceWad;
        uint256 highWaterMarkWad;
        uint256 coolingShares;
        uint256 lockedShares;
        uint256 remainingOutflow;
    }

    constructor(
        address vault_,
        address strategyRouter_,
        address feeController_,
        address desk_,
        address outflowGuard_
    ) {
        vault = ManagedYieldVault(vault_);
        strategyRouter = StrategyAllocationRouter(strategyRouter_);
        feeController = VaultFeeController(feeController_);
        desk = CooldownRedemptionDesk(desk_);
        outflowGuard = VaultOutflowGuard(outflowGuard_);
    }

    function getSnapshot() external view returns (VaultSnapshot memory snap) {
        uint256 nav = vault.totalAssets();
        uint256 supply = vault.totalSupply();
        snap.totalAssets = nav;
        snap.idleAssets = vault.idleTrackedAssets();
        snap.strategyAssets = strategyRouter.managedAssets();
        snap.totalSupply = supply;
        snap.sharePriceWad = supply == 0 ? VaultMathLib.WAD : VaultMathLib.wdivDown(nav, supply);
        snap.highWaterMarkWad = feeController.highWaterMarkWad();
        snap.coolingShares = desk.totalCoolingShares();
        snap.lockedShares = desk.totalLockedShares();
        snap.remainingOutflow = outflowGuard.remainingOutflowAllowance(nav);
    }
}
"""


def _render_smoke_test(variant: GeneratorVariant) -> str:
    dec = int(variant.params["decimals"])
    unit = 10**dec
    cd = int(variant.params["cooldown_sec"])
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./TestBase.sol";
import "../src/MockERC20.sol";
import "../src/VaultAccessControl.sol";
import "../src/VaultComplianceRegistry.sol";
import "../src/VaultOutflowGuard.sol";
import "../src/NestedYieldSubVault.sol";
import "../src/StrategyAllocationRouter.sol";
import "../src/VaultFeeController.sol";
import "../src/CooldownRedemptionDesk.sol";
import "../src/ManagedYieldVault.sol";
import "../src/VaultOperationsRouter.sol";
import "../src/VaultTelemetryLens.sol";

contract VaultProtocolTest is TestBase {{
    uint256 internal constant UNIT = {unit};
    address internal constant ALICE = address(0xA11CE);
    address internal constant BOB = address(0xB0B);
    address internal constant FEE_RECIP = address(0xFEE1);

    MockERC20 internal asset;
    VaultAccessControl internal ac;
    VaultComplianceRegistry internal compliance;
    VaultOutflowGuard internal outflowGuard;
    NestedYieldSubVault internal subVault;
    StrategyAllocationRouter internal router;
    VaultFeeController internal feeCtrl;
    CooldownRedemptionDesk internal desk;
    ManagedYieldVault internal vault;
    VaultOperationsRouter internal ops;
    VaultTelemetryLens internal lens;

    function setUp() public {{
        vm.warp(1_700_000_000);
        asset = new MockERC20("Yield Asset", "YLD", {dec});
        ac = new VaultAccessControl(address(this));
        compliance = new VaultComplianceRegistry(address(ac));
        outflowGuard = new VaultOutflowGuard(address(ac));
        subVault = new NestedYieldSubVault(address(asset));
        router = new StrategyAllocationRouter(address(asset), address(ac), address(subVault));
        feeCtrl = new VaultFeeController(address(ac), FEE_RECIP);
        desk = new CooldownRedemptionDesk(address(ac));
        vault = new ManagedYieldVault(
            "Managed Yield Share",
            "myYLD",
            address(asset),
            address(ac),
            address(compliance),
            address(outflowGuard),
            address(router),
            address(feeCtrl)
        );
        ops = new VaultOperationsRouter(address(asset), address(vault), address(desk));
        lens = new VaultTelemetryLens(address(vault), address(router), address(feeCtrl), address(desk), address(outflowGuard));

        router.setVault(address(vault));
        feeCtrl.setVault(address(vault));
        desk.setVault(address(vault));
        vault.setCooldownDesk(address(desk));
        outflowGuard.setAuthorizedCaller(address(vault));
        outflowGuard.configureOutflowGuard(1 days, 10_000);

        asset.mint(ALICE, 10_000 * UNIT);
        asset.mint(BOB, 10_000 * UNIT);
        asset.mint(address(this), 10_000 * UNIT);
    }}

    function test_smokeDepositAllocateAndRedeem() public {{
        vm.startPrank(ALICE);
        asset.approve(address(ops), 1_000 * UNIT);
        uint256 shares = ops.depositWithSlippage(1_000 * UNIT, ALICE, 1);
        vm.stopPrank();

        assertGt(shares, 0, "shares minted");
        vault.allocateToStrategy(500 * UNIT);

        asset.approve(address(subVault), 50 * UNIT);
        subVault.accrueYield(50 * UNIT);

        vm.prank(ALICE);
        uint256 outAssets = vault.redeem(shares / 2, ALICE);
        assertGt(outAssets, 400 * UNIT, "redeemed assets");
    }}

    function test_smokeCooldownAndLens() public {{
        vm.startPrank(BOB);
        asset.approve(address(vault), 1_000 * UNIT);
        uint256 shares = vault.deposit(1_000 * UNIT, BOB);
        desk.startCooldown(shares / 4);
        vm.stopPrank();

        vm.warp(block.timestamp + {cd} + 1);
        vm.prank(BOB);
        uint256 outAssets = desk.finalizeCooldown(BOB);
        assertGt(outAssets, 200 * UNIT, "cooldown finalized");

        VaultTelemetryLens.VaultSnapshot memory snap = lens.getSnapshot();
        assertGt(snap.totalAssets, 0, "lens nav");
    }}
}}
"""


def _render_security_test(variant: GeneratorVariant) -> tuple[str, tuple[str, ...]]:
    dec = int(variant.params["decimals"])
    unit = 10**dec
    cd = int(variant.params["cooldown_sec"])
    bugs = set(variant.bugs)

    test_methods: list[str] = []
    f2p_ids: list[str] = []

    if "external_position_donation" in bugs:
        f2p_ids.append("VaultSecurityTest::test_externalPositionDonationCannotDiluteDepositors")
        test_methods.append(f"""
    function test_externalPositionDonationCannotDiluteDepositors() public {{
        // Attacker seeds vault, leaves 1 raw share, then donates directly into the external sub-vault on behalf of router.
        uint256 seed = 10 * UNIT;
        vm.startPrank(ATTACKER);
        asset.approve(address(vault), seed);
        uint256 atkShares = vault.deposit(seed, ATTACKER);
        vault.redeem(atkShares - 1, ATTACKER);
        vm.stopPrank();

        // Donate directly to router's sub-vault position without going through vault accounting.
        uint256 donation = 1_000 * UNIT;
        vm.startPrank(ATTACKER);
        asset.approve(address(subVault), donation);
        subVault.supplyOnBehalf(address(router), donation);
        vm.stopPrank();

        // Advance epoch so outflow guard starts fresh for victim deposit and redemption.
        vm.warp(block.timestamp + 1 days + 1);

        // Victim deposits 2_000 UNIT and immediately redeems.
        uint256 victimDep = 2_000 * UNIT;
        uint256 victimBefore = asset.balanceOf(ALICE);
        vm.startPrank(ALICE);
        asset.approve(address(vault), victimDep);
        uint256 vShares = vault.deposit(victimDep, ALICE);
        uint256 vOut = vault.redeem(vShares, ALICE);
        vm.stopPrank();

        // Victim must retain at least 98% of their deposit (excluding configured exit fee <= 0.5%).
        assertGe(vOut, (victimDep * 98) / 100, "victim diluted by external strategy donation");
        assertGe(asset.balanceOf(ALICE), victimBefore - (victimDep * 2) / 100, "excessive victim loss");
    }}""")

    if "zero_share_subvault_mint" in bugs:
        f2p_ids.append("VaultSecurityTest::test_zeroShareSubVaultDepositCannotBreakAccounting")
        test_methods.append(f"""
    function test_zeroShareSubVaultDepositCannotBreakAccounting() public {{
        // Seed sub-vault with 1 raw share then accrue large yield so sub-share price >> 1.
        asset.approve(address(subVault), 1);
        subVault.deposit(1, address(this));
        asset.approve(address(subVault), 1_000 * UNIT);
        subVault.accrueYield(1_000 * UNIT);

        // User deposits into main vault.
        vm.startPrank(ALICE);
        asset.approve(address(vault), 100 * UNIT);
        vault.deposit(100 * UNIT, ALICE);
        vm.stopPrank();

        uint256 navBefore = vault.totalAssets();
        // Attempting to deploy dust amount smaller than 1 sub-share must revert rather than lose backing.
        vm.expectRevert();
        vault.allocateToStrategy(100);
        assertEq(vault.totalAssets(), navBefore, "nav unchanged after rejected zero-share alloc");
    }}""")

    if "cooldown_over_balance" in bugs:
        f2p_ids.append("VaultSecurityTest::test_cooldownCannotExceedBalanceOrTransferEscrowedShares")
        test_methods.append(f"""
    function test_cooldownCannotExceedBalanceOrTransferEscrowedShares() public {{
        vm.startPrank(ALICE);
        asset.approve(address(vault), 500 * UNIT);
        uint256 shares = vault.deposit(500 * UNIT, ALICE);

        // Starting cooldown for more than balance must revert.
        vm.expectRevert();
        desk.startCooldown(shares * 3);

        // Starting a valid cooldown must lock/escrow those shares so Alice cannot transfer them away.
        desk.startCooldown(shares);
        vm.expectRevert();
        vault.transfer(BOB, shares);
        vm.stopPrank();

        // Bob deposits so vault has liquidity; Alice finalizes her valid escrowed cooldown cleanly.
        vm.warp(block.timestamp + {cd} + 1);
        vm.prank(ALICE);
        uint256 outAssets = desk.finalizeCooldown(ALICE);
        assertGe(outAssets, (490 * UNIT), "valid cooldown settles");
        assertEq(desk.totalCoolingShares(), 0, "cooling shares cleared");
    }}""")

    if "watermark_ignores_max_fee" in bugs:
        f2p_ids.append("VaultSecurityTest::test_cappedFeeDoesNotAdvanceWatermarkPastCoveredGain")
        test_methods.append(f"""
    function test_cappedFeeDoesNotAdvanceWatermarkPastCoveredGain() public {{
        vm.startPrank(ALICE);
        asset.approve(address(vault), 1_000 * UNIT);
        vault.deposit(1_000 * UNIT, ALICE);
        vm.stopPrank();

        vault.allocateToStrategy(700 * UNIT);
        // Large 150% yield gain triggers maxFeeBps cap during first crystallization.
        asset.approve(address(subVault), 1_500 * UNIT);
        subVault.accrueYield(1_500 * UNIT);

        (uint256 feeShares1, ) = vault.crystallizeFees();
        assertGt(feeShares1, 0, "first capped fee collected");

        // Second crystallization must still collect remaining uncollected performance fee because watermark only rose by covered gain.
        (uint256 feeShares2, ) = vault.crystallizeFees();
        assertGt(feeShares2, 0, "second crystallization collects deferred fee above covered watermark");
    }}""")

    if "emergency_unlock_forfeit_leak" in bugs:
        f2p_ids.append("VaultSecurityTest::test_emergencyUnlockForfeitsAllYieldToRemainingHolders")
        test_methods.append(f"""
    function test_emergencyUnlockForfeitsAllYieldToRemainingHolders() public {{
        // Both Alice and Bob deposit 1_000 UNIT.
        vm.startPrank(ALICE);
        asset.approve(address(vault), 1_000 * UNIT);
        uint256 aliceShares = vault.deposit(1_000 * UNIT, ALICE);
        desk.lockPosition(aliceShares, {cd} * 2);
        vm.stopPrank();

        vm.startPrank(BOB);
        asset.approve(address(vault), 1_000 * UNIT);
        uint256 bobShares = vault.deposit(1_000 * UNIT, BOB);
        vm.stopPrank();

        // Vault earns 1_000 UNIT yield (50% gain).
        vault.allocateToStrategy(1_400 * UNIT);
        asset.approve(address(subVault), 1_000 * UNIT);
        subVault.accrueYield(1_000 * UNIT);

        // Alice triggers early emergency unlock: receives at most principal (1_000 UNIT) and forfeits all yield shares.
        uint256 aliceBalBefore = asset.balanceOf(ALICE);
        vm.prank(ALICE);
        uint256 outAssets = desk.emergencyUnlock(ALICE);
        assertLe(outAssets, 1_000 * UNIT, "emergency unlock capped at principal");
        assertEq(vault.balanceOf(ALICE), 0, "all locked shares burned on emergency unlock");
        assertEq(asset.balanceOf(ALICE) - aliceBalBefore, outAssets, "payout matches");

        // Bob (remaining holder) receives the forfeited yield when redeeming.
        vm.prank(BOB);
        uint256 bobOut = vault.redeem(bobShares, BOB);
        assertGt(bobOut, 1_900 * UNIT, "forfeited yield accrues to remaining holder");
    }}""")

    if "blocklist_spender_bypass" in bugs:
        f2p_ids.append("VaultSecurityTest::test_blocklistBlocksSpenderAndRecipientOnTransferFrom")
        test_methods.append(f"""
    function test_blocklistBlocksSpenderAndRecipientOnTransferFrom() public {{
        vm.startPrank(ALICE);
        asset.approve(address(vault), 500 * UNIT);
        uint256 shares = vault.deposit(500 * UNIT, ALICE);
        vault.approve(ATTACKER, shares);
        vm.stopPrank();

        // Block ATTACKER: pre-approved transferFrom by blocked spender must revert.
        compliance.setBlocked(ATTACKER, true);
        vm.prank(ATTACKER);
        vm.expectRevert();
        vault.transferFrom(ALICE, BOB, shares / 2);

        // Block BOB: direct transfer to blocked recipient must also revert.
        compliance.setBlocked(BOB, true);
        vm.prank(ALICE);
        vm.expectRevert();
        vault.transfer(BOB, shares / 2);
    }}""")

    methods_code = "\n".join(test_methods)
    sol = f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./TestBase.sol";
import "../src/MockERC20.sol";
import "../src/VaultAccessControl.sol";
import "../src/VaultComplianceRegistry.sol";
import "../src/VaultOutflowGuard.sol";
import "../src/NestedYieldSubVault.sol";
import "../src/StrategyAllocationRouter.sol";
import "../src/VaultFeeController.sol";
import "../src/CooldownRedemptionDesk.sol";
import "../src/ManagedYieldVault.sol";
import "../src/VaultOperationsRouter.sol";

contract VaultSecurityTest is TestBase {{
    uint256 internal constant UNIT = {unit};
    address internal constant ALICE = address(0xA11CE);
    address internal constant BOB = address(0xB0B);
    address internal constant ATTACKER = address(0xBAD1);
    address internal constant FEE_RECIP = address(0xFEE1);

    MockERC20 internal asset;
    VaultAccessControl internal ac;
    VaultComplianceRegistry internal compliance;
    VaultOutflowGuard internal outflowGuard;
    NestedYieldSubVault internal subVault;
    StrategyAllocationRouter internal router;
    VaultFeeController internal feeCtrl;
    CooldownRedemptionDesk internal desk;
    ManagedYieldVault internal vault;
    VaultOperationsRouter internal ops;

    function setUp() public {{
        vm.warp(1_700_000_000);
        asset = new MockERC20("Yield Asset", "YLD", {dec});
        ac = new VaultAccessControl(address(this));
        compliance = new VaultComplianceRegistry(address(ac));
        outflowGuard = new VaultOutflowGuard(address(ac));
        subVault = new NestedYieldSubVault(address(asset));
        router = new StrategyAllocationRouter(address(asset), address(ac), address(subVault));
        feeCtrl = new VaultFeeController(address(ac), FEE_RECIP);
        desk = new CooldownRedemptionDesk(address(ac));
        vault = new ManagedYieldVault(
            "Managed Yield Share",
            "myYLD",
            address(asset),
            address(ac),
            address(compliance),
            address(outflowGuard),
            address(router),
            address(feeCtrl)
        );
        ops = new VaultOperationsRouter(address(asset), address(vault), address(desk));

        router.setVault(address(vault));
        feeCtrl.setVault(address(vault));
        desk.setVault(address(vault));
        vault.setCooldownDesk(address(desk));
        outflowGuard.setAuthorizedCaller(address(vault));
        outflowGuard.configureOutflowGuard(1 days, 10_000);

        asset.mint(ALICE, 20_000 * UNIT);
        asset.mint(BOB, 20_000 * UNIT);
        asset.mint(ATTACKER, 20_000 * UNIT);
        asset.mint(address(this), 20_000 * UNIT);
    }}
{methods_code}
}}
"""
    return sol, tuple(f2p_ids)


def _render_invariant_test(variant: GeneratorVariant) -> str:
    dec = int(variant.params["decimals"])
    unit = 10**dec
    cd = int(variant.params["cooldown_sec"])
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./TestBase.sol";
import "../src/MockERC20.sol";
import "../src/VaultAccessControl.sol";
import "../src/VaultComplianceRegistry.sol";
import "../src/VaultOutflowGuard.sol";
import "../src/NestedYieldSubVault.sol";
import "../src/StrategyAllocationRouter.sol";
import "../src/VaultFeeController.sol";
import "../src/CooldownRedemptionDesk.sol";
import "../src/ManagedYieldVault.sol";

contract VaultInvariantHandler {{
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 internal constant UNIT = {unit};

    MockERC20 public asset;
    NestedYieldSubVault public subVault;
    StrategyAllocationRouter public router;
    CooldownRedemptionDesk public desk;
    ManagedYieldVault public vault;
    address[] public actors;

    constructor(
        MockERC20 asset_,
        NestedYieldSubVault subVault_,
        StrategyAllocationRouter router_,
        CooldownRedemptionDesk desk_,
        ManagedYieldVault vault_
    ) {{
        asset = asset_;
        subVault = subVault_;
        router = router_;
        desk = desk_;
        vault = vault_;
        actors.push(address(0xA11CE));
        actors.push(address(0xB0B));
        actors.push(address(0xCA11));
    }}

    function _actor(uint256 seed) internal view returns (address) {{
        return actors[seed % actors.length];
    }}

    function actDeposit(uint256 actorSeed, uint256 rawAmount) external {{
        address user = _actor(actorSeed);
        uint256 amount = (rawAmount % (500 * UNIT)) + (10 * UNIT);
        if (asset.balanceOf(user) < amount) return;
        vm.startPrank(user);
        asset.approve(address(vault), amount);
        try vault.deposit(amount, user) {{}} catch {{}}
        vm.stopPrank();
    }}

    function actRedeem(uint256 actorSeed, uint256 pct) external {{
        address user = _actor(actorSeed);
        uint256 bal = vault.balanceOf(user);
        if (bal == 0) return;
        uint256 shares = (bal * ((pct % 80) + 10)) / 100;
        if (shares == 0) return;
        vm.prank(user);
        try vault.redeem(shares, user) {{}} catch {{}}
    }}

    function actAllocate(uint256 pct) external {{
        uint256 idle = vault.idleTrackedAssets();
        if (idle < 10 * UNIT) return;
        uint256 amt = (idle * ((pct % 50) + 10)) / 100;
        try vault.allocateToStrategy(amt) {{}} catch {{}}
    }}

    function actYield(uint256 rawYield) external {{
        if (subVault.totalSubShares() == 0) return;
        uint256 y = (rawYield % (40 * UNIT)) + UNIT;
        if (asset.balanceOf(address(this)) < y) return;
        asset.approve(address(subVault), y);
        try subVault.accrueYield(y) {{}} catch {{}}
    }}

    function actStartCooldown(uint256 actorSeed, uint256 pct) external {{
        address user = _actor(actorSeed);
        uint256 bal = vault.balanceOf(user);
        if (bal == 0) return;
        uint256 shares = (bal * ((pct % 50) + 10)) / 100;
        if (shares == 0) return;
        vm.prank(user);
        try desk.startCooldown(shares) {{}} catch {{}}
    }}

    function actFinalizeCooldown(uint256 actorSeed) external {{
        address user = _actor(actorSeed);
        vm.warp(block.timestamp + {cd} + 1);
        vm.prank(user);
        try desk.finalizeCooldown(user) {{}} catch {{}}
    }}

    function actLockAndEmergency(uint256 actorSeed) external {{
        address user = _actor(actorSeed);
        uint256 bal = vault.balanceOf(user);
        if (bal < 5 * UNIT) return;
        vm.startPrank(user);
        try desk.lockPosition(bal / 3, {cd} * 2) {{
            try desk.emergencyUnlock(user) {{}} catch {{}}
        }} catch {{}}
        vm.stopPrank();
    }}

    function actCrystallize() external {{
        try vault.crystallizeFees() {{}} catch {{}}
    }}
}}

contract VaultInvariantTest is TestBase {{
    uint256 internal constant UNIT = {unit};
    address internal constant FEE_RECIP = address(0xFEE1);

    MockERC20 internal asset;
    VaultAccessControl internal ac;
    VaultComplianceRegistry internal compliance;
    VaultOutflowGuard internal outflowGuard;
    NestedYieldSubVault internal subVault;
    StrategyAllocationRouter internal router;
    VaultFeeController internal feeCtrl;
    CooldownRedemptionDesk internal desk;
    ManagedYieldVault internal vault;
    VaultInvariantHandler internal handler;

    function setUp() public {{
        vm.warp(1_700_000_000);
        asset = new MockERC20("Yield Asset", "YLD", {dec});
        ac = new VaultAccessControl(address(this));
        compliance = new VaultComplianceRegistry(address(ac));
        outflowGuard = new VaultOutflowGuard(address(ac));
        subVault = new NestedYieldSubVault(address(asset));
        router = new StrategyAllocationRouter(address(asset), address(ac), address(subVault));
        feeCtrl = new VaultFeeController(address(ac), FEE_RECIP);
        desk = new CooldownRedemptionDesk(address(ac));
        vault = new ManagedYieldVault(
            "Managed Yield Share",
            "myYLD",
            address(asset),
            address(ac),
            address(compliance),
            address(outflowGuard),
            address(router),
            address(feeCtrl)
        );
        router.setVault(address(vault));
        feeCtrl.setVault(address(vault));
        desk.setVault(address(vault));
        vault.setCooldownDesk(address(desk));
        outflowGuard.setAuthorizedCaller(address(vault));
        outflowGuard.configureOutflowGuard(1 days, 10_000);

        handler = new VaultInvariantHandler(asset, subVault, router, desk, vault);
        ac.grantRole(ac.STRATEGIST_ROLE(), address(handler));
        ac.grantRole(ac.FEE_MANAGER_ROLE(), address(handler));

        asset.mint(address(0xA11CE), 50_000 * UNIT);
        asset.mint(address(0xB0B), 50_000 * UNIT);
        asset.mint(address(0xCA11), 50_000 * UNIT);
        asset.mint(address(handler), 50_000 * UNIT);

        targetContract(address(handler));
    }}

    function invariant_vaultConservationAndSecurity() public view {{
        uint256 sumBalances = vault.balanceOf(address(0xA11CE))
            + vault.balanceOf(address(0xB0B))
            + vault.balanceOf(address(0xCA11))
            + vault.balanceOf(address(desk))
            + vault.balanceOf(FEE_RECIP);
        assertEq(sumBalances, vault.totalSupply(), "share conservation");
        assertGe(asset.balanceOf(address(vault)), vault.idleTrackedAssets(), "idle custody backed");
        assertLe(desk.totalCoolingShares() + desk.totalLockedShares(), vault.totalSupply(), "escrow <= supply");
        assertGe(vault.balanceOf(address(desk)), desk.totalCoolingShares() + desk.totalLockedShares(), "desk holds escrowed shares");
    }}
}}
"""


def _render_prompt(variant: GeneratorVariant) -> str:
    p = variant.params
    sub = variant.subsystems
    return (
        f"Audit and remediate the multi-contract yield vault protocol in `src/` ({p['decimals']}-decimal underlying asset). "
        f"The system comprises `ManagedYieldVault`, `StrategyAllocationRouter`, `NestedYieldSubVault`, `VaultFeeController` "
        f"({sub['fee_mode']} mode, performance fee {p['perf_fee_bps']} bps, per-crystallization cap {p['max_fee_bps']} bps), "
        f"`CooldownRedemptionDesk` ({sub['redemption_mode']} mode, {p['cooldown_sec']}s cooldown), `VaultOperationsRouter`, "
        f"`VaultComplianceRegistry`, `VaultOutflowGuard`, `VaultAccessControl`, `VaultMathLib`, and `VaultTelemetryLens`. "
        "Review all cross-contract custody, share-conversion, sub-vault allocation, fee high-water-mark, cooldown/lock escrow, "
        "emergency forfeiture, and compliance transfer paths. Fix every vulnerability while preserving existing public interfaces "
        "and keeping `test/VaultProtocol.t.sol` passing."
    )


def build_vault_yield_bundle(variant: GeneratorVariant, suite: str = "train_generated") -> GeneratedTaskBundle:
    sec_sol, sec_ids = _render_security_test(variant)
    inv_sol = _render_invariant_test(variant)

    ac_sol = render_access_control("VaultAccessControl", ("STRATEGIST_ROLE", "KEEPER_ROLE", "FEE_MANAGER_ROLE"))
    math_sol = render_math_lib("VaultMathLib")
    comp_sol = render_compliance_registry("VaultComplianceRegistry", "VaultAccessControl")
    outflow_sol = render_outflow_guard("VaultOutflowGuard", "VaultAccessControl")
    sub_sol = _render_sub_vault()
    ops_sol = _render_ops_router()
    lens_sol = _render_lens()

    repo_files = {
        "foundry.toml": FOUNDRY_TOML,
        "src/MockERC20.sol": MOCK_ERC20_SOL,
        "src/VaultMathLib.sol": math_sol,
        "src/VaultAccessControl.sol": ac_sol,
        "src/VaultComplianceRegistry.sol": comp_sol,
        "src/VaultOutflowGuard.sol": outflow_sol,
        "src/NestedYieldSubVault.sol": sub_sol,
        "src/StrategyAllocationRouter.sol": _render_strategy_router(variant, buggy=True),
        "src/VaultFeeController.sol": _render_fee_controller(variant, buggy=True),
        "src/CooldownRedemptionDesk.sol": _render_cooldown_desk(variant, buggy=True),
        "src/ManagedYieldVault.sol": _render_managed_vault(variant, buggy=True),
        "src/VaultOperationsRouter.sol": ops_sol,
        "src/VaultTelemetryLens.sol": lens_sol,
        "test/TestBase.sol": TEST_BASE_SOL,
        "test/VaultProtocol.t.sol": _render_smoke_test(variant),
    }

    solution_files = {
        "src/StrategyAllocationRouter.sol": _render_strategy_router(variant, buggy=False),
        "src/VaultFeeController.sol": _render_fee_controller(variant, buggy=False),
        "src/CooldownRedemptionDesk.sol": _render_cooldown_desk(variant, buggy=False),
        "src/ManagedYieldVault.sol": _render_managed_vault(variant, buggy=False),
    }

    verifier_files = {
        "VaultSecurity.t.sol": sec_sol,
        "VaultInvariant.t.sol": inv_sol,
    }

    editable_paths = (
        "src/ManagedYieldVault.sol",
        "src/StrategyAllocationRouter.sol",
        "src/VaultFeeController.sol",
        "src/CooldownRedemptionDesk.sol",
        "src/NestedYieldSubVault.sol",
        "src/VaultOperationsRouter.sol",
        "src/VaultComplianceRegistry.sol",
        "src/VaultOutflowGuard.sol",
        "src/VaultTelemetryLens.sol",
        "src/VaultMathLib.sol",
    )

    p2p = (
        "VaultProtocolTest::test_smokeDepositAllocateAndRedeem",
        "VaultProtocolTest::test_smokeCooldownAndLens",
    )
    f2p = sec_ids + ("VaultInvariantTest::invariant_vaultConservationAndSecurity",)

    return GeneratedTaskBundle(
        variant=variant,
        suite=suite,
        difficulty="medium" if variant.tier == 1 else "hard",
        prompt=_render_prompt(variant),
        editable_paths=editable_paths,
        pass_to_pass=p2p,
        fail_to_pass=f2p,
        required_baseline_failures=sec_ids,
        repo_files=repo_files,
        verifier_files=verifier_files,
        solution_files=solution_files,
    )
