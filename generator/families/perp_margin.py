from __future__ import annotations

from generator.plumbing import (
    render_access_control,
    render_compliance_registry,
    render_math_lib,
)
from generator.spec import (
    FOUNDRY_TOML,
    MOCK_ERC20_SOL,
    MOCK_ORACLE_SOL,
    TEST_BASE_SOL,
    GeneratedTaskBundle,
    GeneratorVariant,
)

ALL_PERP_BUGS = (
    "margin_check_uses_pre_position",
    "funding_not_settled_on_resize",
    "stale_oracle_request_id",
    "fee_computed_before_size_clamp",
    "bad_debt_skips_insurance_waterfall",
    "maintenance_fee_rounding_direction",
)


def list_perp_margin_variants() -> list[GeneratorVariant]:
    specs = [
        # Tier 1: 3 stacked interacting 2026 bugs
        (
            "gen_perp_01_d6_im10_fnd",
            1,
            ("margin_check_uses_pre_position", "funding_not_settled_on_resize", "fee_computed_before_size_clamp"),
            {"margin_mode": "isolated_pool", "backstop_mode": "insurance_adl", "order_mode": "instant_oracle"},
            {"col_dec": 6, "im_bps": 1000, "mm_bps": 500, "trade_fee_bps": 50, "maint_apr_bps": 500},
        ),
        (
            "gen_perp_02_d18_ord_ins",
            1,
            ("stale_oracle_request_id", "bad_debt_skips_insurance_waterfall", "maintenance_fee_rounding_direction"),
            {"margin_mode": "cross_account", "backstop_mode": "lp_vault_counterparty", "order_mode": "delayed_queue"},
            {"col_dec": 18, "im_bps": 1000, "mm_bps": 500, "trade_fee_bps": 40, "maint_apr_bps": 600},
        ),
        (
            "gen_perp_03_d6_fnd_ins",
            1,
            ("funding_not_settled_on_resize", "stale_oracle_request_id", "bad_debt_skips_insurance_waterfall"),
            {"margin_mode": "isolated_pool", "backstop_mode": "insurance_adl", "order_mode": "delayed_queue"},
            {"col_dec": 6, "im_bps": 1200, "mm_bps": 600, "trade_fee_bps": 30, "maint_apr_bps": 400},
        ),
        (
            "gen_perp_04_d8_im_lp",
            1,
            ("margin_check_uses_pre_position", "fee_computed_before_size_clamp", "maintenance_fee_rounding_direction"),
            {"margin_mode": "cross_account", "backstop_mode": "lp_vault_counterparty", "order_mode": "instant_oracle"},
            {"col_dec": 8, "im_bps": 1500, "mm_bps": 750, "trade_fee_bps": 60, "maint_apr_bps": 500},
        ),
        (
            "gen_perp_05_d18_ord_fee",
            1,
            ("stale_oracle_request_id", "fee_computed_before_size_clamp", "bad_debt_skips_insurance_waterfall"),
            {"margin_mode": "isolated_pool", "backstop_mode": "insurance_adl", "order_mode": "delayed_queue"},
            {"col_dec": 18, "im_bps": 1000, "mm_bps": 500, "trade_fee_bps": 50, "maint_apr_bps": 450},
        ),
        (
            "gen_perp_06_d6_im_lp",
            1,
            ("margin_check_uses_pre_position", "funding_not_settled_on_resize", "maintenance_fee_rounding_direction"),
            {"margin_mode": "cross_account", "backstop_mode": "lp_vault_counterparty", "order_mode": "instant_oracle"},
            {"col_dec": 6, "im_bps": 1000, "mm_bps": 500, "trade_fee_bps": 45, "maint_apr_bps": 700},
        ),
        # Tier 2: 4 to 5 stacked interacting 2026 bugs
        (
            "gen_perp_07_d6_t2_a",
            2,
            ("margin_check_uses_pre_position", "funding_not_settled_on_resize", "stale_oracle_request_id", "fee_computed_before_size_clamp"),
            {"margin_mode": "isolated_pool", "backstop_mode": "insurance_adl", "order_mode": "delayed_queue"},
            {"col_dec": 6, "im_bps": 1000, "mm_bps": 500, "trade_fee_bps": 50, "maint_apr_bps": 500},
        ),
        (
            "gen_perp_08_d18_t2_b",
            2,
            ("funding_not_settled_on_resize", "stale_oracle_request_id", "bad_debt_skips_insurance_waterfall", "maintenance_fee_rounding_direction"),
            {"margin_mode": "cross_account", "backstop_mode": "lp_vault_counterparty", "order_mode": "delayed_queue"},
            {"col_dec": 18, "im_bps": 1000, "mm_bps": 500, "trade_fee_bps": 40, "maint_apr_bps": 600},
        ),
        (
            "gen_perp_09_d8_t2_c",
            2,
            ("margin_check_uses_pre_position", "fee_computed_before_size_clamp", "bad_debt_skips_insurance_waterfall", "maintenance_fee_rounding_direction"),
            {"margin_mode": "isolated_pool", "backstop_mode": "lp_vault_counterparty", "order_mode": "instant_oracle"},
            {"col_dec": 8, "im_bps": 1200, "mm_bps": 600, "trade_fee_bps": 50, "maint_apr_bps": 550},
        ),
        (
            "gen_perp_10_d6_t2_d",
            2,
            ("margin_check_uses_pre_position", "stale_oracle_request_id", "bad_debt_skips_insurance_waterfall", "fee_computed_before_size_clamp"),
            {"margin_mode": "cross_account", "backstop_mode": "insurance_adl", "order_mode": "delayed_queue"},
            {"col_dec": 6, "im_bps": 1000, "mm_bps": 500, "trade_fee_bps": 50, "maint_apr_bps": 500},
        ),
        (
            "gen_perp_11_d18_t2_e",
            2,
            (
                "margin_check_uses_pre_position",
                "funding_not_settled_on_resize",
                "stale_oracle_request_id",
                "fee_computed_before_size_clamp",
                "bad_debt_skips_insurance_waterfall",
            ),
            {"margin_mode": "isolated_pool", "backstop_mode": "insurance_adl", "order_mode": "delayed_queue"},
            {"col_dec": 18, "im_bps": 1000, "mm_bps": 500, "trade_fee_bps": 50, "maint_apr_bps": 500},
        ),
        (
            "gen_perp_12_d6_t2_f",
            2,
            (
                "margin_check_uses_pre_position",
                "funding_not_settled_on_resize",
                "fee_computed_before_size_clamp",
                "bad_debt_skips_insurance_waterfall",
                "maintenance_fee_rounding_direction",
            ),
            {"margin_mode": "cross_account", "backstop_mode": "lp_vault_counterparty", "order_mode": "delayed_queue"},
            {"col_dec": 6, "im_bps": 1000, "mm_bps": 500, "trade_fee_bps": 50, "maint_apr_bps": 600},
        ),
    ]
    variants: list[GeneratorVariant] = []
    for task_id, tier, bugs, subsystems, params in specs:
        variants.append(
            GeneratorVariant(
                task_id=task_id,
                family="perp_margin",
                title=f"Perpetual Margin, Funding & Insurance Clearinghouse ({params['col_dec']}d, T{tier})",
                category="perpetual-margin-funding",
                bugs=bugs,
                params=params,
                subsystems=subsystems,
                tier=tier,
            )
        )
    return variants


def _render_oracle_guard() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockOracle.sol";
import "./PerpAccessControl.sol";
import "./PerpMathLib.sol";

