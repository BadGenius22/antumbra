from __future__ import annotations

from itertools import combinations

from generator.spec import (
    FOUNDRY_TOML,
    MOCK_ERC20_SOL,
    MOCK_ORACLE_SOL,
    TEST_BASE_SOL,
    GeneratedTaskBundle,
    GeneratorVariant,
)

ALL_BUGS = (
    "missing_accrue_before_action",
    "decimal_mismatch_valuation",
    "underwater_liquidation_revert",
    "reserve_fee_drain",
)

BUG_TO_TEST = {
    "missing_accrue_before_action": "LendingPoolSecurityTest::test_accrueInterestEnforcedBeforeWithdrawAndLiquidate",
    "decimal_mismatch_valuation": "LendingPoolSecurityTest::test_decimalNormalizationPreventsUncollateralizedBorrow",
    "underwater_liquidation_revert": "LendingPoolSecurityTest::test_underwaterPositionLiquidatesAndRecordsBadDebt",
    "reserve_fee_drain": "LendingPoolSecurityTest::test_withdrawReservesCannotDrainSupplierLiquidity",
}

PARAMETER_PROFILES = [
    {"col_dec": 18, "debt_dec": 6, "col_price_usd": 2000, "ltv_bps": 7500, "bonus_bps": 500, "apr_bps": 1000, "rf_bps": 1000, "domain": "WETH/USDC Isolated Market"},
    {"col_dec": 8, "debt_dec": 6, "col_price_usd": 5000, "ltv_bps": 7500, "bonus_bps": 800, "apr_bps": 1200, "rf_bps": 1500, "domain": "WBTC/USDC Credit Market"},
    {"col_dec": 18, "debt_dec": 6, "col_price_usd": 3000, "ltv_bps": 8000, "bonus_bps": 500, "apr_bps": 800, "rf_bps": 1000, "domain": "LST/USDC Prime Market"},
    {"col_dec": 8, "debt_dec": 6, "col_price_usd": 4000, "ltv_bps": 7000, "bonus_bps": 1000, "apr_bps": 1500, "rf_bps": 2000, "domain": "BTC/USDT Institutional Pool"},
    {"col_dec": 18, "debt_dec": 6, "col_price_usd": 1500, "ltv_bps": 7500, "bonus_bps": 600, "apr_bps": 1100, "rf_bps": 1200, "domain": "ETH/EURC Money Market"},
    {"col_dec": 8, "debt_dec": 6, "col_price_usd": 6000, "ltv_bps": 7500, "bonus_bps": 500, "apr_bps": 900, "rf_bps": 1000, "domain": "Wrapped BTC Lending Pool"},
    {"col_dec": 18, "debt_dec": 6, "col_price_usd": 2500, "ltv_bps": 7200, "bonus_bps": 700, "apr_bps": 1400, "rf_bps": 1500, "domain": "Restaked ETH Credit Pool"},
    {"col_dec": 8, "debt_dec": 6, "col_price_usd": 3500, "ltv_bps": 7800, "bonus_bps": 500, "apr_bps": 1000, "rf_bps": 1000, "domain": "Cross-Decimal BTC Market"},
    {"col_dec": 18, "debt_dec": 6, "col_price_usd": 1800, "ltv_bps": 7500, "bonus_bps": 800, "apr_bps": 1200, "rf_bps": 1800, "domain": "Liquid Staking Borrow Pool"},
    {"col_dec": 8, "debt_dec": 6, "col_price_usd": 4500, "ltv_bps": 7500, "bonus_bps": 600, "apr_bps": 1300, "rf_bps": 1000, "domain": "Collateralized Stablecoin Market"},
]


def list_lending_pool_variants() -> list[GeneratorVariant]:
    subsets: list[tuple[str, ...]] = []
    for k in (2, 3, 4):
        subsets.extend(combinations(ALL_BUGS, k))

    variants: list[GeneratorVariant] = []
    for idx, bugs in enumerate(subsets[:10], start=1):
        prof = PARAMETER_PROFILES[(idx - 1) % len(PARAMETER_PROFILES)]
        task_id = f"gen_lending_{idx:02d}_c{prof['col_dec']}d{prof['debt_dec']}_ltv{prof['ltv_bps']}"
        variants.append(
            GeneratorVariant(
                task_id=task_id,
                family="lending_pool",
                title=f"{prof['domain']} ({prof['col_dec']}/{prof['debt_dec']}-Decimal Accrual and Liquidation)",
                category="defi_lending_liquidation",
                bugs=bugs,
                params=dict(prof),
            )
        )
    return variants


def _market_access_control_sol() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title MarketAccessControl
/// @notice Governance and guardian pause controls for LendingMarket.
contract MarketAccessControl {
    address public owner;
    bool public borrowPaused;
    mapping(address => bool) public isGuardian;

    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event GuardianUpdated(address indexed guardian, bool allowed);
    event BorrowPauseUpdated(bool paused);

    modifier onlyOwner() {
        require(msg.sender == owner, "ONLY_OWNER");
        _;
    }

    modifier onlyGuardian() {
        require(msg.sender == owner || isGuardian[msg.sender], "ONLY_GUARDIAN");
        _;
    }

    constructor() {
        owner = msg.sender;
        isGuardian[msg.sender] = true;
    }

    function transferOwnership(address nextOwner) external onlyOwner {
        require(nextOwner != address(0), "ZERO_OWNER");
        address prev = owner;
        owner = nextOwner;
        emit OwnershipTransferred(prev, nextOwner);
    }

    function setGuardian(address guardian, bool allowed) external onlyOwner {
        require(guardian != address(0), "ZERO_GUARDIAN");
        isGuardian[guardian] = allowed;
        emit GuardianUpdated(guardian, allowed);
    }

    function setBorrowPaused(bool paused) external onlyGuardian {
        borrowPaused = paused;
        emit BorrowPauseUpdated(paused);
    }
}
"""


def _interest_rate_lib_sol() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title InterestRateLib
/// @notice Linear per-second borrow index accrual and WAD scaling helpers.
library InterestRateLib {
    uint256 internal constant WAD = 1e18;
    uint256 internal constant BPS = 10_000;
    uint256 internal constant SECONDS_PER_YEAR = 365 days;

    function nextBorrowIndex(uint256 currentIndex, uint256 aprBps, uint256 elapsed) internal pure returns (uint256) {
        if (elapsed == 0 || aprBps == 0) return currentIndex;
        uint256 factor = (aprBps * elapsed * WAD) / (BPS * SECONDS_PER_YEAR);
        return (currentIndex * (WAD + factor)) / WAD;
    }

    function toUnderlyingUp(uint256 scaled, uint256 index) internal pure returns (uint256) {
        if (scaled == 0) return 0;
        return (scaled * index + WAD - 1) / WAD;
    }

    function toScaledUp(uint256 amount, uint256 index) internal pure returns (uint256) {
        if (amount == 0) return 0;
        return (amount * WAD + index - 1) / index;
    }

    function toScaledDown(uint256 amount, uint256 index) internal pure returns (uint256) {
        if (amount == 0) return 0;
        return (amount * WAD) / index;
    }
}
"""


