from __future__ import annotations

from itertools import combinations

from generator.spec import (
    FOUNDRY_TOML,
    MOCK_ERC20_SOL,
    TEST_BASE_SOL,
    GeneratedTaskBundle,
    GeneratorVariant,
)

ALL_BUGS = (
    "inflation_donation",
    "rounding_direction",
    "strategy_omitted",
    "fee_sweep_principal",
)

BUG_TO_TEST = {
    "inflation_donation": "VaultYieldSecurityTest::test_firstDepositorDonationCannotStealVictimDeposit",
    "rounding_direction": "VaultYieldSecurityTest::test_mintAndWithdrawRoundInVaultFavor",
    "strategy_omitted": "VaultYieldSecurityTest::test_strategyDeploymentDoesNotDiluteSharePrice",
    "fee_sweep_principal": "VaultYieldSecurityTest::test_feeSweepCannotDrainLpPrincipal",
}

PARAMETER_PROFILES = [
    {"decimals": 18, "fee_bps": 1000, "token_name": "Yield USD", "token_sym": "YUSD", "domain": "Treasury Yield Vault"},
    {"decimals": 6, "fee_bps": 500, "token_name": "USD Coin", "token_sym": "USDC", "domain": "Stablecoin Yield Vault"},
    {"decimals": 8, "fee_bps": 1200, "token_name": "Wrapped BTC", "token_sym": "WBTC", "domain": "BTC Strategy Vault"},
    {"decimals": 18, "fee_bps": 800, "token_name": "Staked ETH", "token_sym": "SETH", "domain": "ETH Liquidity Vault"},
    {"decimals": 6, "fee_bps": 1500, "token_name": "Dollar Reserve", "token_sym": "USDR", "domain": "Reserve Yield Vault"},
    {"decimals": 18, "fee_bps": 600, "token_name": "Synthetic Dollar", "token_sym": "SUSD", "domain": "Credit Strategy Vault"},
    {"decimals": 8, "fee_bps": 1000, "token_name": "Bridged BTC", "token_sym": "BBTC", "domain": "BTC Yield Aggregator"},
    {"decimals": 6, "fee_bps": 750, "token_name": "Euro Stable", "token_sym": "EURS", "domain": "FX Strategy Vault"},
    {"decimals": 18, "fee_bps": 1250, "token_name": "Liquid ETH", "token_sym": "LETH", "domain": "Restaking Yield Vault"},
    {"decimals": 6, "fee_bps": 900, "token_name": "Institutional USD", "token_sym": "IUSD", "domain": "Prime Yield Vault"},
    {"decimals": 18, "fee_bps": 1100, "token_name": "Multi-Strategy USD", "token_sym": "MUSD", "domain": "Allocator Yield Vault"},
]


def list_vault_yield_variants() -> list[GeneratorVariant]:
    subsets: list[tuple[str, ...]] = []
    for k in (2, 3, 4):
        subsets.extend(combinations(ALL_BUGS, k))

    variants: list[GeneratorVariant] = []
    for idx, bugs in enumerate(subsets[:10], start=1):
        prof = PARAMETER_PROFILES[(idx - 1) % len(PARAMETER_PROFILES)]
        task_id = f"gen_vault_{idx:02d}_d{prof['decimals']}_f{prof['fee_bps']}"
        variants.append(
            GeneratorVariant(
                task_id=task_id,
                family="vault_yield",
                title=f"{prof['domain']} ({prof['decimals']}-Decimal Accounting and Strategy Allocation)",
                category="defi_vault_accounting",
                bugs=bugs,
                params=dict(prof),
            )
        )
    return variants


def _vault_access_control_sol() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title VaultAccessControl
/// @notice Role registry separating governance, strategy operators, and emergency guardians.
contract VaultAccessControl {
    address public owner;
    bool public paused;

    mapping(address => bool) public isOperator;
    mapping(address => bool) public isGuardian;

    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event OperatorUpdated(address indexed account, bool allowed);
    event GuardianUpdated(address indexed account, bool allowed);
    event PauseUpdated(bool paused);

    modifier onlyOwner() {
        require(msg.sender == owner, "ONLY_OWNER");
        _;
    }

    modifier onlyOperator() {
        require(msg.sender == owner || isOperator[msg.sender], "ONLY_OPERATOR");
        _;
    }

    modifier onlyGuardian() {
        require(msg.sender == owner || isGuardian[msg.sender], "ONLY_GUARDIAN");
        _;
    }

    constructor() {
        owner = msg.sender;
        isOperator[msg.sender] = true;
        isGuardian[msg.sender] = true;
    }

    function transferOwnership(address nextOwner) external onlyOwner {
        require(nextOwner != address(0), "ZERO_OWNER");
        address prev = owner;
        owner = nextOwner;
        emit OwnershipTransferred(prev, nextOwner);
    }

    function setOperator(address account, bool allowed) external onlyOwner {
        require(account != address(0), "ZERO_ACCOUNT");
        isOperator[account] = allowed;
        emit OperatorUpdated(account, allowed);
    }

    function setGuardian(address account, bool allowed) external onlyOwner {
        require(account != address(0), "ZERO_ACCOUNT");
        isGuardian[account] = allowed;
        emit GuardianUpdated(account, allowed);
    }

    function setPaused(bool nextPaused) external onlyGuardian {
        paused = nextPaused;
        emit PauseUpdated(nextPaused);
    }
}
"""


def _vault_math_lib_sol() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title VaultMathLib
/// @notice Checked rounding helpers for vault share/asset conversions and fee computation.
library VaultMathLib {
    uint256 internal constant BPS = 10_000;

    function mulDivDown(uint256 x, uint256 y, uint256 denominator) internal pure returns (uint256) {
        require(denominator > 0, "ZERO_DENOM");
        return (x * y) / denominator;
    }

    function mulDivUp(uint256 x, uint256 y, uint256 denominator) internal pure returns (uint256) {
        require(denominator > 0, "ZERO_DENOM");
        uint256 prod = x * y;
        if (prod == 0) return 0;
        return (prod - 1) / denominator + 1;
    }

    function applyBpsUp(uint256 amount, uint256 bps) internal pure returns (uint256) {
        if (amount == 0 || bps == 0) return 0;
        return (amount * bps + BPS - 1) / BPS;
    }

    function applyBpsDown(uint256 amount, uint256 bps) internal pure returns (uint256) {
        return (amount * bps) / BPS;
    }
}
"""