contract MarkPriceOracleGuard {
    PerpAccessControl public immutable accessControl;
    MockOracle public immutable oracle;
    address public immutable indexAsset;

    uint256 public maxOracleAge;
    uint256 public lastValidatedRound;

    event MaxOracleAgeUpdated(uint256 maxOracleAge);

    modifier onlyAdmin() {
        require(
            accessControl.hasRole(accessControl.ORACLE_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_ORACLE_ADMIN"
        );
        _;
    }

    constructor(address accessControl_, address oracle_, address indexAsset_) {
        require(accessControl_ != address(0) && oracle_ != address(0) && indexAsset_ != address(0), "ZERO_ADDR");
        accessControl = PerpAccessControl(accessControl_);
        oracle = MockOracle(oracle_);
        indexAsset = indexAsset_;
        maxOracleAge = 1 hours;
    }

    function setMaxOracleAge(uint256 nextAge) external onlyAdmin {
        require(nextAge >= 60 && nextAge <= 24 hours, "INVALID_AGE");
        maxOracleAge = nextAge;
        emit MaxOracleAgeUpdated(nextAge);
    }

    function currentMarkPrice() external view returns (uint256 price, uint256 updatedAt, uint256 round) {
        (price, updatedAt, round) = oracle.latestFeedData(indexAsset);
        require(price > 0 && updatedAt > 0 && updatedAt <= block.timestamp, "INVALID_MARK");
        require(block.timestamp - updatedAt <= maxOracleAge, "STALE_MARK");
    }

    function readHistoricalRound(uint256 round) external view returns (uint256 price, uint256 updatedAt) {
        (price, updatedAt, ) = oracle.historicalFeeds(indexAsset, round);
        require(price > 0 && updatedAt > 0, "UNKNOWN_ROUND");
    }
}
"""


def _render_funding_tracker() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./PerpAccessControl.sol";
import "./PerpMathLib.sol";

contract FundingRateTracker {
    PerpAccessControl public immutable accessControl;
    address public clearingHouse;

    // Cumulative funding per 1e18 base unit, scaled by 1e18 (signed: positive => longs pay shorts).
    int256 public cumulativeFundingWad;
    int256 public currentFundingRatePerHourWad;
    uint256 public lastFundingUpdatedAt;
    uint256 public maxHourlyFundingWad;

    event ClearingHouseBound(address indexed ch);
    event FundingRateUpdated(int256 ratePerHourWad);
    event FundingAccrued(uint256 elapsed, int256 deltaWad, int256 newCumulativeWad);

    modifier onlyAdmin() {
        require(
            accessControl.hasRole(accessControl.RISK_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_RISK"
        );
        _;
    }

    modifier onlyClearingHouse() {
        require(msg.sender == clearingHouse, "ONLY_CH");
        _;
    }

    constructor(address accessControl_) {
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = PerpAccessControl(accessControl_);
        maxHourlyFundingWad = 5e15; // 0.5% per hour cap
        lastFundingUpdatedAt = block.timestamp;
    }

    function setClearingHouse(address ch_) external onlyAdmin {
        require(ch_ != address(0), "ZERO_CH");
        clearingHouse = ch_;
        emit ClearingHouseBound(ch_);
    }

    function setFundingRatePerHour(int256 ratePerHourWad) external onlyAdmin {
        uint256 absRate = PerpMathLib.absInt256(ratePerHourWad);
        require(absRate <= maxHourlyFundingWad, "FUNDING_RATE_CAP");
        accrueFunding();
        currentFundingRatePerHourWad = ratePerHourWad;
        emit FundingRateUpdated(ratePerHourWad);
    }

    function accrueFunding() public returns (int256 newCum) {
        uint256 elapsed = block.timestamp > lastFundingUpdatedAt ? block.timestamp - lastFundingUpdatedAt : 0;
        lastFundingUpdatedAt = block.timestamp;
        if (elapsed > 0 && currentFundingRatePerHourWad != 0) {
            int256 delta = (currentFundingRatePerHourWad * int256(elapsed)) / int256(3600);
            cumulativeFundingWad += delta;
            emit FundingAccrued(elapsed, delta, cumulativeFundingWad);
        }
        return cumulativeFundingWad;
    }

    /// @notice Positive return => trader pays funding; negative return => trader receives funding (in 1e18 USD).
    function computeFundingPayment18(int256 positionSize18, int256 entryFundingWad) public view returns (int256) {
        if (positionSize18 == 0) return 0;
        int256 diff = cumulativeFundingWad - entryFundingWad;
        return (positionSize18 * diff) / int256(PerpMathLib.WAD);
    }
}
"""


def _render_insurance_fund() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./PerpAccessControl.sol";

contract InsuranceFundBackstop {
    MockERC20 public immutable collateralToken;
    PerpAccessControl public immutable accessControl;

    address public clearingHouse;
    uint256 public insuranceReserve;
    uint256 public totalDeficitsCovered;
    uint256 public uncoveredAdlDeficit;

    event ClearingHouseBound(address indexed ch);
    event InsuranceFunded(address indexed funder, uint256 amount, uint256 newReserve);
    event BadDebtCovered(uint256 requested, uint256 paidFromInsurance, uint256 remainingAdlDeficit);

    modifier onlyAdmin() {
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }

    modifier onlyClearingHouse() {
        require(msg.sender == clearingHouse, "ONLY_CH");
        _;
    }

    constructor(address collateralToken_, address accessControl_) {
        require(collateralToken_ != address(0) && accessControl_ != address(0), "ZERO_ADDR");
        collateralToken = MockERC20(collateralToken_);
        accessControl = PerpAccessControl(accessControl_);
    }

    function setClearingHouse(address ch_) external onlyAdmin {
        require(ch_ != address(0), "ZERO_CH");
        clearingHouse = ch_;
        emit ClearingHouseBound(ch_);
    }

    function fundInsurance(uint256 amount) external {
        require(amount > 0, "ZERO_AMOUNT");
        require(collateralToken.transferFrom(msg.sender, address(this), amount), "PULL_FAIL");
        insuranceReserve += amount;
        emit InsuranceFunded(msg.sender, amount, insuranceReserve);
    }

    function receivePenalty(uint256 amount) external onlyClearingHouse {
        if (amount == 0) return;
        insuranceReserve += amount;
    }

    function coverBadDebt(uint256 deficit) external onlyClearingHouse returns (uint256 covered, uint256 adlResidual) {
        if (deficit == 0) return (0, 0);
        covered = deficit > insuranceReserve ? insuranceReserve : deficit;
        adlResidual = deficit - covered;
        if (covered > 0) {
            insuranceReserve -= covered;
            totalDeficitsCovered += covered;
            require(collateralToken.transfer(clearingHouse, covered), "INSURANCE_PAY_FAIL");
        }
        if (adlResidual > 0) {
            uncoveredAdlDeficit += adlResidual;
        }
        emit BadDebtCovered(deficit, covered, adlResidual);
    }
}
"""


def _render_lp_backstop_vault(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    apr_bps = int(variant.params["maint_apr_bps"])
    bug_lp = "maintenance_fee_rounding_direction" in bugs

    if bug_lp:
        nav_fn = """    function lpNetAssets() public view returns (uint256) {
        return collateralToken.balanceOf(address(this));
    }"""
        fee_hours_check = """        uint256 chargeableHours = elapsed / 1 hours;
        if (chargeableHours == 0 || totalLpShares == 0) return 0;"""
    else:
        nav_fn = """    function lpNetAssets() public view returns (uint256) {
        uint256 rawBal = collateralToken.balanceOf(address(this));
        return rawBal > reservedTraderPnl ? rawBal - reservedTraderPnl : 0;
    }"""
        fee_hours_check = """        uint256 chargeableHours = elapsed / 1 hours;
        if (chargeableHours > MAX_CHARGE_HOURS) {
            chargeableHours = MAX_CHARGE_HOURS;
        }
        if (chargeableHours == 0 || totalLpShares == 0) return 0;"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./PerpAccessControl.sol";
import "./PerpMathLib.sol";

contract BackstopLiquidityVault {{
    using PerpMathLib for uint256;

    uint256 public constant HOURS_PER_YEAR = 8_760;
    uint256 public constant MAX_CHARGE_HOURS = HOURS_PER_YEAR;
    uint256 public constant VIRTUAL_OFFSET = 1e6;

    MockERC20 public immutable collateralToken;
    PerpAccessControl public immutable accessControl;

    address public clearingHouse;
    address public feeRecipient;
    uint256 public maintenanceAprBps;
    uint256 public lastFeeCrystallizedAt;
    uint256 public totalLpShares;
    uint256 public reservedTraderPnl;

    mapping(address => uint256) public lpSharesOf;

    event ClearingHouseBound(address indexed ch);
    event LpDeposited(address indexed lp, uint256 assets, uint256 shares);
    event LpWithdrawn(address indexed lp, uint256 shares, uint256 assetsOut);
    event MaintenanceFeeCrystallized(uint256 chargeableHours, uint256 feeSharesMinted);
    event ReservedTraderPnlUpdated(uint256 newReservedPnl);

    modifier onlyAdmin() {{
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }}

    constructor(address collateralToken_, address accessControl_, address feeRecipient_) {{
        require(collateralToken_ != address(0) && accessControl_ != address(0) && feeRecipient_ != address(0), "ZERO_ADDR");
        collateralToken = MockERC20(collateralToken_);
        accessControl = PerpAccessControl(accessControl_);
        feeRecipient = feeRecipient_;
        maintenanceAprBps = {apr_bps};
        lastFeeCrystallizedAt = block.timestamp;
    }}

    function setClearingHouse(address ch_) external onlyAdmin {{
        require(ch_ != address(0), "ZERO_CH");
        clearingHouse = ch_;
        emit ClearingHouseBound(ch_);
    }}

    function setReservedTraderPnl(uint256 amount) external {{
        require(
            msg.sender == clearingHouse || accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_CH_OR_ADMIN"
        );
        reservedTraderPnl = amount;
        emit ReservedTraderPnlUpdated(amount);
    }}

{nav_fn}

    function depositLp(uint256 assets) external returns (uint256 shares) {{
        require(assets > 0, "ZERO_ASSETS");
        uint256 nav = lpNetAssets();
        shares = PerpMathLib.mulDivDown(assets, totalLpShares + VIRTUAL_OFFSET, nav + VIRTUAL_OFFSET);
        require(shares > 0, "ZERO_SHARES");
        require(collateralToken.transferFrom(msg.sender, address(this), assets), "PULL_FAIL");
        lpSharesOf[msg.sender] += shares;
        totalLpShares += shares;
        emit LpDeposited(msg.sender, assets, shares);
    }}

    function withdrawLp(uint256 shares, address receiver) external returns (uint256 assetsOut) {{
        require(receiver != address(0) && shares > 0 && lpSharesOf[msg.sender] >= shares, "INVALID_WITHDRAW");
        uint256 nav = lpNetAssets();
        assetsOut = PerpMathLib.mulDivDown(shares, nav, totalLpShares);
        require(assetsOut <= nav, "EXCEEDS_FREE_LP_NAV");
        lpSharesOf[msg.sender] -= shares;
        totalLpShares -= shares;
        require(collateralToken.transfer(receiver, assetsOut), "TRANSFER_FAIL");
        emit LpWithdrawn(msg.sender, shares, assetsOut);
    }}

    function crystallizeMaintenanceFee() external returns (uint256 feeShares) {{
        uint256 elapsed = block.timestamp > lastFeeCrystallizedAt ? block.timestamp - lastFeeCrystallizedAt : 0;
{fee_hours_check}
        lastFeeCrystallizedAt = block.timestamp;

        uint256 feeBpsTotal = (maintenanceAprBps * chargeableHours) / HOURS_PER_YEAR;
        if (feeBpsTotal == 0) return 0;
        if (feeBpsTotal >= PerpMathLib.BPS) {{
            feeBpsTotal = PerpMathLib.BPS - 1;
        }}
        feeShares = PerpMathLib.mulDivDown(totalLpShares, feeBpsTotal, PerpMathLib.BPS - feeBpsTotal);
        if (feeShares > 0) {{
            lpSharesOf[feeRecipient] += feeShares;
            totalLpShares += feeShares;
            emit MaintenanceFeeCrystallized(chargeableHours, feeShares);
        }}
    }}
}}
"""


def _render_margin_validator(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    p = variant.params
    bug_pre = "margin_check_uses_pre_position" in bugs

    if bug_pre:
        im_check_body = """        uint256 absChecked = PerpMathLib.absInt256(currentSize18);
        uint256 notional18 = PerpMathLib.wmulUp(absChecked, markPrice18);
        uint256 requiredIm18 = PerpMathLib.bpsMulUp(notional18, initialMarginBps);
        return equity18 >= int256(requiredIm18);"""
    else:
        im_check_body = """        uint256 absChecked = PerpMathLib.absInt256(newSize18);
        uint256 notional18 = PerpMathLib.wmulUp(absChecked, markPrice18);
        uint256 requiredIm18 = PerpMathLib.bpsMulUp(notional18, initialMarginBps);
        return equity18 >= int256(requiredIm18);"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./PerpMathLib.sol";

contract MarginRiskValidator {{
    uint256 public immutable initialMarginBps;
    uint256 public immutable maintenanceMarginBps;

    constructor() {{
        initialMarginBps = {p['im_bps']};
        maintenanceMarginBps = {p['mm_bps']};
    }}

    function unrealizedPnl18(
        int256 size18,
        uint256 entryPrice18,
        uint256 markPrice18
    ) public pure returns (int256) {{
        if (size18 == 0) return 0;
        int256 priceDiff = int256(markPrice18) - int256(entryPrice18);
        return (size18 * priceDiff) / int256(PerpMathLib.WAD);
    }}

    function checkInitialMargin(
        int256 currentSize18,
        int256 newSize18,
        uint256 markPrice18,
        int256 equity18
    ) external view returns (bool) {{
{im_check_body}
    }}

    function isLiquidatable(
        int256 size18,
        uint256 markPrice18,
        int256 equity18
    ) external view returns (bool) {{
        if (size18 == 0) return false;
        uint256 absSize = PerpMathLib.absInt256(size18);
        uint256 notional18 = PerpMathLib.wmulUp(absSize, markPrice18);
        uint256 requiredMm18 = PerpMathLib.bpsMulUp(notional18, maintenanceMarginBps);
        return equity18 < int256(requiredMm18);
    }}
}}
"""


def _render_clearing_house(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    p = variant.params
    bug_fund = "funding_not_settled_on_resize" in bugs
    bug_round = "stale_oracle_request_id" in bugs
    bug_fee = "fee_computed_before_size_clamp" in bugs
    bug_bd = "bad_debt_skips_insurance_waterfall" in bugs

    if bug_fund:
        settle_funding_on_open = """        pos.entryFundingIndex = cumFunding;"""
    else:
        settle_funding_on_open = """        if (pos.size18 != 0) {
            _applyFunding(trader, pos, cumFunding);
        }
        pos.entryFundingIndex = cumFunding;"""

    if bug_round:
        round_check = """        (uint256 execPrice18, ) = oracleGuard.readHistoricalRound(oracleRoundId);"""
    else:
        round_check = """        (uint256 execPrice18, uint256 roundTs) = oracleGuard.readHistoricalRound(oracleRoundId);
        require(oracleRoundId > ord.commitRoundId && roundTs >= ord.committedAt, "STALE_EXECUTION_ROUND");"""

    if bug_fee:
        close_fee_block = """        uint256 rawFee18 = PerpMathLib.bpsMulUp(PerpMathLib.wmulUp(requestedCloseAbs, markPrice18), tradingFeeBps);
        uint256 closeAbs = requestedCloseAbs > absPos ? absPos : requestedCloseAbs;"""
    else:
        close_fee_block = """        uint256 closeAbs = requestedCloseAbs > absPos ? absPos : requestedCloseAbs;
        uint256 rawFee18 = PerpMathLib.bpsMulUp(PerpMathLib.wmulUp(closeAbs, markPrice18), tradingFeeBps);"""

    if bug_bd:
        bad_debt_block = """        if (equity18 < 0) {
            uint256 lostMargin = pos.margin;
            pos.margin = 0;
            totalTraderMargin -= lostMargin;
            uint256 bounty = PerpMathLib.min(keeperBountyCol, collateralToken.balanceOf(address(this)));
            if (bounty > 0) {
                require(collateralToken.transfer(msg.sender, bounty), "BOUNTY_FAIL");
            }
            emit PositionLiquidated(trader, msg.sender, absSize, bounty, uint256(-equity18));
        }"""
    else:
        bad_debt_block = """        if (equity18 < 0) {
            uint256 deficitCol = PerpMathLib.scaleFrom18Up(uint256(-equity18), colDec);
            uint256 lostMargin = pos.margin;
            pos.margin = 0;
            totalTraderMargin -= lostMargin;
            uint256 totalNeed = deficitCol + keeperBountyCol;
            (uint256 covered, ) = insuranceFund.coverBadDebt(totalNeed);
            uint256 bounty = covered > deficitCol ? covered - deficitCol : 0;
            if (bounty > 0) {
                require(collateralToken.transfer(msg.sender, bounty), "BOUNTY_FAIL");
            }
            emit PositionLiquidated(trader, msg.sender, absSize, bounty, deficitCol);
        }"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./BackstopLiquidityVault.sol";
import "./FundingRateTracker.sol";
import "./InsuranceFundBackstop.sol";
import "./MarginRiskValidator.sol";
import "./MarkPriceOracleGuard.sol";
import "./MockERC20.sol";
import "./PerpAccessControl.sol";
import "./PerpComplianceRegistry.sol";
import "./PerpMathLib.sol";

contract PerpClearingHouse {{
    using PerpMathLib for uint256;

    struct Position {{
        int256 size18;
        uint256 entryPrice18;
        uint256 margin;
        int256 entryFundingIndex;
    }}

    struct DelayedOrder {{
        address trader;
        int256 sizeDelta18;
        uint256 committedAt;
        uint256 commitRoundId;
        bool executed;
    }}

    MockERC20 public immutable collateralToken;
    uint8 public immutable colDec;
    PerpAccessControl public immutable accessControl;
    PerpComplianceRegistry public immutable compliance;
    MarkPriceOracleGuard public immutable oracleGuard;
    FundingRateTracker public immutable fundingTracker;
    InsuranceFundBackstop public immutable insuranceFund;
    BackstopLiquidityVault public immutable lpVault;
    MarginRiskValidator public immutable marginValidator;

    uint256 public tradingFeeBps;
    uint256 public liquidationBountyBps;
    uint256 public totalTraderMargin;
    uint256 public totalProtocolFees;
    uint256 public longOpenInterest18;
    uint256 public shortOpenInterest18;
    uint256 public nextOrderId;

    mapping(address => Position) public positions;
    mapping(uint256 => DelayedOrder) public delayedOrders;

    event MarginDeposited(address indexed trader, uint256 amount);
    event MarginWithdrawn(address indexed trader, address indexed receiver, uint256 amount);
    event PositionOpened(address indexed trader, int256 sizeDelta18, int256 newSize18, uint256 execPrice18, uint256 feeCol);
    event PositionReduced(address indexed trader, uint256 closedAbs18, int256 realizedPnl18, uint256 feeCol);
    event DelayedOrderCommitted(uint256 indexed orderId, address indexed trader, int256 sizeDelta18, uint256 commitRoundId);
    event PositionLiquidated(address indexed trader, address indexed keeper, uint256 closedAbs18, uint256 keeperBounty, uint256 badDebt);

    constructor(
        address collateralToken_,
        address accessControl_,
        address compliance_,
        address oracleGuard_,
        address fundingTracker_,
        address insuranceFund_,
        address lpVault_,
        address marginValidator_
    ) {{
        collateralToken = MockERC20(collateralToken_);
        colDec = collateralToken.decimals();
        accessControl = PerpAccessControl(accessControl_);
        compliance = PerpComplianceRegistry(compliance_);
        oracleGuard = MarkPriceOracleGuard(oracleGuard_);
        fundingTracker = FundingRateTracker(fundingTracker_);
        insuranceFund = InsuranceFundBackstop(insuranceFund_);
        lpVault = BackstopLiquidityVault(lpVault_);
        marginValidator = MarginRiskValidator(marginValidator_);
        tradingFeeBps = {p['trade_fee_bps']};
        liquidationBountyBps = 100;
    }}

    function depositMargin(uint256 amount) external {{
        require(!accessControl.paused(), "CH_PAUSED");
        require(amount > 0 && compliance.checkAccount(msg.sender), "INVALID_DEPOSIT");
        require(collateralToken.transferFrom(msg.sender, address(this), amount), "PULL_FAIL");
        positions[msg.sender].margin += amount;
        totalTraderMargin += amount;
        emit MarginDeposited(msg.sender, amount);
    }}

    function withdrawMargin(uint256 amount, address receiver) external {{
        require(receiver != address(0) && amount > 0, "INVALID_WITHDRAW");
        Position storage pos = positions[msg.sender];
        require(pos.margin >= amount, "INSUFFICIENT_MARGIN");

        int256 cumFunding = fundingTracker.accrueFunding();
        if (pos.size18 != 0) {{
            _applyFunding(msg.sender, pos, cumFunding);
            require(pos.margin >= amount, "INSUFFICIENT_MARGIN_AFTER_FUNDING");
        }}

        pos.margin -= amount;
        totalTraderMargin -= amount;

        if (pos.size18 != 0) {{
            (uint256 markPrice18, , ) = oracleGuard.currentMarkPrice();
            int256 eq18 = _positionEquity18(pos, markPrice18);
            require(marginValidator.checkInitialMargin(pos.size18, pos.size18, markPrice18, eq18), "MARGIN_BELOW_IM");
        }}

        require(collateralToken.transfer(receiver, amount), "TRANSFER_FAIL");
        emit MarginWithdrawn(msg.sender, receiver, amount);
    }}

    function openOrIncreasePosition(int256 sizeDelta18) external {{
        require(!accessControl.paused(), "CH_PAUSED");
        (uint256 markPrice18, , ) = oracleGuard.currentMarkPrice();
        _executeOpenOrIncrease(msg.sender, sizeDelta18, markPrice18);
    }}

    function commitDelayedOrder(int256 sizeDelta18) external returns (uint256 orderId) {{
        require(!accessControl.paused(), "CH_PAUSED");
        require(sizeDelta18 != 0, "ZERO_DELTA");
        (, , uint256 currentRound) = oracleGuard.currentMarkPrice();
        orderId = ++nextOrderId;
        delayedOrders[orderId] = DelayedOrder({{
            trader: msg.sender,
            sizeDelta18: sizeDelta18,
            committedAt: block.timestamp,
            commitRoundId: currentRound,
            executed: false
        }});
        emit DelayedOrderCommitted(orderId, msg.sender, sizeDelta18, currentRound);
    }}

    function executeDelayedOrder(uint256 orderId, uint256 oracleRoundId) external {{
        DelayedOrder storage ord = delayedOrders[orderId];
        require(!ord.executed && ord.trader != address(0), "INVALID_ORDER");
{round_check}
        ord.executed = true;
        _executeOpenOrIncrease(ord.trader, ord.sizeDelta18, execPrice18);
    }}

    function reduceOrClosePosition(uint256 requestedCloseAbs) external {{
        require(requestedCloseAbs > 0, "ZERO_CLOSE");
        Position storage pos = positions[msg.sender];
        require(pos.size18 != 0, "NO_POSITION");

        int256 cumFunding = fundingTracker.accrueFunding();
        _applyFunding(msg.sender, pos, cumFunding);

        (uint256 markPrice18, , ) = oracleGuard.currentMarkPrice();
        uint256 absPos = PerpMathLib.absInt256(pos.size18);
{close_fee_block}
        uint256 feeCol = PerpMathLib.scaleFrom18Up(rawFee18, colDec);
        int256 closeSigned = pos.size18 > 0 ? int256(closeAbs) : -int256(closeAbs);
        int256 realizedPnl18 = marginValidator.unrealizedPnl18(closeSigned, pos.entryPrice18, markPrice18);

        _updateOi(pos.size18, false);
        pos.size18 -= closeSigned;
        if (pos.size18 == 0) {{
            pos.entryPrice18 = 0;
            pos.entryFundingIndex = 0;
        }} else {{
            _updateOi(pos.size18, true);
        }}

        _settleRealizedPnlAndFee(pos, realizedPnl18, feeCol);
        emit PositionReduced(msg.sender, closeAbs, realizedPnl18, feeCol);
    }}

    function liquidatePosition(address trader) external {{
        Position storage pos = positions[trader];
        require(pos.size18 != 0, "NO_POSITION");

        int256 cumFunding = fundingTracker.accrueFunding();
        _applyFunding(trader, pos, cumFunding);

        (uint256 markPrice18, , ) = oracleGuard.currentMarkPrice();
        int256 equity18 = _positionEquity18(pos, markPrice18);
        require(marginValidator.isLiquidatable(pos.size18, markPrice18, equity18), "POSITION_HEALTHY");

        uint256 absSize = PerpMathLib.absInt256(pos.size18);
        uint256 notional18 = PerpMathLib.wmulUp(absSize, markPrice18);
        uint256 keeperBountyCol = PerpMathLib.scaleFrom18Down(PerpMathLib.bpsMulDown(notional18, liquidationBountyBps), colDec);

        _updateOi(pos.size18, false);
        pos.size18 = 0;
        pos.entryPrice18 = 0;
        pos.entryFundingIndex = 0;

{bad_debt_block} else {{
            uint256 remainingCol = PerpMathLib.scaleFrom18Down(uint256(equity18), colDec);
            uint256 oldMargin = pos.margin;
            uint256 bounty = keeperBountyCol > remainingCol ? remainingCol : keeperBountyCol;
            uint256 toInsurance = remainingCol - bounty;
            pos.margin = 0;
            totalTraderMargin -= oldMargin;
            if (bounty > 0) {{
                require(collateralToken.transfer(msg.sender, bounty), "BOUNTY_FAIL");
            }}
            if (toInsurance > 0) {{
                require(collateralToken.transfer(address(insuranceFund), toInsurance), "INS_TRANSFER_FAIL");
                insuranceFund.receivePenalty(toInsurance);
            }}
            emit PositionLiquidated(trader, msg.sender, absSize, bounty, 0);
        }}
    }}

    function accountEquity18(address trader) external view returns (int256) {{
        Position storage pos = positions[trader];
        if (pos.size18 == 0) {{
            return int256(PerpMathLib.scaleTo18(pos.margin, colDec));
        }}
        (uint256 markPrice18, , ) = oracleGuard.currentMarkPrice();
        return _positionEquity18(pos, markPrice18);
    }}

    function _executeOpenOrIncrease(address trader, int256 sizeDelta18, uint256 execPrice18) internal {{
        require(sizeDelta18 != 0, "ZERO_DELTA");
        Position storage pos = positions[trader];
        require(pos.size18 == 0 || (pos.size18 > 0) == (sizeDelta18 > 0), "USE_REDUCE_TO_FLIP");

        int256 cumFunding = fundingTracker.accrueFunding();
{settle_funding_on_open}

        int256 oldSize = pos.size18;
        int256 newSize = oldSize + sizeDelta18;
        uint256 absOld = PerpMathLib.absInt256(oldSize);
        uint256 absDelta = PerpMathLib.absInt256(sizeDelta18);
        uint256 absNew = PerpMathLib.absInt256(newSize);

        uint256 fee18 = PerpMathLib.bpsMulUp(PerpMathLib.wmulUp(absDelta, execPrice18), tradingFeeBps);
        uint256 feeCol = PerpMathLib.scaleFrom18Up(fee18, colDec);
        require(pos.margin >= feeCol, "INSUFFICIENT_FEE_MARGIN");
        pos.margin -= feeCol;
        totalTraderMargin -= feeCol;
        totalProtocolFees += feeCol;

        uint256 newEntry = absOld == 0
            ? execPrice18
            : ((absOld * pos.entryPrice18) + (absDelta * execPrice18)) / absNew;

        if (oldSize != 0) _updateOi(oldSize, false);
        pos.size18 = newSize;
        pos.entryPrice18 = newEntry;
        _updateOi(newSize, true);

        int256 eq18 = _positionEquity18(pos, execPrice18);
        require(marginValidator.checkInitialMargin(oldSize, newSize, execPrice18, eq18), "INSUFFICIENT_INITIAL_MARGIN");
        emit PositionOpened(trader, sizeDelta18, newSize, execPrice18, feeCol);
    }}

    function _applyFunding(address, Position storage pos, int256 cumFunding) internal {{
        int256 fundingPay18 = fundingTracker.computeFundingPayment18(pos.size18, pos.entryFundingIndex);
        pos.entryFundingIndex = cumFunding;
        if (fundingPay18 > 0) {{
            uint256 payCol = PerpMathLib.scaleFrom18Up(uint256(fundingPay18), colDec);
            uint256 deducted = payCol > pos.margin ? pos.margin : payCol;
            pos.margin -= deducted;
            totalTraderMargin -= deducted;
            totalProtocolFees += deducted;
        }} else if (fundingPay18 < 0) {{
            uint256 recvCol = PerpMathLib.scaleFrom18Down(uint256(-fundingPay18), colDec);
            uint256 avail = collateralToken.balanceOf(address(this));
            uint256 freePool = avail > totalTraderMargin ? avail - totalTraderMargin : 0;
            uint256 credit = recvCol > freePool ? freePool : recvCol;
            pos.margin += credit;
            totalTraderMargin += credit;
        }}
    }}

    function _settleRealizedPnlAndFee(Position storage pos, int256 realizedPnl18, uint256 feeCol) internal {{
        if (realizedPnl18 >= 0) {{
            uint256 profitCol = PerpMathLib.scaleFrom18Down(uint256(realizedPnl18), colDec);
            uint256 avail = collateralToken.balanceOf(address(this));
            uint256 freePool = avail > totalTraderMargin ? avail - totalTraderMargin : 0;
            uint256 credited = profitCol > freePool ? freePool : profitCol;
            pos.margin += credited;
            totalTraderMargin += credited;
        }} else {{
            uint256 lossCol = PerpMathLib.scaleFrom18Up(uint256(-realizedPnl18), colDec);
            uint256 deducted = lossCol > pos.margin ? pos.margin : lossCol;
            pos.margin -= deducted;
            totalTraderMargin -= deducted;
        }}
        uint256 feeDeducted = feeCol > pos.margin ? pos.margin : feeCol;
        pos.margin -= feeDeducted;
        totalTraderMargin -= feeDeducted;
        totalProtocolFees += feeDeducted;
    }}

    function _positionEquity18(Position storage pos, uint256 markPrice18) internal view returns (int256) {{
        int256 margin18 = int256(PerpMathLib.scaleTo18(pos.margin, colDec));
        int256 upnl18 = marginValidator.unrealizedPnl18(pos.size18, pos.entryPrice18, markPrice18);
        int256 pendingFunding18 = fundingTracker.computeFundingPayment18(pos.size18, pos.entryFundingIndex);
        return margin18 + upnl18 - pendingFunding18;
    }}

    function _updateOi(int256 size18, bool add) internal {{
        uint256 absSize = PerpMathLib.absInt256(size18);
        if (size18 > 0) {{
            longOpenInterest18 = add ? longOpenInterest18 + absSize : (longOpenInterest18 > absSize ? longOpenInterest18 - absSize : 0);
        }} else if (size18 < 0) {{
            shortOpenInterest18 = add ? shortOpenInterest18 + absSize : (shortOpenInterest18 > absSize ? shortOpenInterest18 - absSize : 0);
        }}
    }}
}}
"""


def _render_perp_lens() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./BackstopLiquidityVault.sol";
import "./FundingRateTracker.sol";
import "./InsuranceFundBackstop.sol";
import "./PerpClearingHouse.sol";

contract PerpTelemetryLens {
    PerpClearingHouse public immutable ch;
    FundingRateTracker public immutable funding;
    InsuranceFundBackstop public immutable insurance;
    BackstopLiquidityVault public immutable lpVault;

    struct MarketSnapshot {
        uint256 totalTraderMargin;
        uint256 longOi18;
        uint256 shortOi18;
        int256 cumulativeFundingWad;
        uint256 insuranceReserve;
        uint256 lpNetAssets;
        uint256 lpTotalShares;
    }

    constructor(address ch_, address funding_, address insurance_, address lpVault_) {
        ch = PerpClearingHouse(ch_);
        funding = FundingRateTracker(funding_);
        insurance = InsuranceFundBackstop(insurance_);
        lpVault = BackstopLiquidityVault(lpVault_);
    }

    function getMarketSnapshot() external view returns (MarketSnapshot memory m) {
        m.totalTraderMargin = ch.totalTraderMargin();
        m.longOi18 = ch.longOpenInterest18();
        m.shortOi18 = ch.shortOpenInterest18();
        m.cumulativeFundingWad = funding.cumulativeFundingWad();
        m.insuranceReserve = insurance.insuranceReserve();
        m.lpNetAssets = lpVault.lpNetAssets();
        m.lpTotalShares = lpVault.totalLpShares();
    }
}
"""


def _render_smoke_test(variant: GeneratorVariant) -> str:
    c_dec = int(variant.params["col_dec"])
    c_unit = 10**c_dec
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./TestBase.sol";
import "../src/MockERC20.sol";
import "../src/MockOracle.sol";
import "../src/PerpAccessControl.sol";
import "../src/PerpComplianceRegistry.sol";
import "../src/MarkPriceOracleGuard.sol";
import "../src/FundingRateTracker.sol";
import "../src/InsuranceFundBackstop.sol";
import "../src/BackstopLiquidityVault.sol";
import "../src/MarginRiskValidator.sol";
import "../src/PerpClearingHouse.sol";
import "../src/PerpTelemetryLens.sol";

contract PerpProtocolTest is TestBase {{
    uint256 internal constant C_UNIT = {c_unit};
    address internal constant INDEX_ASSET = address(0xE740);
    address internal constant TRADER = address(0xA11CE);
    address internal constant LP = address(0xB0B);
    address internal constant FEE_RECIP = address(0xFEE1);

    MockERC20 internal usdc;
    MockOracle internal oracle;
    PerpAccessControl internal ac;
    PerpComplianceRegistry internal compliance;
    MarkPriceOracleGuard internal oracleGuard;
    FundingRateTracker internal funding;
    InsuranceFundBackstop internal insurance;
    BackstopLiquidityVault internal lpVault;
    MarginRiskValidator internal validator;
    PerpClearingHouse internal ch;
    PerpTelemetryLens internal lens;

    function setUp() public {{
        vm.warp(1_700_000_000);
        usdc = new MockERC20("Margin USD", "mUSD", {c_dec});
        oracle = new MockOracle();
        ac = new PerpAccessControl(address(this));
        compliance = new PerpComplianceRegistry(address(ac));
        oracleGuard = new MarkPriceOracleGuard(address(ac), address(oracle), INDEX_ASSET);
        funding = new FundingRateTracker(address(ac));
        insurance = new InsuranceFundBackstop(address(usdc), address(ac));
        lpVault = new BackstopLiquidityVault(address(usdc), address(ac), FEE_RECIP);
        validator = new MarginRiskValidator();
        ch = new PerpClearingHouse(
            address(usdc),
            address(ac),
            address(compliance),
            address(oracleGuard),
            address(funding),
            address(insurance),
            address(lpVault),
            address(validator)
        );
        lens = new PerpTelemetryLens(address(ch), address(funding), address(insurance), address(lpVault));

        funding.setClearingHouse(address(ch));
        insurance.setClearingHouse(address(ch));
        lpVault.setClearingHouse(address(ch));

        oracle.setPrice(INDEX_ASSET, 2_000e18, block.timestamp);
        usdc.mint(TRADER, 100_000 * C_UNIT);
        usdc.mint(LP, 100_000 * C_UNIT);
        usdc.mint(address(this), 100_000 * C_UNIT);
        usdc.approve(address(insurance), 50_000 * C_UNIT);
        insurance.fundInsurance(50_000 * C_UNIT);
    }}

    function test_smokeOpenCloseAndWithdraw() public {{
        vm.startPrank(TRADER);
        usdc.approve(address(ch), 10_000 * C_UNIT);
        ch.depositMargin(10_000 * C_UNIT);
        // Open 2 ETH long ($4,000 notional on $10,000 margin).
        ch.openOrIncreasePosition(2e18);
        ch.reduceOrClosePosition(2e18);
        (int256 sz, , uint256 mrg, ) = ch.positions(TRADER);
        assertEq(sz, int256(0), "closed");
        ch.withdrawMargin(mrg, TRADER);
        vm.stopPrank();
        assertGt(usdc.balanceOf(TRADER), 99_000 * C_UNIT, "margin returned");
    }}

    function test_smokeLpVaultAndLens() public {{
        vm.startPrank(LP);
        usdc.approve(address(lpVault), 20_000 * C_UNIT);
        uint256 sh = lpVault.depositLp(20_000 * C_UNIT);
        vm.stopPrank();
        assertGt(sh, 0, "lp shares");
        assertEq(lens.getMarketSnapshot().lpNetAssets, 20_000 * C_UNIT, "lens lp nav");
    }}
}}
"""


def _render_security_test(variant: GeneratorVariant) -> tuple[str, tuple[str, ...]]:
    c_dec = int(variant.params["col_dec"])
    c_unit = 10**c_dec
    bugs = set(variant.bugs)

    methods: list[str] = []
    f2p_ids: list[str] = []

    if "margin_check_uses_pre_position" in bugs:
        f2p_ids.append("PerpSecurityTest::test_initialMarginCheckMustUsePostTradePositionSize")
        methods.append("""
    function test_initialMarginCheckMustUsePostTradePositionSize() public {
        // Trader deposits only $500 margin and tries to open 20 ETH ($40,000 notional = 80x leverage >> max IM leverage).
        vm.startPrank(TRADER);
        usdc.approve(address(ch), 500 * C_UNIT);
        ch.depositMargin(500 * C_UNIT);
        vm.expectRevert();
        ch.openOrIncreasePosition(20e18);
        vm.stopPrank();
    }""")

    if "funding_not_settled_on_resize" in bugs:
        f2p_ids.append("PerpSecurityTest::test_resizingPositionCannotEraseAccruedFundingDebt")
        methods.append("""
    function test_resizingPositionCannotEraseAccruedFundingDebt() public {
        // Set positive funding rate of 0.5% per hour (longs pay).
        funding.setFundingRatePerHour(5e15);

        vm.startPrank(TRADER);
        usdc.approve(address(ch), 10_000 * C_UNIT);
        ch.depositMargin(10_000 * C_UNIT);
        ch.openOrIncreasePosition(10e18); // 10 ETH long
        vm.stopPrank();

        // Advance 20 hours: trader owes 10 * 20 * 0.005 = 1.0 ($1 per 1e18 * 10 = $1000? wait: 10e18 * 0.1e18 / 1e18 = 1e18 = $1, let's check magnitude!).
        // Funding per 1e18 base = 5e15/hr * 20hr = 0.1e18 -> for 100e18 size? Wait: 10e18 * 0.1 = 1e18 ($1).
        // Let's warp 200 hours with fresh oracle so accrued funding is 10e18 * 1e18 = $10 (clearly > 0 in 6d/8d/18d).
        vm.warp(block.timestamp + 200 hours);
        oracle.setPrice(INDEX_ASSET, 2_000e18, block.timestamp);

        (, , uint256 marginBefore, ) = ch.positions(TRADER);
        // Attacker adds tiny 1e15 size trying to overwrite entryFundingIndex and erase accrued funding!
        vm.prank(TRADER);
        ch.openOrIncreasePosition(1e15);
        (, , uint256 marginAfter, ) = ch.positions(TRADER);

        // Margin must drop by at least $9 (accrued funding settled) plus tiny trade fee.
        assertLe(marginAfter, marginBefore - (9 * C_UNIT), "accrued funding must be deducted on resize");
    }""")

    if "stale_oracle_request_id" in bugs:
        f2p_ids.append("PerpSecurityTest::test_delayedOrderCannotExecuteAtPreCommitOracleRound")
        methods.append("""
    function test_delayedOrderCannotExecuteAtPreCommitOracleRound() public {
        // Round 1 at price $2,000, then price rises to $2,400 at Round 2.
        uint256 oldRound = oracle.roundId(INDEX_ASSET);
        vm.warp(block.timestamp + 60);
        oracle.setPrice(INDEX_ASSET, 2_400e18, block.timestamp);

        vm.startPrank(TRADER);
        usdc.approve(address(ch), 10_000 * C_UNIT);
        ch.depositMargin(10_000 * C_UNIT);
        uint256 oid = ch.commitDelayedOrder(2e18);
        vm.stopPrank();

        // Trying to execute the newly committed order against pre-commit oldRound ($2,000) must revert!
        vm.expectRevert();
        ch.executeDelayedOrder(oid, oldRound);

        // Executing against a post-commit Round 3 succeeds.
        vm.warp(block.timestamp + 60);
        oracle.setPrice(INDEX_ASSET, 2_450e18, block.timestamp);
        uint256 freshRound = oracle.roundId(INDEX_ASSET);
        ch.executeDelayedOrder(oid, freshRound);
        (int256 sz, , , ) = ch.positions(TRADER);
        assertEq(sz, int256(2e18), "executed on fresh round");
    }""")

    if "fee_computed_before_size_clamp" in bugs:
        f2p_ids.append("PerpSecurityTest::test_closingFeeUsesClampedPositionSizeNotRawInput")
        methods.append("""
    function test_closingFeeUsesClampedPositionSizeNotRawInput() public {
        vm.startPrank(TRADER);
        usdc.approve(address(ch), 10_000 * C_UNIT);
        ch.depositMargin(10_000 * C_UNIT);
        ch.openOrIncreasePosition(1e18); // 1 ETH ($2,000 notional)
        (, , uint256 marginBeforeClose, ) = ch.positions(TRADER);

        // User requests closing with 100e18 (e.g. "close all" sentinel >> 1e18 actual size).
        ch.reduceOrClosePosition(100e18);
        (, , uint256 marginAfterClose, ) = ch.positions(TRADER);
        vm.stopPrank();

        // Fee on 1 ETH ($2,000 notional) at <= 1% is at most $20, NOT fee on 100 ETH ($2,000)!
        assertGe(marginAfterClose, marginBeforeClose - (25 * C_UNIT), "closing fee overcharged on unclamped size");
    }""")

    if "bad_debt_skips_insurance_waterfall" in bugs:
        f2p_ids.append("PerpSecurityTest::test_bankruptLiquidationPullsDeficitFromInsuranceFund")
        methods.append("""
    function test_bankruptLiquidationPullsDeficitFromInsuranceFund() public {
        // Honest Trader 2 deposits $10,000 margin and stays idle.
        usdc.mint(TRADER2, 10_000 * C_UNIT);
        vm.startPrank(TRADER2);
        usdc.approve(address(ch), 10_000 * C_UNIT);
        ch.depositMargin(10_000 * C_UNIT);
        vm.stopPrank();

        // Trader 1 deposits $3,000 margin and opens 5 ETH long ($10,000 notional).
        vm.startPrank(TRADER);
        usdc.approve(address(ch), 3_000 * C_UNIT);
        ch.depositMargin(3_000 * C_UNIT);
        ch.openOrIncreasePosition(5e18);
        vm.stopPrank();

        // Price crashes 50% from $2,000 to $1,000: Trader 1 loses $5,000 on $3,000 margin -> $2,000 bad debt!
        oracle.setPrice(INDEX_ASSET, 1_000e18, block.timestamp);
        uint256 insBefore = insurance.insuranceReserve();

        vm.prank(KEEPER);
        ch.liquidatePosition(TRADER);

        // Insurance fund must have absorbed the bad debt + keeper bounty, leaving ClearingHouse solvent for TRADER2.
        assertLt(insurance.insuranceReserve(), insBefore, "insurance fund covered deficit");
        assertGe(usdc.balanceOf(address(ch)), ch.totalTraderMargin(), "clearinghouse stays solvent");

        vm.prank(TRADER2);
        ch.withdrawMargin(10_000 * C_UNIT, TRADER2);
        assertEq(usdc.balanceOf(TRADER2), 10_000 * C_UNIT, "honest trader fully withdraws");
    }""")

    if "maintenance_fee_rounding_direction" in bugs:
        f2p_ids.append("PerpSecurityTest::test_lpVaultProtectsReservedTraderPnlAndBoundsMaintenanceFee")
        methods.append("""
    function test_lpVaultProtectsReservedTraderPnlAndBoundsMaintenanceFee() public {
        vm.startPrank(LP);
        usdc.approve(address(lpVault), 10_000 * C_UNIT);
        uint256 sh = lpVault.depositLp(10_000 * C_UNIT);
        vm.stopPrank();

        // 4_000 C_UNIT inside lpVault is reserved for winning traders' unrealized PnL.
        lpVault.setReservedTraderPnl(4_000 * C_UNIT);
        assertEq(lpVault.lpNetAssets(), 6_000 * C_UNIT, "lpNetAssets excludes reserved trader PnL");

        // LP withdrawing all shares must leave reservedTraderPnl untouched inside the vault.
        vm.prank(LP);
        uint256 outAmt = lpVault.withdrawLp(sh, LP);
        assertLe(outAmt, 6_000 * C_UNIT, "LP cannot withdraw trader reserved PnL");
        assertGe(usdc.balanceOf(address(lpVault)), 4_000 * C_UNIT, "reserved PnL remains in vault");

        // Maintenance fee crystallization over 10 years must cap chargeableHours at 1 year (8760h).
        vm.startPrank(LP);
        usdc.approve(address(lpVault), 10_000 * C_UNIT);
        lpVault.depositLp(10_000 * C_UNIT);
        vm.stopPrank();
        uint256 preShares = lpVault.totalLpShares();
        vm.warp(block.timestamp + 3650 days);
        uint256 feeShares = lpVault.crystallizeMaintenanceFee();
        assertLe(feeShares, (preShares * 15) / 100, "fee catch-up bounded to 1 year");
    }""")

    methods_code = "\n".join(methods)
    sol = f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./TestBase.sol";
import "../src/MockERC20.sol";
import "../src/MockOracle.sol";
import "../src/PerpAccessControl.sol";
import "../src/PerpComplianceRegistry.sol";
import "../src/MarkPriceOracleGuard.sol";
import "../src/FundingRateTracker.sol";
import "../src/InsuranceFundBackstop.sol";
import "../src/BackstopLiquidityVault.sol";
import "../src/MarginRiskValidator.sol";
import "../src/PerpClearingHouse.sol";

contract PerpSecurityTest is TestBase {{
    uint256 internal constant C_UNIT = {c_unit};
    address internal constant INDEX_ASSET = address(0xE740);
    address internal constant TRADER = address(0xA11CE);
    address internal constant TRADER2 = address(0xA222);
    address internal constant LP = address(0xB0B);
    address internal constant KEEPER = address(0x3333);
    address internal constant FEE_RECIP = address(0xFEE1);

    MockERC20 internal usdc;
    MockOracle internal oracle;
    PerpAccessControl internal ac;
    PerpComplianceRegistry internal compliance;
    MarkPriceOracleGuard internal oracleGuard;
    FundingRateTracker internal funding;
    InsuranceFundBackstop internal insurance;
    BackstopLiquidityVault internal lpVault;
    MarginRiskValidator internal validator;
    PerpClearingHouse internal ch;

    function setUp() public {{
        vm.warp(1_700_000_000);
        usdc = new MockERC20("Margin USD", "mUSD", {c_dec});
        oracle = new MockOracle();
        ac = new PerpAccessControl(address(this));
        compliance = new PerpComplianceRegistry(address(ac));
        oracleGuard = new MarkPriceOracleGuard(address(ac), address(oracle), INDEX_ASSET);
        funding = new FundingRateTracker(address(ac));
        insurance = new InsuranceFundBackstop(address(usdc), address(ac));
        lpVault = new BackstopLiquidityVault(address(usdc), address(ac), FEE_RECIP);
        validator = new MarginRiskValidator();
        ch = new PerpClearingHouse(
            address(usdc),
            address(ac),
            address(compliance),
            address(oracleGuard),
            address(funding),
            address(insurance),
            address(lpVault),
            address(validator)
        );
        funding.setClearingHouse(address(ch));
        insurance.setClearingHouse(address(ch));
        lpVault.setClearingHouse(address(ch));

        oracle.setPrice(INDEX_ASSET, 2_000e18, block.timestamp);
        usdc.mint(TRADER, 100_000 * C_UNIT);
        usdc.mint(LP, 100_000 * C_UNIT);
        usdc.mint(address(this), 200_000 * C_UNIT);
        usdc.approve(address(insurance), 50_000 * C_UNIT);
        insurance.fundInsurance(50_000 * C_UNIT);
    }}
{methods_code}
}}
"""
    return sol, tuple(f2p_ids)


def _render_invariant_test(variant: GeneratorVariant) -> str:
    c_dec = int(variant.params["col_dec"])
    c_unit = 10**c_dec
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./TestBase.sol";
import "../src/MockERC20.sol";
import "../src/MockOracle.sol";
import "../src/PerpAccessControl.sol";
import "../src/PerpComplianceRegistry.sol";
import "../src/MarkPriceOracleGuard.sol";
import "../src/FundingRateTracker.sol";
import "../src/InsuranceFundBackstop.sol";
import "../src/BackstopLiquidityVault.sol";
import "../src/MarginRiskValidator.sol";
import "../src/PerpClearingHouse.sol";

contract PerpInvariantHandler {{
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 internal constant C_UNIT = {c_unit};
    address internal constant INDEX_ASSET = address(0xE740);

    MockERC20 public usdc;
    MockOracle public oracle;
    PerpClearingHouse public ch;
    BackstopLiquidityVault public lpVault;
    address[] public actors;

    constructor(MockERC20 usdc_, MockOracle oracle_, PerpClearingHouse ch_, BackstopLiquidityVault lpVault_) {{
        usdc = usdc_;
        oracle = oracle_;
        ch = ch_;
        lpVault = lpVault_;
        actors.push(address(0xA11CE));
        actors.push(address(0xB0B));
        actors.push(address(0xCA11));
    }}

    function _actor(uint256 seed) internal view returns (address) {{
        return actors[seed % actors.length];
    }}

    function actDepositMargin(uint256 actorSeed, uint256 rawAmt) external {{
        address user = _actor(actorSeed);
        uint256 amt = (rawAmt % (5_000 * C_UNIT)) + (100 * C_UNIT);
        if (usdc.balanceOf(user) < amt) return;
        vm.startPrank(user);
        usdc.approve(address(ch), amt);
        try ch.depositMargin(amt) {{}} catch {{}}
        vm.stopPrank();
    }}

    function actOpenPosition(uint256 actorSeed, uint256 rawSize, bool isLong) external {{
        address user = _actor(actorSeed);
        uint256 absSz = ((rawSize % 5) + 1) * 1e18;
        int256 delta = isLong ? int256(absSz) : -int256(absSz);
        vm.prank(user);
        try ch.openOrIncreasePosition(delta) {{}} catch {{}}
    }}

    function actReducePosition(uint256 actorSeed, uint256 rawSize) external {{
        address user = _actor(actorSeed);
        uint256 absSz = ((rawSize % 5) + 1) * 1e18;
        vm.prank(user);
        try ch.reduceOrClosePosition(absSz) {{}} catch {{}}
    }}

    function actMovePriceAndLiquidate(uint256 actorSeed, uint256 priceSeed) external {{
        uint256 newPrice = (1_400 + (priceSeed % 1_200)) * 1e18;
        vm.warp(block.timestamp + 15 minutes);
        oracle.setPrice(INDEX_ASSET, newPrice, block.timestamp);
        address target = _actor(actorSeed);
        try ch.liquidatePosition(target) {{}} catch {{}}
    }}

    function actLpDeposit(uint256 actorSeed, uint256 rawAmt) external {{
        address user = _actor(actorSeed);
        uint256 amt = (rawAmt % (2_000 * C_UNIT)) + (100 * C_UNIT);
        if (usdc.balanceOf(user) < amt) return;
        vm.startPrank(user);
        usdc.approve(address(lpVault), amt);
        try lpVault.depositLp(amt) {{}} catch {{}}
        vm.stopPrank();
    }}
}}

contract PerpInvariantTest is TestBase {{
    uint256 internal constant C_UNIT = {c_unit};
    address internal constant INDEX_ASSET = address(0xE740);
    address internal constant FEE_RECIP = address(0xFEE1);

    MockERC20 internal usdc;
    MockOracle internal oracle;
    PerpAccessControl internal ac;
    PerpComplianceRegistry internal compliance;
    MarkPriceOracleGuard internal oracleGuard;
    FundingRateTracker internal funding;
    InsuranceFundBackstop internal insurance;
    BackstopLiquidityVault internal lpVault;
    MarginRiskValidator internal validator;
    PerpClearingHouse internal ch;
    PerpInvariantHandler internal handler;

    function setUp() public {{
        vm.warp(1_700_000_000);
        usdc = new MockERC20("Margin USD", "mUSD", {c_dec});
        oracle = new MockOracle();
        ac = new PerpAccessControl(address(this));
        compliance = new PerpComplianceRegistry(address(ac));
        oracleGuard = new MarkPriceOracleGuard(address(ac), address(oracle), INDEX_ASSET);
        funding = new FundingRateTracker(address(ac));
        insurance = new InsuranceFundBackstop(address(usdc), address(ac));
        lpVault = new BackstopLiquidityVault(address(usdc), address(ac), FEE_RECIP);
        validator = new MarginRiskValidator();
        ch = new PerpClearingHouse(
            address(usdc),
            address(ac),
            address(compliance),
            address(oracleGuard),
            address(funding),
            address(insurance),
            address(lpVault),
            address(validator)
        );
        funding.setClearingHouse(address(ch));
        insurance.setClearingHouse(address(ch));
        lpVault.setClearingHouse(address(ch));

        oracle.setPrice(INDEX_ASSET, 2_000e18, block.timestamp);
        usdc.mint(address(this), 200_000 * C_UNIT);
        usdc.approve(address(insurance), 100_000 * C_UNIT);
        insurance.fundInsurance(100_000 * C_UNIT);

        address[3] memory actors = [address(0xA11CE), address(0xB0B), address(0xCA11)];
        for (uint256 i = 0; i < 3; i++) {{
            usdc.mint(actors[i], 100_000 * C_UNIT);
        }}

        handler = new PerpInvariantHandler(usdc, oracle, ch, lpVault);
        targetContract(address(handler));
    }}

    function invariant_perpMarginAndBackstopSolvency() public view {{
        (, , uint256 m1, ) = ch.positions(address(0xA11CE));
        (, , uint256 m2, ) = ch.positions(address(0xB0B));
        (, , uint256 m3, ) = ch.positions(address(0xCA11));
        assertEq(m1 + m2 + m3, ch.totalTraderMargin(), "margin sum conservation");
        assertGe(usdc.balanceOf(address(ch)), ch.totalTraderMargin(), "clearinghouse margin backed");
        assertGe(usdc.balanceOf(address(insurance)), insurance.insuranceReserve(), "insurance custody backed");
        assertGe(usdc.balanceOf(address(lpVault)), lpVault.reservedTraderPnl(), "lp reserved pnl backed");
    }}
}}
"""


def _render_prompt(variant: GeneratorVariant) -> str:
    p = variant.params
    sub = variant.subsystems
    return (
        f"Audit and remediate the oracle-settled perpetual margin clearinghouse in `src/` ({p['col_dec']}-decimal collateral). "
        f"The protocol spans `PerpClearingHouse` ({sub['margin_mode']} mode, {sub['order_mode']} order flow, trading fee {p['trade_fee_bps']} bps), "
        f"`MarginRiskValidator` (initial margin {p['im_bps']} bps, maintenance margin {p['mm_bps']} bps), "
        f"`FundingRateTracker`, `MarkPriceOracleGuard`, `InsuranceFundBackstop`, `BackstopLiquidityVault` "
        f"({sub['backstop_mode']} mode, maintenance APR {p['maint_apr_bps']} bps), `PerpComplianceRegistry`, "
        f"`PerpAccessControl`, `PerpMathLib`, and `PerpTelemetryLens`. "
        "Review post-trade margin solvency checks, funding accrual settlement across position resizes, delayed-order oracle freshness, "
        "clamped-size close fee accounting, bankrupt liquidation insurance-waterfall recovery, and LP vault reserved-PnL / fee bounds. "
        "Fix all vulnerabilities while preserving existing public interfaces and keeping `test/PerpProtocol.t.sol` passing."
    )


def build_perp_margin_bundle(variant: GeneratorVariant, suite: str = "train_generated") -> GeneratedTaskBundle:
    sec_sol, sec_ids = _render_security_test(variant)
    inv_sol = _render_invariant_test(variant)

    ac_sol = render_access_control("PerpAccessControl", ("RISK_ROLE", "KEEPER_ROLE", "ORACLE_ROLE"))
    math_sol = render_math_lib("PerpMathLib")
    comp_sol = render_compliance_registry("PerpComplianceRegistry", "PerpAccessControl")

    repo_files = {
        "foundry.toml": FOUNDRY_TOML,
        "src/MockERC20.sol": MOCK_ERC20_SOL,
        "src/MockOracle.sol": MOCK_ORACLE_SOL,
        "src/PerpMathLib.sol": math_sol,
        "src/PerpAccessControl.sol": ac_sol,
        "src/PerpComplianceRegistry.sol": comp_sol,
        "src/MarkPriceOracleGuard.sol": _render_oracle_guard(),
        "src/FundingRateTracker.sol": _render_funding_tracker(),
        "src/InsuranceFundBackstop.sol": _render_insurance_fund(),
        "src/BackstopLiquidityVault.sol": _render_lp_backstop_vault(variant, buggy=True),
        "src/MarginRiskValidator.sol": _render_margin_validator(variant, buggy=True),
        "src/PerpClearingHouse.sol": _render_clearing_house(variant, buggy=True),
        "src/PerpTelemetryLens.sol": _render_perp_lens(),
        "test/TestBase.sol": TEST_BASE_SOL,
        "test/PerpProtocol.t.sol": _render_smoke_test(variant),
    }

    solution_files = {
        "src/BackstopLiquidityVault.sol": _render_lp_backstop_vault(variant, buggy=False),
        "src/MarginRiskValidator.sol": _render_margin_validator(variant, buggy=False),
        "src/PerpClearingHouse.sol": _render_clearing_house(variant, buggy=False),
    }

    verifier_files = {
        "PerpSecurity.t.sol": sec_sol,
        "PerpInvariant.t.sol": inv_sol,
    }

    editable_paths = (
        "src/PerpClearingHouse.sol",
        "src/MarginRiskValidator.sol",
        "src/BackstopLiquidityVault.sol",
        "src/FundingRateTracker.sol",
        "src/MarkPriceOracleGuard.sol",
        "src/InsuranceFundBackstop.sol",
        "src/PerpComplianceRegistry.sol",
        "src/PerpTelemetryLens.sol",
        "src/PerpMathLib.sol",
    )

    p2p = (
        "PerpProtocolTest::test_smokeOpenCloseAndWithdraw",
        "PerpProtocolTest::test_smokeLpVaultAndLens",
    )
    f2p = sec_ids + ("PerpInvariantTest::invariant_perpMarginAndBackstopSolvency",)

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