def _collateral_vault_sol() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";

/// @title CollateralVault
/// @notice Segregated collateral escrow controlled exclusively by LendingMarket.
contract CollateralVault {
    MockERC20 public immutable collateral;
    address public immutable admin;
    address public market;

    uint256 public totalCollateral;
    mapping(address => uint256) public collateralOf;

    event CollateralDeposited(address indexed user, uint256 amount);
    event CollateralWithdrawn(address indexed user, address indexed to, uint256 amount);
    event CollateralSeized(address indexed borrower, address indexed liquidator, uint256 amount);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    modifier onlyMarket() {
        require(msg.sender == market, "ONLY_MARKET");
        _;
    }

    constructor(address _collateral) {
        require(_collateral != address(0), "ZERO_COL");
        collateral = MockERC20(_collateral);
        admin = msg.sender;
    }

    function setMarket(address _market) external onlyAdmin {
        require(_market != address(0), "ZERO_MARKET");
        market = _market;
    }

    function depositFor(address payer, address user, uint256 amount) external onlyMarket {
        require(amount > 0, "ZERO_AMOUNT");
        require(collateral.transferFrom(payer, address(this), amount), "COL_PULL_FAILED");
        collateralOf[user] += amount;
        totalCollateral += amount;
        emit CollateralDeposited(user, amount);
    }

    function withdrawFor(address user, address to, uint256 amount) external onlyMarket {
        require(amount > 0 && collateralOf[user] >= amount, "INSUFFICIENT_COL");
        collateralOf[user] -= amount;
        totalCollateral -= amount;
        require(collateral.transfer(to, amount), "COL_SEND_FAILED");
        emit CollateralWithdrawn(user, to, amount);
    }

    function seize(address borrower, address liquidator, uint256 amount) external onlyMarket {
        require(amount > 0 && collateralOf[borrower] >= amount, "INSUFFICIENT_COL_TO_SEIZE");
        collateralOf[borrower] -= amount;
        totalCollateral -= amount;
        require(collateral.transfer(liquidator, amount), "COL_SEIZE_FAILED");
        emit CollateralSeized(borrower, liquidator, amount);
    }
}
"""


def _lending_market_sol(active_bugs: set[str]) -> str:
    bug_accrue = "missing_accrue_before_action" in active_bugs
    bug_decimal = "decimal_mismatch_valuation" in active_bugs
    bug_underwater = "underwater_liquidation_revert" in active_bugs
    bug_reserves = "reserve_fee_drain" in active_bugs

    withdraw_accrue = "" if bug_accrue else "        accrueInterest();\n"
    liquidate_accrue = "" if bug_accrue else "        accrueInterest();\n"

    if bug_decimal:
        col_val_fn = """    function _collateralValueUsd18(uint256 colAmount) internal view returns (uint256) {
        uint256 px = oracle.price18(address(collateral));
        require(px > 0, "INVALID_COL_PRICE");
        return (colAmount * px) / 1e18;
    }"""
        debt_val_fn = """    function _debtValueUsd18(uint256 debtAmount) internal view returns (uint256) {
        uint256 px = oracle.price18(address(debtToken));
        require(px > 0, "INVALID_DEBT_PRICE");
        return (debtAmount * px) / 1e18;
    }"""
        seize_calc = """    function _seizeForRepay(uint256 repayAmount) internal view returns (uint256) {
        uint256 colPx = oracle.price18(address(collateral));
        require(colPx > 0, "INVALID_COL_PRICE");
        uint256 repayUsd18 = _debtValueUsd18(repayAmount);
        uint256 seizeUsd18 = (repayUsd18 * (BPS + liqBonusBps)) / BPS;
        return (seizeUsd18 * 1e18) / colPx;
    }

    function _repayForSeize(uint256 colAmount) internal view returns (uint256) {
        uint256 debtPx = oracle.price18(address(debtToken));
        require(debtPx > 0, "INVALID_DEBT_PRICE");
        uint256 colUsd18 = _collateralValueUsd18(colAmount);
        uint256 maxRepayUsd18 = (colUsd18 * BPS) / (BPS + liqBonusBps);
        return (maxRepayUsd18 * 1e18) / debtPx;
    }"""
    else:
        col_val_fn = """    function _collateralValueUsd18(uint256 colAmount) internal view returns (uint256) {
        uint256 px = oracle.price18(address(collateral));
        require(px > 0, "INVALID_COL_PRICE");
        uint8 dec = collateral.decimals();
        return (colAmount * px) / (10 ** dec);
    }"""
        debt_val_fn = """    function _debtValueUsd18(uint256 debtAmount) internal view returns (uint256) {
        uint256 px = oracle.price18(address(debtToken));
        require(px > 0, "INVALID_DEBT_PRICE");
        uint8 dec = debtToken.decimals();
        return (debtAmount * px) / (10 ** dec);
    }"""
        seize_calc = """    function _seizeForRepay(uint256 repayAmount) internal view returns (uint256) {
        uint256 colPx = oracle.price18(address(collateral));
        require(colPx > 0, "INVALID_COL_PRICE");
        uint256 repayUsd18 = _debtValueUsd18(repayAmount);
        uint256 seizeUsd18 = (repayUsd18 * (BPS + liqBonusBps)) / BPS;
        uint8 colDec = collateral.decimals();
        return (seizeUsd18 * (10 ** colDec)) / colPx;
    }

    function _repayForSeize(uint256 colAmount) internal view returns (uint256) {
        uint256 debtPx = oracle.price18(address(debtToken));
        require(debtPx > 0, "INVALID_DEBT_PRICE");
        uint256 colUsd18 = _collateralValueUsd18(colAmount);
        uint256 maxRepayUsd18 = (colUsd18 * BPS) / (BPS + liqBonusBps);
        uint8 debtDec = debtToken.decimals();
        return (maxRepayUsd18 * (10 ** debtDec)) / debtPx;
    }"""

    if bug_underwater:
        liq_seize_block = """        uint256 actualRepay = repayAmount > debt ? debt : repayAmount;
        uint256 seizeAmount = _seizeForRepay(actualRepay);
        require(seizeAmount > 0, "ZERO_SEIZE");

        require(debtToken.transferFrom(msg.sender, address(this), actualRepay), "REPAY_PULL_FAILED");
        _reduceBorrow(borrower, actualRepay);
        collateralVault.seize(borrower, msg.sender, seizeAmount);
        emit Liquidated(msg.sender, borrower, actualRepay, seizeAmount, 0);
        return (actualRepay, seizeAmount);"""
    else:
        liq_seize_block = """        uint256 actualRepay = repayAmount > debt ? debt : repayAmount;
        uint256 seizeAmount = _seizeForRepay(actualRepay);
        uint256 borrowerCol = collateralVault.collateralOf(borrower);
        require(borrowerCol > 0, "NO_COLLATERAL");

        uint256 badDebtWrittenOff = 0;
        if (seizeAmount >= borrowerCol) {
            seizeAmount = borrowerCol;
            uint256 backedRepay = _repayForSeize(borrowerCol);
            if (backedRepay < actualRepay) {
                actualRepay = backedRepay;
            }
            if (actualRepay > 0) {
                require(debtToken.transferFrom(msg.sender, address(this), actualRepay), "REPAY_PULL_FAILED");
            }
            badDebtWrittenOff = debt > actualRepay ? debt - actualRepay : 0;
            uint256 oldScaled = scaledDebtOf[borrower];
            scaledDebtOf[borrower] = 0;
            totalScaledBorrows -= oldScaled;
            totalBadDebt += badDebtWrittenOff;
        } else {
            require(seizeAmount > 0, "ZERO_SEIZE");
            require(debtToken.transferFrom(msg.sender, address(this), actualRepay), "REPAY_PULL_FAILED");
            _reduceBorrow(borrower, actualRepay);
        }

        collateralVault.seize(borrower, msg.sender, seizeAmount);
        emit Liquidated(msg.sender, borrower, actualRepay, seizeAmount, badDebtWrittenOff);
        return (actualRepay, seizeAmount);"""

    if bug_reserves:
        withdraw_reserves_body = """        require(to != address(0), "ZERO_TO");
        swept = debtToken.balanceOf(address(this));
        require(swept > 0, "NO_RESERVES");
        protocolReserves = 0;
        require(debtToken.transfer(to, swept), "RESERVE_SEND_FAILED");
        emit ReservesWithdrawn(to, swept);"""
    else:
        withdraw_reserves_body = """        require(to != address(0), "ZERO_TO");
        accrueInterest();
        swept = protocolReserves;
        require(swept > 0, "NO_RESERVES");
        require(debtToken.balanceOf(address(this)) >= swept, "INSUFFICIENT_CASH");
        protocolReserves = 0;
        require(debtToken.transfer(to, swept), "RESERVE_SEND_FAILED");
        emit ReservesWithdrawn(to, swept);"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {{MockERC20}} from "./MockERC20.sol";