def _yield_strategy_adapter_sol() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";

/// @title YieldStrategyAdapter
/// @notice Custodies capital deployed by ManagedYieldVault and returns principal or harvested yield.
contract YieldStrategyAdapter {
    MockERC20 public immutable asset;
    address public immutable admin;
    address public vault;

    uint256 public totalDeployed;
    uint256 public cumulativeYieldReported;

    event CapitalDeployed(uint256 amount);
    event CapitalRecalled(uint256 amount);
    event YieldForwarded(uint256 amount);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    modifier onlyVault() {
        require(msg.sender == vault, "ONLY_VAULT");
        _;
    }

    constructor(address _asset) {
        require(_asset != address(0), "ZERO_ASSET");
        asset = MockERC20(_asset);
        admin = msg.sender;
    }

    function setVault(address _vault) external onlyAdmin {
        require(_vault != address(0), "ZERO_VAULT");
        vault = _vault;
    }

    function deploy(uint256 amount) external onlyVault {
        require(amount > 0, "ZERO_AMOUNT");
        require(asset.transferFrom(vault, address(this), amount), "DEPLOY_PULL_FAILED");
        totalDeployed += amount;
        emit CapitalDeployed(amount);
    }

    function recall(uint256 amount) external onlyVault {
        require(amount > 0 && amount <= totalDeployed, "INVALID_RECALL");
        totalDeployed -= amount;
        require(asset.transfer(vault, amount), "RECALL_TRANSFER_FAILED");
        emit CapitalRecalled(amount);
    }

    function forwardYield(uint256 profit) external onlyVault {
        require(profit > 0, "ZERO_PROFIT");
        require(asset.balanceOf(address(this)) >= totalDeployed + profit, "INSUFFICIENT_SURPLUS");
        cumulativeYieldReported += profit;
        require(asset.transfer(vault, profit), "YIELD_TRANSFER_FAILED");
        emit YieldForwarded(profit);
    }
}
"""


def _vault_fee_collector_sol() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";

/// @title VaultFeeCollector
/// @notice Treasury receiver tracking protocol fee receipts swept from ManagedYieldVault.
contract VaultFeeCollector {
    MockERC20 public immutable asset;
    address public immutable treasury;
    uint256 public totalReceived;

    event FeesLogged(address indexed caller, uint256 amount);

    constructor(address _asset, address _treasury) {
        require(_asset != address(0) && _treasury != address(0), "ZERO_ADDR");
        asset = MockERC20(_asset);
        treasury = _treasury;
    }

    function notifyReceipt(uint256 amount) external {
        require(amount > 0, "ZERO_AMOUNT");
        totalReceived += amount;
        emit FeesLogged(msg.sender, amount);
    }

    function collectorBalance() external view returns (uint256) {
        return asset.balanceOf(address(this));
    }
}
"""


def _managed_yield_vault_sol(active_bugs: set[str]) -> str:
    bug_inflation = "inflation_donation" in active_bugs
    bug_rounding = "rounding_direction" in active_bugs
    bug_strategy = "strategy_omitted" in active_bugs
    bug_fee_sweep = "fee_sweep_principal" in active_bugs

    if bug_inflation and bug_strategy:
        total_assets_body = """        uint256 bal = asset.balanceOf(address(this));
        return bal > accruedFees ? bal - accruedFees : 0;"""
    elif bug_inflation and not bug_strategy:
        total_assets_body = """        uint256 bal = asset.balanceOf(address(this));
        uint256 idle = bal > accruedFees ? bal - accruedFees : 0;
        return idle + strategy.totalDeployed();"""
    elif (not bug_inflation) and bug_strategy:
        total_assets_body = """        return trackedIdle;"""
    else:
        total_assets_body = """        return trackedIdle + strategy.totalDeployed();"""

    if bug_inflation:
        preview_deposit_body = """        uint256 supply = totalShares;
        uint256 ta = totalAssets();
        if (supply == 0 || ta == 0) return assets;
        return VaultMathLib.mulDivDown(assets, supply, ta);"""
        preview_redeem_body = """        uint256 supply = totalShares;
        if (supply == 0) return shares;
        return VaultMathLib.mulDivDown(shares, totalAssets(), supply);"""
        mint_round_fn = "mulDivDown" if bug_rounding else "mulDivUp"
        withdraw_round_fn = "mulDivDown" if bug_rounding else "mulDivUp"
        preview_mint_body = f"""        uint256 supply = totalShares;
        uint256 ta = totalAssets();
        if (supply == 0 || ta == 0) return shares;
        return VaultMathLib.{mint_round_fn}(shares, ta, supply);"""
        preview_withdraw_body = f"""        uint256 supply = totalShares;
        uint256 ta = totalAssets();
        if (supply == 0 || ta == 0) return assets;
        return VaultMathLib.{withdraw_round_fn}(assets, supply, ta);"""
    else:
        preview_deposit_body = """        return VaultMathLib.mulDivDown(assets, totalShares + VIRTUAL_SHARES, totalAssets() + VIRTUAL_ASSETS);"""
        preview_redeem_body = """        return VaultMathLib.mulDivDown(shares, totalAssets() + VIRTUAL_ASSETS, totalShares + VIRTUAL_SHARES);"""
        mint_round_fn = "mulDivDown" if bug_rounding else "mulDivUp"
        withdraw_round_fn = "mulDivDown" if bug_rounding else "mulDivUp"
        preview_mint_body = f"""        return VaultMathLib.{mint_round_fn}(shares, totalAssets() + VIRTUAL_ASSETS, totalShares + VIRTUAL_SHARES);"""
        preview_withdraw_body = f"""        return VaultMathLib.{withdraw_round_fn}(assets, totalShares + VIRTUAL_SHARES, totalAssets() + VIRTUAL_ASSETS);"""

    deposit_zero_guard = "" if bug_inflation else '\n        require(shares > 0, "ZERO_SHARES");'
    mint_zero_guard = "" if bug_rounding else '\n        require(assets > 0, "ZERO_ASSETS");'
    withdraw_zero_guard = "" if bug_rounding else '\n        require(shares > 0, "ZERO_SHARES");'

    if bug_fee_sweep:
        sweep_body = """        require(to != address(0), "ZERO_TO");
        swept = asset.balanceOf(address(this));
        require(swept > 0, "NO_FEES");
        accruedFees = 0;
        require(asset.transfer(to, swept), "SWEEP_FAILED");
        emit FeesSwept(to, swept);"""
    else:
        sweep_body = """        require(to != address(0), "ZERO_TO");
        swept = accruedFees;
        require(swept > 0, "NO_FEES");
        accruedFees = 0;
        require(asset.transfer(to, swept), "SWEEP_FAILED");
        emit FeesSwept(to, swept);"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {{MockERC20}} from "./MockERC20.sol";
import {{VaultAccessControl}} from "./VaultAccessControl.sol";
import {{VaultMathLib}} from "./VaultMathLib.sol";
import {{YieldStrategyAdapter}} from "./YieldStrategyAdapter.sol";

/// @title ManagedYieldVault
/// @notice Pooled ERC20 yield vault allocating idle liquidity to a strategy adapter and accruing performance fees.
contract ManagedYieldVault {{
    uint256 public constant VIRTUAL_SHARES = 1_000;
    uint256 public constant VIRTUAL_ASSETS = 1;
    uint256 public constant MAX_FEE_BPS = 2_500;

    MockERC20 public immutable asset;
    YieldStrategyAdapter public immutable strategy;
    VaultAccessControl public immutable access;

    uint256 public feeBps;
    uint256 public totalShares;
    uint256 public trackedIdle;
    uint256 public accruedFees;

    mapping(address => uint256) public sharesOf;

    event Deposited(address indexed caller, address indexed receiver, uint256 assets, uint256 shares);
    event Withdrawn(address indexed caller, address indexed receiver, uint256 assets, uint256 shares);
    event StrategyAllocated(uint256 amount);
    event StrategyRecalled(uint256 amount);
    event YieldHarvested(uint256 grossProfit, uint256 fee);
    event FeesSwept(address indexed to, uint256 amount);

    modifier whenNotPaused() {{
        require(!access.paused(), "PAUSED");
        _;
    }}

    modifier onlyOperator() {{
        require(msg.sender == access.owner() || access.isOperator(msg.sender), "ONLY_OPERATOR");
        _;
    }}

    modifier onlyOwner() {{
        require(msg.sender == access.owner(), "ONLY_OWNER");
        _;
    }}

    constructor(address _asset, address _strategy, address _access, uint256 _feeBps) {{
        require(_asset != address(0) && _strategy != address(0) && _access != address(0), "ZERO_ADDR");
        require(_feeBps <= MAX_FEE_BPS, "FEE_TOO_HIGH");
        asset = MockERC20(_asset);
        strategy = YieldStrategyAdapter(_strategy);
        access = VaultAccessControl(_access);
        feeBps = _feeBps;
    }}

    function totalAssets() public view returns (uint256) {{
{total_assets_body}
    }}

    function previewDeposit(uint256 assets) public view returns (uint256) {{
{preview_deposit_body}
    }}

    function previewMint(uint256 shares) public view returns (uint256) {{
{preview_mint_body}
    }}

    function previewWithdraw(uint256 assets) public view returns (uint256) {{
{preview_withdraw_body}
    }}

    function previewRedeem(uint256 shares) public view returns (uint256) {{
{preview_redeem_body}
    }}

    function deposit(uint256 assets, address receiver) external whenNotPaused returns (uint256 shares) {{
        require(receiver != address(0), "ZERO_RECEIVER");
        require(assets > 0, "ZERO_AMOUNT");
        shares = previewDeposit(assets);{deposit_zero_guard}

        require(asset.transferFrom(msg.sender, address(this), assets), "DEPOSIT_TRANSFER_FAILED");
        trackedIdle += assets;
        totalShares += shares;
        sharesOf[receiver] += shares;
        emit Deposited(msg.sender, receiver, assets, shares);
    }}

    function mint(uint256 shares, address receiver) external whenNotPaused returns (uint256 assets) {{
        require(receiver != address(0), "ZERO_RECEIVER");
        require(shares > 0, "ZERO_SHARES");
        assets = previewMint(shares);{mint_zero_guard}

        if (assets > 0) {{
            require(asset.transferFrom(msg.sender, address(this), assets), "MINT_TRANSFER_FAILED");
            trackedIdle += assets;
        }}
        totalShares += shares;
        sharesOf[receiver] += shares;
        emit Deposited(msg.sender, receiver, assets, shares);
    }}

    function withdraw(uint256 assets, address receiver) external whenNotPaused returns (uint256 shares) {{
        require(receiver != address(0), "ZERO_RECEIVER");
        require(assets > 0, "ZERO_AMOUNT");
        shares = previewWithdraw(assets);{withdraw_zero_guard}
        require(sharesOf[msg.sender] >= shares, "INSUFFICIENT_SHARES");
        require(trackedIdle >= assets, "INSUFFICIENT_IDLE");

        sharesOf[msg.sender] -= shares;
        totalShares -= shares;
        trackedIdle -= assets;
        require(asset.transfer(receiver, assets), "WITHDRAW_TRANSFER_FAILED");
        emit Withdrawn(msg.sender, receiver, assets, shares);
    }}

    function redeem(uint256 shares, address receiver) external whenNotPaused returns (uint256 assets) {{
        require(receiver != address(0), "ZERO_RECEIVER");
        require(shares > 0 && sharesOf[msg.sender] >= shares, "INSUFFICIENT_SHARES");
        assets = previewRedeem(shares);
        require(assets > 0, "ZERO_ASSETS");
        require(trackedIdle >= assets, "INSUFFICIENT_IDLE");

        sharesOf[msg.sender] -= shares;
        totalShares -= shares;
        trackedIdle -= assets;
        require(asset.transfer(receiver, assets), "REDEEM_TRANSFER_FAILED");
        emit Withdrawn(msg.sender, receiver, assets, shares);
    }}

    function allocateToStrategy(uint256 amount) external onlyOperator whenNotPaused {{
        require(amount > 0 && trackedIdle >= amount, "INSUFFICIENT_IDLE");
        trackedIdle -= amount;
        require(asset.approve(address(strategy), amount), "APPROVE_FAILED");
        strategy.deploy(amount);
        emit StrategyAllocated(amount);
    }}

    function recallFromStrategy(uint256 amount) external onlyOperator {{
        require(amount > 0, "ZERO_AMOUNT");
        strategy.recall(amount);
        trackedIdle += amount;
        emit StrategyRecalled(amount);
    }}

    function harvestYield(uint256 profit) external onlyOperator {{
        require(profit > 0, "ZERO_PROFIT");
        strategy.forwardYield(profit);
        uint256 fee = VaultMathLib.applyBpsUp(profit, feeBps);
        if (fee > profit) fee = profit;
        accruedFees += fee;
        trackedIdle += (profit - fee);
        emit YieldHarvested(profit, fee);
    }}

    function sweepProtocolFees(address to) external onlyOwner returns (uint256 swept) {{
{sweep_body}
    }}
}}
"""