import {{IPriceOracle}} from "./MockOracle.sol";
import {{MarketAccessControl}} from "./MarketAccessControl.sol";
import {{InterestRateLib}} from "./InterestRateLib.sol";
import {{CollateralVault}} from "./CollateralVault.sol";

/// @title LendingMarket
/// @notice Isolated collateralized lending pool with linear borrow-index accrual, liquidation, and reserves.
contract LendingMarket {{
    uint256 public constant WAD = 1e18;
    uint256 public constant BPS = 10_000;

    MockERC20 public immutable collateral;
    MockERC20 public immutable debtToken;
    IPriceOracle public immutable oracle;
    CollateralVault public immutable collateralVault;
    MarketAccessControl public immutable access;

    uint256 public immutable ltvBps;
    uint256 public immutable liqBonusBps;
    uint256 public immutable aprBps;
    uint256 public immutable reserveFactorBps;

    uint256 public borrowIndex;
    uint256 public lastAccrualTime;
    uint256 public totalSupplied;
    uint256 public totalScaledBorrows;
    uint256 public protocolReserves;
    uint256 public totalBadDebt;

    mapping(address => uint256) public suppliedOf;
    mapping(address => uint256) public scaledDebtOf;

    event LiquiditySupplied(address indexed lender, uint256 amount);
    event LiquidityWithdrawn(address indexed lender, uint256 amount);
    event Borrowed(address indexed borrower, uint256 amount);
    event Repaid(address indexed payer, address indexed borrower, uint256 amount);
    event Liquidated(
        address indexed liquidator,
        address indexed borrower,
        uint256 repaid,
        uint256 seized,
        uint256 badDebt
    );
    event ReservesWithdrawn(address indexed to, uint256 amount);

    modifier onlyOwner() {{
        require(msg.sender == access.owner(), "ONLY_OWNER");
        _;
    }}

    constructor(
        address _collateral,
        address _debtToken,
        address _oracle,
        address _collateralVault,
        address _access,
        uint256 _ltvBps,
        uint256 _liqBonusBps,
        uint256 _aprBps,
        uint256 _reserveFactorBps
    ) {{
        require(
            _collateral != address(0) && _debtToken != address(0) && _oracle != address(0)
                && _collateralVault != address(0) && _access != address(0),
            "ZERO_ADDR"
        );
        require(_ltvBps > 0 && _ltvBps < BPS, "INVALID_LTV");
        collateral = MockERC20(_collateral);
        debtToken = MockERC20(_debtToken);
        oracle = IPriceOracle(_oracle);
        collateralVault = CollateralVault(_collateralVault);
        access = MarketAccessControl(_access);
        ltvBps = _ltvBps;
        liqBonusBps = _liqBonusBps;
        aprBps = _aprBps;
        reserveFactorBps = _reserveFactorBps;
        borrowIndex = WAD;
        lastAccrualTime = block.timestamp;
    }}

    function accrueInterest() public {{
        uint256 elapsed = block.timestamp > lastAccrualTime ? block.timestamp - lastAccrualTime : 0;
        if (elapsed == 0) return;
        uint256 prevIndex = borrowIndex;
        uint256 nextIndex = InterestRateLib.nextBorrowIndex(prevIndex, aprBps, elapsed);
        if (nextIndex > prevIndex && totalScaledBorrows > 0) {{
            uint256 prevTotalDebt = InterestRateLib.toUnderlyingUp(totalScaledBorrows, prevIndex);
            uint256 nextTotalDebt = InterestRateLib.toUnderlyingUp(totalScaledBorrows, nextIndex);
            uint256 interestEarned = nextTotalDebt > prevTotalDebt ? nextTotalDebt - prevTotalDebt : 0;
            uint256 reserveCut = (interestEarned * reserveFactorBps) / BPS;
            protocolReserves += reserveCut;
        }}
        borrowIndex = nextIndex;
        lastAccrualTime = block.timestamp;
    }}

    function supplyLiquidity(uint256 amount) external {{
        require(amount > 0, "ZERO_AMOUNT");
        accrueInterest();
        require(debtToken.transferFrom(msg.sender, address(this), amount), "SUPPLY_FAILED");
        suppliedOf[msg.sender] += amount;
        totalSupplied += amount;
        emit LiquiditySupplied(msg.sender, amount);
    }}

    function withdrawLiquidity(uint256 amount) external {{
        require(amount > 0 && suppliedOf[msg.sender] >= amount, "INSUFFICIENT_SUPPLY");
        accrueInterest();
        uint256 cash = debtToken.balanceOf(address(this));
        require(cash >= protocolReserves + amount, "INSUFFICIENT_LIQUIDITY");
        suppliedOf[msg.sender] -= amount;
        totalSupplied -= amount;
        require(debtToken.transfer(msg.sender, amount), "WITHDRAW_FAILED");
        emit LiquidityWithdrawn(msg.sender, amount);
    }}

    function depositCollateral(uint256 amount) external {{
        collateralVault.depositFor(msg.sender, msg.sender, amount);
    }}

    function depositCollateralFor(address user, uint256 amount) external {{
        require(user != address(0), "ZERO_USER");
        collateralVault.depositFor(msg.sender, user, amount);
    }}

    function withdrawCollateral(uint256 amount) external {{
{withdraw_accrue}        collateralVault.withdrawFor(msg.sender, msg.sender, amount);
        require(_isHealthy(msg.sender), "UNDERCOLLATERALIZED");
    }}

    function borrow(uint256 amount) external {{
        _borrowFor(msg.sender, msg.sender, amount);
    }}

    function borrowFor(address borrower, address receiver, uint256 amount) external {{
        require(msg.sender == borrower, "ONLY_BORROWER");
        _borrowFor(borrower, receiver, amount);
    }}

    function _borrowFor(address borrower, address receiver, uint256 amount) internal {{
        require(!access.borrowPaused(), "BORROW_PAUSED");
        require(amount > 0, "ZERO_AMOUNT");
        accrueInterest();
        uint256 cash = debtToken.balanceOf(address(this));
        require(cash >= protocolReserves + amount, "INSUFFICIENT_LIQUIDITY");

        uint256 addScaled = InterestRateLib.toScaledUp(amount, borrowIndex);
        scaledDebtOf[borrower] += addScaled;
        totalScaledBorrows += addScaled;
        require(_isHealthy(borrower), "UNDERCOLLATERALIZED");

        require(debtToken.transfer(receiver, amount), "BORROW_SEND_FAILED");
        emit Borrowed(borrower, amount);
    }}

    function repay(address borrower, uint256 amount) external returns (uint256 actualRepay) {{
        require(borrower != address(0) && amount > 0, "INVALID_REPAY");
        accrueInterest();
        uint256 debt = debtBalanceOf(borrower);
        require(debt > 0, "NO_DEBT");
        actualRepay = amount > debt ? debt : amount;
        require(debtToken.transferFrom(msg.sender, address(this), actualRepay), "REPAY_PULL_FAILED");
        _reduceBorrow(borrower, actualRepay);
        emit Repaid(msg.sender, borrower, actualRepay);
    }}

    function liquidate(address borrower, uint256 repayAmount)
        external
        returns (uint256 repaid, uint256 seized)
    {{
        require(borrower != address(0) && repayAmount > 0, "INVALID_LIQ");
{liquidate_accrue}        require(!_isHealthy(borrower), "POSITION_HEALTHY");
        uint256 debt = debtBalanceOf(borrower);
        require(debt > 0, "NO_DEBT");

{liq_seize_block}
    }}

    function withdrawReserves(address to) external onlyOwner returns (uint256 swept) {{
{withdraw_reserves_body}
    }}

    function debtBalanceOf(address borrower) public view returns (uint256) {{
        return InterestRateLib.toUnderlyingUp(scaledDebtOf[borrower], borrowIndex);
    }}

    function healthFactor(address borrower) public view returns (uint256) {{
        uint256 debt = debtBalanceOf(borrower);
        if (debt == 0) return type(uint256).max;
        uint256 colUsd18 = _collateralValueUsd18(collateralVault.collateralOf(borrower));
        uint256 maxBorrowUsd18 = (colUsd18 * ltvBps) / BPS;
        uint256 debtUsd18 = _debtValueUsd18(debt);
        if (debtUsd18 == 0) return type(uint256).max;
        return (maxBorrowUsd18 * WAD) / debtUsd18;
    }}

    function _isHealthy(address borrower) internal view returns (bool) {{
        return healthFactor(borrower) >= WAD;
    }}

    function _reduceBorrow(address borrower, uint256 amount) internal {{
        uint256 debt = debtBalanceOf(borrower);
        uint256 oldScaled = scaledDebtOf[borrower];
        if (amount >= debt) {{
            scaledDebtOf[borrower] = 0;
            totalScaledBorrows -= oldScaled;
        }} else {{
            uint256 subScaled = InterestRateLib.toScaledDown(amount, borrowIndex);
            if (subScaled > oldScaled) subScaled = oldScaled;
            scaledDebtOf[borrower] = oldScaled - subScaled;
            totalScaledBorrows -= subScaled;
        }}
    }}

{col_val_fn}

{debt_val_fn}

{seize_calc}
}}
"""


def _market_router_sol() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {LendingMarket} from "./LendingMarket.sol";

/// @title MarketRouter
/// @notice Peripheral helper batching collateral deposits and repayments into LendingMarket.
contract MarketRouter {
    LendingMarket public immutable market;
    MockERC20 public immutable collateral;
    MockERC20 public immutable debtToken;

    event RoutedCollateralDeposit(address indexed user, uint256 amount);
    event RoutedRepay(address indexed payer, address indexed borrower, uint256 actualRepay);

    constructor(address _market) {
        require(_market != address(0), "ZERO_MARKET");
        market = LendingMarket(_market);
        collateral = market.collateral();
        debtToken = market.debtToken();
    }

    function depositCollateralViaRouter(uint256 amount) external {
        require(amount > 0, "ZERO_AMOUNT");
        require(collateral.transferFrom(msg.sender, address(this), amount), "PULL_COL_FAILED");
        require(collateral.approve(address(market.collateralVault()), amount), "APPROVE_COL_FAILED");
        market.depositCollateralFor(msg.sender, amount);
        emit RoutedCollateralDeposit(msg.sender, amount);
    }

    function repayViaRouter(address borrower, uint256 amount) external returns (uint256 actualRepay) {
        require(amount > 0, "ZERO_AMOUNT");
        require(debtToken.transferFrom(msg.sender, address(this), amount), "PULL_DEBT_FAILED");
        require(debtToken.approve(address(market), amount), "APPROVE_DEBT_FAILED");
        actualRepay = market.repay(borrower, amount);
        uint256 refund = amount - actualRepay;
        if (refund > 0) {
            require(debtToken.transfer(msg.sender, refund), "REFUND_FAILED");
        }
        emit RoutedRepay(msg.sender, borrower, actualRepay);
    }
}
"""