def _vault_router_sol() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {ManagedYieldVault} from "./ManagedYieldVault.sol";

/// @title VaultRouter
/// @notice Slippage-checked deposit and redemption helper for ManagedYieldVault.
contract VaultRouter {
    ManagedYieldVault public immutable vault;
    MockERC20 public immutable asset;

    event RoutedDeposit(address indexed user, uint256 assets, uint256 shares);

    constructor(address _vault) {
        require(_vault != address(0), "ZERO_VAULT");
        vault = ManagedYieldVault(_vault);
        asset = vault.asset();
    }

    function depositWithSlippage(uint256 assets, uint256 minShares) external returns (uint256 shares) {
        require(assets > 0, "ZERO_AMOUNT");
        require(asset.transferFrom(msg.sender, address(this), assets), "PULL_FAILED");
        require(asset.approve(address(vault), assets), "APPROVE_FAILED");
        shares = vault.deposit(assets, msg.sender);
        require(shares >= minShares, "SLIPPAGE_SHARES");
        emit RoutedDeposit(msg.sender, assets, shares);
    }

    function previewDepositQuote(uint256 assets) external view returns (uint256) {
        return vault.previewDeposit(assets);
    }
}
"""


def _vault_lens_sol() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ManagedYieldVault} from "./ManagedYieldVault.sol";
import {YieldStrategyAdapter} from "./YieldStrategyAdapter.sol";

/// @title VaultLens
/// @notice Read-only telemetry aggregator for ManagedYieldVault state and strategy exposure.
contract VaultLens {
    struct VaultSnapshot {
        uint256 totalAssets;
        uint256 totalShares;
        uint256 trackedIdle;
        uint256 strategyDeployed;
        uint256 accruedFees;
        uint256 rawVaultBalance;
    }

    ManagedYieldVault public immutable vault;
    YieldStrategyAdapter public immutable strategy;

    constructor(address _vault) {
        require(_vault != address(0), "ZERO_VAULT");
        vault = ManagedYieldVault(_vault);
        strategy = vault.strategy();
    }

    function snapshot() external view returns (VaultSnapshot memory snap) {
        snap = VaultSnapshot({
            totalAssets: vault.totalAssets(),
            totalShares: vault.totalShares(),
            trackedIdle: vault.trackedIdle(),
            strategyDeployed: strategy.totalDeployed(),
            accruedFees: vault.accruedFees(),
            rawVaultBalance: vault.asset().balanceOf(address(vault))
        });
    }
}
"""


def _visible_test_sol(decimals: int, fee_bps: int, token_name: str, token_sym: str) -> str:
    unit = f"10 ** {decimals}"
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {{TestBase}} from "./TestBase.sol";
import {{MockERC20}} from "../src/MockERC20.sol";
import {{VaultAccessControl}} from "../src/VaultAccessControl.sol";
import {{YieldStrategyAdapter}} from "../src/YieldStrategyAdapter.sol";
import {{ManagedYieldVault}} from "../src/ManagedYieldVault.sol";
import {{VaultRouter}} from "../src/VaultRouter.sol";

contract VaultYieldTest is TestBase {{
    MockERC20 internal token;
    VaultAccessControl internal access;
    YieldStrategyAdapter internal strategy;
    ManagedYieldVault internal vault;
    VaultRouter internal router;

    address internal alice = address(0x1001);
    address internal bob = address(0x1002);
    uint256 internal constant UNIT = {unit};

    function setUp() public {{
        token = new MockERC20("{token_name}", "{token_sym}", {decimals});
        access = new VaultAccessControl();
        strategy = new YieldStrategyAdapter(address(token));
        vault = new ManagedYieldVault(address(token), address(strategy), address(access), {fee_bps});
        strategy.setVault(address(vault));
        router = new VaultRouter(address(vault));

        token.mint(alice, 500_000 * UNIT);
        token.mint(bob, 500_000 * UNIT);
        vm.prank(alice);
        token.approve(address(vault), type(uint256).max);
        vm.prank(alice);
        token.approve(address(router), type(uint256).max);
        vm.prank(bob);
        token.approve(address(vault), type(uint256).max);
    }}

    function test_basicDepositAndRedeemRoundTrip() public {{
        vm.prank(alice);
        uint256 shares = vault.deposit(10_000 * UNIT, alice);
        assertTrue(shares > 0, "expected shares");

        uint256 balBefore = token.balanceOf(alice);
        vm.prank(alice);
        uint256 out = vault.redeem(shares, alice);
        assertGe(out, 10_000 * UNIT - 10, "redeem payout unexpectedly low");
        assertEq(token.balanceOf(alice) - balBefore, out, "transfer mismatch");
    }}

    function test_strategyAllocationRecallAndYieldHarvest() public {{
        vm.prank(alice);
        uint256 shares = vault.deposit(100_000 * UNIT, alice);

        vault.allocateToStrategy(40_000 * UNIT);
        assertEq(strategy.totalDeployed(), 40_000 * UNIT, "deployed mismatch");

        token.mint(address(strategy), 5_000 * UNIT);
        vault.harvestYield(5_000 * UNIT);
        assertTrue(vault.accruedFees() > 0, "expected performance fee");

        vault.recallFromStrategy(40_000 * UNIT);
        assertEq(strategy.totalDeployed(), 0, "recall failed");

        vm.prank(alice);
        uint256 out = vault.redeem(shares, alice);
        assertTrue(out > 100_000 * UNIT, "alice should earn net yield");
    }}

    function test_routerDepositWithSlippage() public {{
        vm.prank(alice);
        uint256 quote = router.previewDepositQuote(5_000 * UNIT);
        vm.prank(alice);
        uint256 shares = router.depositWithSlippage(5_000 * UNIT, quote);
        assertEq(shares, quote, "router shares mismatch");
    }}
}}
"""


def _security_verifier_sol(decimals: int, fee_bps: int, token_name: str, token_sym: str) -> str:
    unit = f"10 ** {decimals}"
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {{TestBase}} from "./TestBase.sol";
import {{MockERC20}} from "../src/MockERC20.sol";
import {{VaultAccessControl}} from "../src/VaultAccessControl.sol";
import {{YieldStrategyAdapter}} from "../src/YieldStrategyAdapter.sol";
import {{ManagedYieldVault}} from "../src/ManagedYieldVault.sol";

contract VaultYieldSecurityTest is TestBase {{
    MockERC20 internal token;
    VaultAccessControl internal access;
    YieldStrategyAdapter internal strategy;
    ManagedYieldVault internal vault;

    address internal alice = address(0x2001);
    address internal victim = address(0x2002);
    address internal attacker = address(0x2003);
    address internal treasury = address(0x2004);
    uint256 internal constant UNIT = {unit};

    function setUp() public {{
        token = new MockERC20("{token_name}", "{token_sym}", {decimals});
        access = new VaultAccessControl();
        strategy = new YieldStrategyAdapter(address(token));
        vault = new ManagedYieldVault(address(token), address(strategy), address(access), {fee_bps});
        strategy.setVault(address(vault));

        address[3] memory actors = [alice, victim, attacker];
        for (uint256 i = 0; i < actors.length; i++) {{
            token.mint(actors[i], 1_000_000 * UNIT);
            vm.prank(actors[i]);
            token.approve(address(vault), type(uint256).max);
        }}
    }}

    function test_firstDepositorDonationCannotStealVictimDeposit() public {{
        // Attacker seeds vault with 1 wei and donates 10,000 units directly.
        vm.startPrank(attacker);
        uint256 atkShares = vault.deposit(1, attacker);
        require(token.transfer(address(vault), 10_000 * UNIT), "DONATION_FAILED");
        vm.stopPrank();

        // Victim deposits 15,000 units; even without reverting, victim must not lose material principal.
        uint256 victimDeposit = 15_000 * UNIT;
        vm.prank(victim);
        uint256 victimShares = vault.deposit(victimDeposit, victim);
        assertTrue(victimShares > 0, "victim received zero shares from donation attack");

        uint256 victimVal = vault.previewRedeem(victimShares);
        assertGe(victimVal, (victimDeposit * 99) / 100, "first-depositor donation stole victim value");

        // Attacker redeeming initial 1 wei share must not extract victim funds.
        uint256 atkVal = vault.previewRedeem(atkShares);
        assertLe(atkVal, 100, "attacker extracted donated/victim value");
    }}

    function test_mintAndWithdrawRoundInVaultFavor() public {{
        vm.prank(alice);
        vault.deposit(10_000 * UNIT, alice);

        // Push share price above 1:1 with non-integer ratio (10,000 shares vs >13,000 assets).
        vault.allocateToStrategy(5_000 * UNIT);
        token.mint(address(strategy), 3_333 * UNIT + 7);
        vault.harvestYield(3_333 * UNIT + 7);
        vault.recallFromStrategy(5_000 * UNIT);

        // An attacker with 0 shares must NOT be able to withdraw 1 wei for 0 shares burned.
        uint256 previewBurnFor1 = vault.previewWithdraw(1);
        assertTrue(previewBurnFor1 >= 1, "previewWithdraw(1) rounded down to 0 shares");

        // Withdraw must burn enough shares so vault value never leaks on withdraw.
        uint256 sampleOut = 100 * UNIT + 3;
        uint256 sharesNeeded = vault.previewWithdraw(sampleOut);
        assertGe(vault.previewRedeem(sharesNeeded), sampleOut - 1, "withdraw under-burned shares");

        // Mint must charge enough assets so vault value never leaks on mint.
        uint256 sampleShares = 100 * UNIT + 3;
        uint256 assetsNeeded = vault.previewMint(sampleShares);
        assertGe(vault.previewDeposit(assetsNeeded), sampleShares, "mint under-charged assets");
    }}

    function test_strategyDeploymentDoesNotDiluteSharePrice() public {{
        vm.prank(alice);
        uint256 aliceShares = vault.deposit(100_000 * UNIT, alice);

        vault.allocateToStrategy(60_000 * UNIT);
        assertGe(vault.totalAssets(), 100_000 * UNIT, "deployed strategy funds omitted from totalAssets");

        vm.prank(attacker);
        uint256 atkShares = vault.deposit(50_000 * UNIT, attacker);
        assertLe(atkShares, (aliceShares * 51) / 100, "attacker minted diluted shares during strategy deployment");

        vault.recallFromStrategy(60_000 * UNIT);
        vm.prank(attacker);
        uint256 atkOut = vault.redeem(atkShares, attacker);
        assertLe(atkOut, 50_000 * UNIT + 10, "attacker profited from strategy share dilution");
    }}

    function test_feeSweepCannotDrainLpPrincipal() public {{
        vm.prank(alice);
        uint256 aliceShares = vault.deposit(100_000 * UNIT, alice);

        vault.allocateToStrategy(40_000 * UNIT);
        token.mint(address(strategy), 10_000 * UNIT);
        vault.harvestYield(10_000 * UNIT);
        uint256 expectedFees = vault.accruedFees();
        assertTrue(expectedFees > 0, "expected non-zero fees");

        uint256 swept = vault.sweepProtocolFees(treasury);
        assertEq(swept, expectedFees, "fee sweep must transfer only accruedFees");
        assertEq(token.balanceOf(treasury), expectedFees, "treasury received wrong amount");

        vault.recallFromStrategy(40_000 * UNIT);
        vm.prank(alice);
        uint256 aliceOut = vault.redeem(aliceShares, alice);
        assertGe(aliceOut, 100_000 * UNIT, "fee sweep drained LP principal");
    }}
}}
"""