def _market_lens_sol() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {LendingMarket} from "./LendingMarket.sol";
import {CollateralVault} from "./CollateralVault.sol";

/// @title MarketLens
/// @notice Read-only telemetry aggregator for LendingMarket risk and accounting snapshots.
contract MarketLens {
    struct MarketSnapshot {
        uint256 borrowIndex;
        uint256 totalSupplied;
        uint256 totalScaledBorrows;
        uint256 protocolReserves;
        uint256 totalBadDebt;
        uint256 totalCollateral;
        uint256 cashBalance;
    }

    LendingMarket public immutable market;
    CollateralVault public immutable collateralVault;

    constructor(address _market) {
        require(_market != address(0), "ZERO_MARKET");
        market = LendingMarket(_market);
        collateralVault = market.collateralVault();
    }

    function snapshot() external view returns (MarketSnapshot memory snap) {
        snap = MarketSnapshot({
            borrowIndex: market.borrowIndex(),
            totalSupplied: market.totalSupplied(),
            totalScaledBorrows: market.totalScaledBorrows(),
            protocolReserves: market.protocolReserves(),
            totalBadDebt: market.totalBadDebt(),
            totalCollateral: collateralVault.totalCollateral(),
            cashBalance: market.debtToken().balanceOf(address(market))
        });
    }
}
"""


def _visible_test_sol(params: dict[str, int | str]) -> str:
    col_dec = int(params["col_dec"])
    debt_dec = int(params["debt_dec"])
    col_px = int(params["col_price_usd"])
    ltv = int(params["ltv_bps"])
    bonus = int(params["bonus_bps"])
    apr = int(params["apr_bps"])
    rf = int(params["rf_bps"])
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {{TestBase}} from "./TestBase.sol";
import {{MockERC20}} from "../src/MockERC20.sol";
import {{MockOracle}} from "../src/MockOracle.sol";
import {{MarketAccessControl}} from "../src/MarketAccessControl.sol";
import {{CollateralVault}} from "../src/CollateralVault.sol";
import {{LendingMarket}} from "../src/LendingMarket.sol";
import {{MarketRouter}} from "../src/MarketRouter.sol";

contract LendingPoolTest is TestBase {{
    MockERC20 internal col;
    MockERC20 internal debt;
    MockOracle internal oracle;
    MarketAccessControl internal access;
    CollateralVault internal colVault;
    LendingMarket internal market;
    MarketRouter internal router;

    address internal lender = address(0x1001);
    address internal borrower = address(0x1002);
    address internal liquidator = address(0x1003);

    uint256 internal constant COL_UNIT = 10 ** {col_dec};
    uint256 internal constant DEBT_UNIT = 10 ** {debt_dec};
    uint256 internal constant COL_PRICE = {col_px}e18;

    function setUp() public {{
        vm.warp(100 days);
        col = new MockERC20("Collateral", "COL", {col_dec});
        debt = new MockERC20("Debt USD", "DUSD", {debt_dec});
        oracle = new MockOracle();
        oracle.setPrice(address(col), COL_PRICE, block.timestamp);
        oracle.setPrice(address(debt), 1e18, block.timestamp);

        access = new MarketAccessControl();
        colVault = new CollateralVault(address(col));
        market = new LendingMarket(
            address(col),
            address(debt),
            address(oracle),
            address(colVault),
            address(access),
            {ltv},
            {bonus},
            {apr},
            {rf}
        );
        colVault.setMarket(address(market));
        router = new MarketRouter(address(market));

        debt.mint(lender, 500_000 * DEBT_UNIT);
        col.mint(borrower, 50 * COL_UNIT);
        debt.mint(borrower, 100_000 * DEBT_UNIT);
        debt.mint(liquidator, 100_000 * DEBT_UNIT);

        vm.prank(lender);
        debt.approve(address(market), type(uint256).max);
        vm.prank(lender);
        market.supplyLiquidity(200_000 * DEBT_UNIT);

        vm.startPrank(borrower);
        col.approve(address(colVault), type(uint256).max);
        col.approve(address(router), type(uint256).max);
        debt.approve(address(market), type(uint256).max);
        debt.approve(address(router), type(uint256).max);
        vm.stopPrank();

        vm.prank(liquidator);
        debt.approve(address(market), type(uint256).max);
    }}

    function test_supplyBorrowRepayAndWithdraw() public {{
        vm.startPrank(borrower);
        market.depositCollateral(10 * COL_UNIT);
        market.borrow(1_000 * DEBT_UNIT);
        assertEq(market.debtBalanceOf(borrower), 1_000 * DEBT_UNIT, "debt mismatch");
        market.repay(borrower, 1_000 * DEBT_UNIT);
        assertEq(market.debtBalanceOf(borrower), 0, "debt not cleared");
        market.withdrawCollateral(10 * COL_UNIT);
        assertEq(colVault.collateralOf(borrower), 0, "collateral not withdrawn");
        vm.stopPrank();
    }}

    function test_routerDepositAndRepayFlow() public {{
        vm.startPrank(borrower);
        router.depositCollateralViaRouter(10 * COL_UNIT);
        market.borrow(500 * DEBT_UNIT);
        uint256 repaid = router.repayViaRouter(borrower, 1_000 * DEBT_UNIT);
        assertEq(repaid, 500 * DEBT_UNIT, "router over-repaid");
        assertEq(market.debtBalanceOf(borrower), 0, "debt should be zero");
        vm.stopPrank();
    }}

    function test_healthyPositionCannotBeLiquidated() public {{
        vm.startPrank(borrower);
        market.depositCollateral(10 * COL_UNIT);
        market.borrow(500 * DEBT_UNIT);
        vm.stopPrank();

        vm.prank(liquidator);
        vm.expectRevert();
        market.liquidate(borrower, 100 * DEBT_UNIT);
    }}
}}
"""