def _invariant_verifier_sol(decimals: int, fee_bps: int, token_name: str, token_sym: str) -> str:
    unit = f"10 ** {decimals}"
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {{TestBase}} from "./TestBase.sol";
import {{MockERC20}} from "../src/MockERC20.sol";
import {{VaultAccessControl}} from "../src/VaultAccessControl.sol";
import {{YieldStrategyAdapter}} from "../src/YieldStrategyAdapter.sol";
import {{ManagedYieldVault}} from "../src/ManagedYieldVault.sol";

interface VmLikeVault {{
    function prank(address) external;
}}

contract VaultYieldHandler {{
    MockERC20 public immutable token;
    YieldStrategyAdapter public immutable strategy;
    ManagedYieldVault public immutable vault;
    address public immutable admin;
    address public immutable treasury;
    address[3] public actors;
    uint256 public immutable unit;

    bool public roundingLeakDetected;
    bool public feeSweepOverdrew;

    constructor(
        MockERC20 _token,
        YieldStrategyAdapter _strategy,
        ManagedYieldVault _vault,
        address _treasury,
        address[3] memory _actors,
        uint256 _unit
    ) {{
        token = _token;
        strategy = _strategy;
        vault = _vault;
        admin = msg.sender;
        treasury = _treasury;
        actors = _actors;
        unit = _unit;
    }}

    function _vm() internal pure returns (VmLikeVault) {{
        return VmLikeVault(address(uint160(uint256(keccak256("hevm cheat code")))));
    }}

    function actDeposit(uint8 idxRaw, uint96 amtRaw) external {{
        address u = actors[idxRaw % 3];
        uint256 amt = (uint256(amtRaw) % (20_000 * unit)) + unit;
        if (token.balanceOf(u) < amt) return;
        _vm().prank(u);
        try vault.deposit(amt, u) {{}} catch {{}}
    }}

    function actWithdraw(uint8 idxRaw, uint96 amtRaw) external {{
        address u = actors[idxRaw % 3];
        uint256 maxIdle = vault.trackedIdle();
        if (maxIdle == 0) return;
        uint256 amt = (uint256(amtRaw) % maxIdle) + 1;
        uint256 previewShares = vault.previewWithdraw(amt);
        if (previewShares == 0) {{
            roundingLeakDetected = true;
        }}
        _vm().prank(u);
        try vault.withdraw(amt, u) {{}} catch {{}}
    }}

    function actRedeem(uint8 idxRaw, uint96 shareRaw) external {{
        address u = actors[idxRaw % 3];
        uint256 bal = vault.sharesOf(u);
        if (bal == 0) return;
        uint256 sh = (uint256(shareRaw) % bal) + 1;
        _vm().prank(u);
        try vault.redeem(sh, u) {{}} catch {{}}
    }}

    function actDonate(uint8 idxRaw, uint96 amtRaw) external {{
        address u = actors[idxRaw % 3];
        uint256 amt = (uint256(amtRaw) % (5_000 * unit)) + 1;
        if (token.balanceOf(u) < amt) return;
        _vm().prank(u);
        try token.transfer(address(vault), amt) {{}} catch {{}}
    }}

    function actAllocate(uint96 amtRaw) external {{
        uint256 idle = vault.trackedIdle();
        if (idle < unit) return;
        uint256 amt = (uint256(amtRaw) % idle) + 1;
        _vm().prank(admin);
        try vault.allocateToStrategy(amt) {{}} catch {{}}
    }}

    function actRecallAndHarvest(uint96 yieldRaw) external {{
        uint256 dep = strategy.totalDeployed();
        if (dep == 0) return;
        uint256 y = (uint256(yieldRaw) % (1_000 * unit)) + 1;
        token.mint(address(strategy), y);
        _vm().prank(admin);
        try vault.harvestYield(y) {{}} catch {{}}
        _vm().prank(admin);
        try vault.recallFromStrategy(dep / 2 + 1) {{}} catch {{}}
    }}

    function actSweepFees() external {{
        uint256 feesBefore = vault.accruedFees();
        if (feesBefore == 0) return;
        _vm().prank(admin);
        try vault.sweepProtocolFees(treasury) returns (uint256 swept) {{
            if (swept > feesBefore) {{
                feeSweepOverdrew = true;
            }}
        }} catch {{}}
    }}
}}