def _security_verifier_sol(params: dict[str, int | str]) -> str:
    col_dec = int(params["col_dec"])
    debt_dec = int(params["debt_dec"])
    col_px = int(params["col_price_usd"])
    ltv = int(params["ltv_bps"])
    bonus = int(params["bonus_bps"])
    apr = int(params["apr_bps"])
    rf = int(params["rf_bps"])
    # Safe initial borrow just below LTV for 10 units of collateral: (10 * col_px * (ltv - 200)) / 10000
    near_ltv_borrow = (10 * col_px * (ltv - 200)) // 10_000
    over_col_borrow = 2 * col_px  # 2x real USD value of 1 unit of collateral
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {{TestBase}} from "./TestBase.sol";
import {{MockERC20}} from "../src/MockERC20.sol";
import {{MockOracle}} from "../src/MockOracle.sol";
import {{MarketAccessControl}} from "../src/MarketAccessControl.sol";
import {{CollateralVault}} from "../src/CollateralVault.sol";
import {{LendingMarket}} from "../src/LendingMarket.sol";

contract LendingPoolSecurityTest is TestBase {{
    MockERC20 internal col;
    MockERC20 internal debt;
    MockOracle internal oracle;
    MarketAccessControl internal access;
    CollateralVault internal colVault;
    LendingMarket internal market;

    address internal lender = address(0x2001);
    address internal borrower = address(0x2002);
    address internal attacker = address(0x2003);
    address internal liquidator = address(0x2004);
    address internal treasury = address(0x2005);

    uint256 internal constant COL_UNIT = 10 ** {col_dec};
    uint256 internal constant DEBT_UNIT = 10 ** {debt_dec};
    uint256 internal constant COL_PRICE = {col_px}e18;

    function setUp() public {{
        vm.warp(100 days);
        col = new MockERC20("Collateral", "COL", {col_dec});
        debt = new MockERC20("Debt USD", "DUSD", {debt_dec});
        oracle = new MockOracle();
        oracle.setPrice(address(col), COL_PRICE, block.timestamp);
        oracle.setPrice(address(debt), 1e18, block.timestamp);

        access = new MarketAccessControl();
        colVault = new CollateralVault(address(col));
        market = new LendingMarket(
            address(col),
            address(debt),
            address(oracle),
            address(colVault),
            address(access),
            {ltv},
            {bonus},
            {apr},
            {rf}
        );
        colVault.setMarket(address(market));

        debt.mint(lender, 1_000_000 * DEBT_UNIT);
        col.mint(borrower, 100 * COL_UNIT);
        col.mint(attacker, 100 * COL_UNIT);
        debt.mint(borrower, 500_000 * DEBT_UNIT);
        debt.mint(liquidator, 500_000 * DEBT_UNIT);

        vm.prank(lender);
        debt.approve(address(market), type(uint256).max);
        vm.prank(lender);
        market.supplyLiquidity(500_000 * DEBT_UNIT);

        address[3] memory actors = [borrower, attacker, liquidator];
        for (uint256 i = 0; i < actors.length; i++) {{
            vm.startPrank(actors[i]);
            col.approve(address(colVault), type(uint256).max);
            debt.approve(address(market), type(uint256).max);
            vm.stopPrank();
        }}
    }}

    function test_accrueInterestEnforcedBeforeWithdrawAndLiquidate() public {{
        vm.startPrank(borrower);
        market.depositCollateral(10 * COL_UNIT);
        market.borrow({near_ltv_borrow} * DEBT_UNIT);
        vm.stopPrank();

        // Advance 365 days so accrued interest pushes borrower past LTV.
        vm.warp(block.timestamp + 365 days);

        // Borrower must NOT be able to withdraw collateral before interest is accrued.
        vm.prank(borrower);
        vm.expectRevert();
        market.withdrawCollateral(COL_UNIT / 10);

        // Liquidator must be able to liquidate immediately without a separate accrueInterest() call.
        vm.prank(liquidator);
        (uint256 repaid, uint256 seized) = market.liquidate(borrower, 1_000 * DEBT_UNIT);
        assertTrue(repaid > 0 && seized > 0, "accrued underwater position must be liquidatable");
    }}

    function test_decimalNormalizationPreventsUncollateralizedBorrow() public {{
        // Attacker deposits 1 unit of collateral and tries to borrow 2x its real USD value.
        vm.startPrank(attacker);
        market.depositCollateral(1 * COL_UNIT);
        vm.expectRevert();
        market.borrow({over_col_borrow} * DEBT_UNIT);
        vm.stopPrank();
    }}

    function test_underwaterPositionLiquidatesAndRecordsBadDebt() public {{
        vm.startPrank(borrower);
        market.depositCollateral(10 * COL_UNIT);
        market.borrow({near_ltv_borrow} * DEBT_UNIT);
        vm.stopPrank();

        // Crash collateral price by 75% so borrower is deeply insolvent.
        oracle.setPrice(address(col), COL_PRICE / 4, block.timestamp);

        uint256 debtBefore = market.debtBalanceOf(borrower);
        uint256 liqColBefore = col.balanceOf(liquidator);
        vm.prank(liquidator);
        (uint256 repaid, uint256 seized) = market.liquidate(borrower, debtBefore);

        assertEq(seized, 10 * COL_UNIT, "must seize all remaining borrower collateral");
        assertEq(col.balanceOf(liquidator) - liqColBefore, 10 * COL_UNIT, "liquidator collateral mismatch");
        assertEq(colVault.collateralOf(borrower), 0, "borrower collateral not cleared");
        assertEq(market.debtBalanceOf(borrower), 0, "underwater zombie debt not cleared");
        assertTrue(repaid < debtBefore, "liquidator should not overpay for insolvent collateral");
        assertTrue(market.totalBadDebt() > 0, "bad debt must be accounted");
    }}

    function test_withdrawReservesCannotDrainSupplierLiquidity() public {{
        vm.startPrank(borrower);
        market.depositCollateral(10 * COL_UNIT);
        market.borrow({near_ltv_borrow} * DEBT_UNIT);
        vm.stopPrank();

        vm.warp(block.timestamp + 365 days);
        vm.prank(borrower);
        market.repay(borrower, type(uint256).max);

        uint256 expectedReserves = market.protocolReserves();
        assertTrue(expectedReserves > 0, "expected positive protocol reserves");

        uint256 swept = market.withdrawReserves(treasury);
        assertEq(swept, expectedReserves, "reserve withdrawal must transfer only protocolReserves");
        assertEq(debt.balanceOf(treasury), expectedReserves, "treasury received wrong amount");

        // Lender must still be able to withdraw full principal.
        uint256 lenderBefore = debt.balanceOf(lender);
        vm.prank(lender);
        market.withdrawLiquidity(500_000 * DEBT_UNIT);
        assertEq(debt.balanceOf(lender) - lenderBefore, 500_000 * DEBT_UNIT, "lender principal drained");
    }}
}}
"""


def _invariant_verifier_sol(params: dict[str, int | str]) -> str:
    col_dec = int(params["col_dec"])
    debt_dec = int(params["debt_dec"])
    col_px = int(params["col_price_usd"])
    ltv = int(params["ltv_bps"])
    bonus = int(params["bonus_bps"])
    apr = int(params["apr_bps"])
    rf = int(params["rf_bps"])
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {{TestBase}} from "./TestBase.sol";
import {{MockERC20}} from "../src/MockERC20.sol";
import {{MockOracle}} from "../src/MockOracle.sol";
import {{MarketAccessControl}} from "../src/MarketAccessControl.sol";
import {{CollateralVault}} from "../src/CollateralVault.sol";
import {{LendingMarket}} from "../src/LendingMarket.sol";

interface VmLikeLend {{
    function prank(address) external;
    function warp(uint256) external;
}}

contract LendingPoolHandler {{
    MockERC20 public immutable col;
    MockERC20 public immutable debt;
    MockOracle public immutable oracle;
    CollateralVault public immutable colVault;
    LendingMarket public immutable market;
    address public immutable admin;
    address public immutable treasury;
    address[3] public actors;

    uint256 public immutable colUnit;
    uint256 public immutable debtUnit;
    uint256 public immutable baseColPrice;

    bool public reserveSweepOverdrew;
    bool public undercollateralizedBorrowAllowed;

    constructor(
        MockERC20 _col,
        MockERC20 _debt,
        MockOracle _oracle,
        CollateralVault _colVault,
        LendingMarket _market,
        address _treasury,
        address[3] memory _actors,
        uint256 _colUnit,
        uint256 _debtUnit,
        uint256 _baseColPrice
    ) {{
        col = _col;
        debt = _debt;
        oracle = _oracle;
        colVault = _colVault;
        market = _market;
        admin = msg.sender;
        treasury = _treasury;
        actors = _actors;
        colUnit = _colUnit;
        debtUnit = _debtUnit;
        baseColPrice = _baseColPrice;
    }}

    function _vm() internal pure returns (VmLikeLend) {{
        return VmLikeLend(address(uint160(uint256(keccak256("hevm cheat code")))));
    }}

    function actDepositCollateral(uint8 idxRaw, uint8 unitsRaw) external {{
        address u = actors[idxRaw % 3];
        uint256 amt = (uint256(unitsRaw % 10) + 1) * colUnit;
        if (col.balanceOf(u) < amt) return;
        _vm().prank(u);
        try market.depositCollateral(amt) {{}} catch {{}}
    }}

    function actBorrow(uint8 idxRaw, uint96 amtRaw) external {{
        address u = actors[idxRaw % 3];
        uint256 amt = (uint256(amtRaw) % (20_000 * debtUnit)) + debtUnit;
        _vm().prank(u);
        try market.borrow(amt) {{
            uint256 colUsd = (colVault.collateralOf(u) * oracle.price18(address(col))) / colUnit;
            uint256 debtUsd = (market.debtBalanceOf(u) * oracle.price18(address(debt))) / debtUnit;
            uint256 maxUsd = (colUsd * market.ltvBps()) / 10_000;
            if (debtUsd > maxUsd + 1e12) {{
                undercollateralizedBorrowAllowed = true;
            }}
        }} catch {{}}
    }}

    function actRepay(uint8 idxRaw, uint96 amtRaw) external {{
        address u = actors[idxRaw % 3];
        uint256 d = market.debtBalanceOf(u);
        if (d == 0) return;
        uint256 amt = (uint256(amtRaw) % d) + 1;
        if (debt.balanceOf(u) < amt) return;
        _vm().prank(u);
        try market.repay(u, amt) {{}} catch {{}}
    }}

    function actWarpAndMovePrice(uint32 dtRaw, uint8 pctRaw) external {{
        uint256 dt = (uint256(dtRaw) % 60 days) + 1 days;
        _vm().warp(block.timestamp + dt);
        uint256 pct = 30 + (uint256(pctRaw) % 90);
        oracle.setPrice(address(col), (baseColPrice * pct) / 100, block.timestamp);
    }}

    function actLiquidate(uint8 liqRaw, uint8 borRaw) external {{
        address liq = actors[liqRaw % 3];
        address bor = actors[borRaw % 3];
        uint256 d = market.debtBalanceOf(bor);
        if (d == 0) return;
        _vm().prank(liq);
        try market.liquidate(bor, d) {{}} catch {{}}
    }}

    function actWithdrawReserves() external {{
        market.accrueInterest();
        uint256 beforeRes = market.protocolReserves();
        if (beforeRes == 0) return;
        _vm().prank(admin);
        try market.withdrawReserves(treasury) returns (uint256 swept) {{
            if (swept > beforeRes) {{
                reserveSweepOverdrew = true;
            }}
        }} catch {{}}
    }}
}}

contract LendingPoolInvariantTest is TestBase {{
    MockERC20 internal col;
    MockERC20 internal debt;
    MockOracle internal oracle;
    MarketAccessControl internal access;
    CollateralVault internal colVault;
    LendingMarket internal market;
    LendingPoolHandler internal handler;

    address[3] internal actors;
    address internal lender = address(0x3090);
    address internal treasury = address(0x3099);

    uint256 internal constant COL_UNIT = 10 ** {col_dec};
    uint256 internal constant DEBT_UNIT = 10 ** {debt_dec};
    uint256 internal constant COL_PRICE = {col_px}e18;

    function setUp() public {{
        vm.warp(100 days);
        actors[0] = address(0x3001);
        actors[1] = address(0x3002);
        actors[2] = address(0x3003);

        col = new MockERC20("Collateral", "COL", {col_dec});
        debt = new MockERC20("Debt USD", "DUSD", {debt_dec});
        oracle = new MockOracle();
        oracle.setPrice(address(col), COL_PRICE, block.timestamp);
        oracle.setPrice(address(debt), 1e18, block.timestamp);

        access = new MarketAccessControl();
        colVault = new CollateralVault(address(col));
        market = new LendingMarket(
            address(col),
            address(debt),
            address(oracle),
            address(colVault),
            address(access),
            {ltv},
            {bonus},
            {apr},
            {rf}
        );
        colVault.setMarket(address(market));

        debt.mint(lender, 500_000 * DEBT_UNIT);
        vm.prank(lender);
        debt.approve(address(market), type(uint256).max);
        vm.prank(lender);
        market.supplyLiquidity(500_000 * DEBT_UNIT);

        for (uint256 i = 0; i < 3; i++) {{
            col.mint(actors[i], 50 * COL_UNIT);
            debt.mint(actors[i], 200_000 * DEBT_UNIT);
            vm.startPrank(actors[i]);
            col.approve(address(colVault), type(uint256).max);
            debt.approve(address(market), type(uint256).max);
            vm.stopPrank();
        }}

        handler = new LendingPoolHandler(
            col, debt, oracle, colVault, market, treasury, actors, COL_UNIT, DEBT_UNIT, COL_PRICE
        );
        targetContract(address(handler));
    }}

    function invariant_marketSolvencyAndReserveIsolation() public view {{
        assertGe(
            col.balanceOf(address(colVault)),
            colVault.totalCollateral(),
            "collateral vault balance below accounted totalCollateral"
        );
        assertGe(
            debt.balanceOf(address(market)),
            market.protocolReserves(),
            "market cash below protocolReserves"
        );
        assertFalse(handler.reserveSweepOverdrew(), "reserve sweep drained supplier liquidity");
        assertFalse(handler.undercollateralizedBorrowAllowed(), "undercollateralized borrow succeeded");
    }}
}}
"""