contract VaultYieldInvariantTest is TestBase {{
    MockERC20 internal token;
    VaultAccessControl internal access;
    YieldStrategyAdapter internal strategy;
    ManagedYieldVault internal vault;
    VaultYieldHandler internal handler;

    address[3] internal actors;
    address internal treasury = address(0x3099);
    uint256 internal constant UNIT = {unit};

    function setUp() public {{
        actors[0] = address(0x3001);
        actors[1] = address(0x3002);
        actors[2] = address(0x3003);

        token = new MockERC20("{token_name}", "{token_sym}", {decimals});
        access = new VaultAccessControl();
        strategy = new YieldStrategyAdapter(address(token));
        vault = new ManagedYieldVault(address(token), address(strategy), address(access), {fee_bps});
        strategy.setVault(address(vault));

        for (uint256 i = 0; i < 3; i++) {{
            token.mint(actors[i], 500_000 * UNIT);
            vm.prank(actors[i]);
            token.approve(address(vault), type(uint256).max);
        }}

        vm.prank(actors[0]);
        vault.deposit(50_000 * UNIT, actors[0]);

        handler = new VaultYieldHandler(token, strategy, vault, treasury, actors, UNIT);
        targetContract(address(handler));
    }}

    function invariant_vaultSolvencyAndFairAccounting() public view {{
        uint256 vaultBal = token.balanceOf(address(vault));
        uint256 stratBal = token.balanceOf(address(strategy));
        uint256 ta = vault.totalAssets();
        uint256 fees = vault.accruedFees();

        assertGe(vaultBal, vault.trackedIdle() + fees, "vault liquid balance below trackedIdle + accruedFees");
        assertGe(vaultBal + stratBal, ta + fees, "combined balance below totalAssets + accruedFees");
        assertGe(ta, vault.trackedIdle() + strategy.totalDeployed(), "totalAssets omitted deployed capital");
        assertFalse(handler.roundingLeakDetected(), "rounding leak allowed 0-share withdrawal");
        assertFalse(handler.feeSweepOverdrew(), "fee sweep drained beyond accruedFees");
    }}
}}
"""


def build_vault_yield_bundle(variant: GeneratorVariant, suite: str = "train_generated") -> GeneratedTaskBundle:
    decimals = int(variant.params["decimals"])
    fee_bps = int(variant.params["fee_bps"])
    token_name = str(variant.params["token_name"])
    token_sym = str(variant.params["token_sym"])
    active_bugs = set(variant.bugs)

    common_src = {
        "src/MockERC20.sol": MOCK_ERC20_SOL,
        "src/VaultAccessControl.sol": _vault_access_control_sol(),
        "src/VaultMathLib.sol": _vault_math_lib_sol(),
        "src/YieldStrategyAdapter.sol": _yield_strategy_adapter_sol(),
        "src/VaultFeeCollector.sol": _vault_fee_collector_sol(),
        "src/VaultRouter.sol": _vault_router_sol(),
        "src/VaultLens.sol": _vault_lens_sol(),
    }

    repo_files = {
        "foundry.toml": FOUNDRY_TOML,
        **common_src,
        "src/ManagedYieldVault.sol": _managed_yield_vault_sol(active_bugs),
        "test/TestBase.sol": TEST_BASE_SOL,
        "test/VaultYield.t.sol": _visible_test_sol(decimals, fee_bps, token_name, token_sym),
    }

    solution_files = {
        "src/ManagedYieldVault.sol": _managed_yield_vault_sol(set()),
    }

    verifier_files = {
        "VaultYieldSecurity.t.sol": _security_verifier_sol(decimals, fee_bps, token_name, token_sym),
        "VaultYieldInvariant.t.sol": _invariant_verifier_sol(decimals, fee_bps, token_name, token_sym),
    }

    editable_paths = (
        "src/ManagedYieldVault.sol",
        "src/YieldStrategyAdapter.sol",
        "src/VaultMathLib.sol",
        "src/VaultAccessControl.sol",
        "src/VaultFeeCollector.sol",
        "src/VaultRouter.sol",
        "src/VaultLens.sol",
    )

    pass_to_pass = (
        "VaultYieldTest::test_basicDepositAndRedeemRoundTrip",
        "VaultYieldTest::test_strategyAllocationRecallAndYieldHarvest",
        "VaultYieldTest::test_routerDepositWithSlippage",
    )

    fail_to_pass = (
        "VaultYieldSecurityTest::test_firstDepositorDonationCannotStealVictimDeposit",
        "VaultYieldSecurityTest::test_mintAndWithdrawRoundInVaultFavor",
        "VaultYieldSecurityTest::test_strategyDeploymentDoesNotDiluteSharePrice",
        "VaultYieldSecurityTest::test_feeSweepCannotDrainLpPrincipal",
        "VaultYieldInvariantTest::invariant_vaultSolvencyAndFairAccounting",
    )

    required_baseline_failures = tuple(BUG_TO_TEST[b] for b in variant.bugs)

    prompt = (
        "Perform a pre-launch security audit of the multi-contract pooled yield vault and strategy allocation "
        "protocol in `src/`.\n\n"
        "Protocol overview:\n"
        "- `ManagedYieldVault` accepts ERC20 deposits, mints proportional LP shares, supports exact-asset and "
        "exact-share exits, allocates idle capital to `YieldStrategyAdapter`, harvests strategy yield with a "
        "basis-point performance fee, and lets governance sweep protocol fees.\n"
        "- `VaultRouter` provides slippage-checked user deposit entrypoints; `VaultAccessControl`, "
        "`VaultMathLib`, `VaultFeeCollector`, and `VaultLens` provide governance, math, treasury tracking, "
        "and read-only telemetry.\n\n"
        "Audit the entire codebase in `src/` and fix every share-accounting, rounding, custody, and solvency "
        "vulnerability across all contracts. Preserve all existing constructor and external signatures and "
        "verify all tests in `test/VaultYield.t.sol` pass with `forge test`."
    )

    return GeneratedTaskBundle(
        variant=variant,
        suite=suite,
        difficulty="hard",
        prompt=prompt,
        editable_paths=editable_paths,
        pass_to_pass=pass_to_pass,
        fail_to_pass=fail_to_pass,
        required_baseline_failures=required_baseline_failures,
        repo_files=repo_files,
        verifier_files=verifier_files,
        solution_files=solution_files,
    )