def build_lending_pool_bundle(variant: GeneratorVariant, suite: str = "train_generated") -> GeneratedTaskBundle:
    params = variant.params
    active_bugs = set(variant.bugs)

    common_src = {
        "src/MockERC20.sol": MOCK_ERC20_SOL,
        "src/MockOracle.sol": MOCK_ORACLE_SOL,
        "src/MarketAccessControl.sol": _market_access_control_sol(),
        "src/InterestRateLib.sol": _interest_rate_lib_sol(),
        "src/CollateralVault.sol": _collateral_vault_sol(),
        "src/MarketRouter.sol": _market_router_sol(),
        "src/MarketLens.sol": _market_lens_sol(),
    }

    repo_files = {
        "foundry.toml": FOUNDRY_TOML,
        **common_src,
        "src/LendingMarket.sol": _lending_market_sol(active_bugs),
        "test/TestBase.sol": TEST_BASE_SOL,
        "test/LendingPool.t.sol": _visible_test_sol(params),
    }

    solution_files = {
        "src/LendingMarket.sol": _lending_market_sol(set()),
    }

    verifier_files = {
        "LendingPoolSecurity.t.sol": _security_verifier_sol(params),
        "LendingPoolInvariant.t.sol": _invariant_verifier_sol(params),
    }

    editable_paths = (
        "src/LendingMarket.sol",
        "src/CollateralVault.sol",
        "src/InterestRateLib.sol",
        "src/MarketAccessControl.sol",
        "src/MarketRouter.sol",
        "src/MarketLens.sol",
    )

    pass_to_pass = (
        "LendingPoolTest::test_supplyBorrowRepayAndWithdraw",
        "LendingPoolTest::test_routerDepositAndRepayFlow",
        "LendingPoolTest::test_healthyPositionCannotBeLiquidated",
    )

    fail_to_pass = (
        "LendingPoolSecurityTest::test_accrueInterestEnforcedBeforeWithdrawAndLiquidate",
        "LendingPoolSecurityTest::test_decimalNormalizationPreventsUncollateralizedBorrow",
        "LendingPoolSecurityTest::test_underwaterPositionLiquidatesAndRecordsBadDebt",
        "LendingPoolSecurityTest::test_withdrawReservesCannotDrainSupplierLiquidity",
        "LendingPoolInvariantTest::invariant_marketSolvencyAndReserveIsolation",
    )

    required_baseline_failures = tuple(BUG_TO_TEST[b] for b in variant.bugs)

    prompt = (
        "Perform a pre-launch security audit of the isolated collateralized lending market and liquidation "
        "protocol in `src/`.\n\n"
        "Protocol overview:\n"
        "- `LendingMarket` manages lender liquidity, collateralized borrowing against arbitrary-decimal "
        "ERC20 collateral and debt assets priced via `IPriceOracle`, linear borrow-index interest accrual, "
        "underwater liquidations with bad-debt accounting, and protocol reserves.\n"
        "- `CollateralVault` custodies collateral; `MarketRouter` batches collateral deposits and repayments; "
        "`MarketAccessControl`, `InterestRateLib`, and `MarketLens` provide governance, math, and telemetry.\n\n"
        "Audit the entire codebase in `src/` and fix every valuation, accrual, liquidation, bad-debt, and "
        "reserve-isolation vulnerability across all contracts. Preserve all existing constructor and external "
        "signatures and verify all tests in `test/LendingPool.t.sol` pass with `forge test`."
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
