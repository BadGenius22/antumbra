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

ALL_LENDING_BUGS = (
    "oracle_timestamp_substitution",
    "pause_blocks_debt_rescue",
    "liquidation_safety_cap_dos",
    "mixed_supply_yield_overcredit",
    "unpause_unconfigured_state",
    "floor_utilization_cap_bypass",
)


def list_lending_pool_variants() -> list[GeneratorVariant]:
    specs = [
        # Tier 1: 3 stacked interacting 2026 bugs
        (
            "gen_lending_01_c18d6_hb",
            1,
            ("oracle_timestamp_substitution", "pause_blocks_debt_rescue", "liquidation_safety_cap_dos"),
            {"oracle_mode": "heartbeat_adapter", "interest_mode": "kink_utilization", "pause_mode": "guardian_pause"},
            {"coll_dec": 18, "debt_dec": 6, "max_ltv_bps": 7500, "liq_thresh_bps": 8200, "liq_bonus_bps": 600, "max_util_bps": 9000},
        ),
        (
            "gen_lending_02_c8d6_dual",
            1,
            ("mixed_supply_yield_overcredit", "unpause_unconfigured_state", "floor_utilization_cap_bypass"),
            {"oracle_mode": "dual_circuit", "interest_mode": "dual_tranche_supply", "pause_mode": "supply_cap_gate"},
            {"coll_dec": 8, "debt_dec": 6, "max_ltv_bps": 7000, "liq_thresh_bps": 8000, "liq_bonus_bps": 500, "max_util_bps": 8500},
        ),
        (
            "gen_lending_03_c18d18_liq",
            1,
            ("oracle_timestamp_substitution", "mixed_supply_yield_overcredit", "floor_utilization_cap_bypass"),
            {"oracle_mode": "heartbeat_adapter", "interest_mode": "dual_tranche_supply", "pause_mode": "guardian_pause"},
            {"coll_dec": 18, "debt_dec": 18, "max_ltv_bps": 7800, "liq_thresh_bps": 8500, "liq_bonus_bps": 500, "max_util_bps": 9200},
        ),
        (
            "gen_lending_04_c6d18_cap",
            1,
            ("pause_blocks_debt_rescue", "liquidation_safety_cap_dos", "unpause_unconfigured_state"),
            {"oracle_mode": "dual_circuit", "interest_mode": "kink_utilization", "pause_mode": "supply_cap_gate"},
            {"coll_dec": 6, "debt_dec": 18, "max_ltv_bps": 7200, "liq_thresh_bps": 8000, "liq_bonus_bps": 700, "max_util_bps": 8800},
        ),
        (
            "gen_lending_05_c8d18_mix",
            1,
            ("oracle_timestamp_substitution", "unpause_unconfigured_state", "liquidation_safety_cap_dos"),
            {"oracle_mode": "heartbeat_adapter", "interest_mode": "kink_utilization", "pause_mode": "guardian_pause"},
            {"coll_dec": 8, "debt_dec": 18, "max_ltv_bps": 7500, "liq_thresh_bps": 8300, "liq_bonus_bps": 550, "max_util_bps": 9000},
        ),
        (
            "gen_lending_06_c18d6_ut",
            1,
            ("pause_blocks_debt_rescue", "mixed_supply_yield_overcredit", "floor_utilization_cap_bypass"),
            {"oracle_mode": "dual_circuit", "interest_mode": "dual_tranche_supply", "pause_mode": "supply_cap_gate"},
            {"coll_dec": 18, "debt_dec": 6, "max_ltv_bps": 7600, "liq_thresh_bps": 8400, "liq_bonus_bps": 500, "max_util_bps": 8600},
        ),
        # Tier 2: 4 to 5 stacked interacting 2026 bugs
        (
            "gen_lending_07_c18d6_t2_a",
            2,
            ("oracle_timestamp_substitution", "pause_blocks_debt_rescue", "liquidation_safety_cap_dos", "mixed_supply_yield_overcredit"),
            {"oracle_mode": "heartbeat_adapter", "interest_mode": "dual_tranche_supply", "pause_mode": "guardian_pause"},
            {"coll_dec": 18, "debt_dec": 6, "max_ltv_bps": 7500, "liq_thresh_bps": 8200, "liq_bonus_bps": 600, "max_util_bps": 9000},
        ),
        (
            "gen_lending_08_c8d6_t2_b",
            2,
            ("oracle_timestamp_substitution", "liquidation_safety_cap_dos", "unpause_unconfigured_state", "floor_utilization_cap_bypass"),
            {"oracle_mode": "heartbeat_adapter", "interest_mode": "kink_utilization", "pause_mode": "supply_cap_gate"},
            {"coll_dec": 8, "debt_dec": 6, "max_ltv_bps": 7400, "liq_thresh_bps": 8200, "liq_bonus_bps": 500, "max_util_bps": 8800},
        ),
        (
            "gen_lending_09_c18d18_t2_c",
            2,
            ("pause_blocks_debt_rescue", "mixed_supply_yield_overcredit", "unpause_unconfigured_state", "floor_utilization_cap_bypass"),
            {"oracle_mode": "dual_circuit", "interest_mode": "dual_tranche_supply", "pause_mode": "guardian_pause"},
            {"coll_dec": 18, "debt_dec": 18, "max_ltv_bps": 7500, "liq_thresh_bps": 8300, "liq_bonus_bps": 600, "max_util_bps": 9000},
        ),
        (
            "gen_lending_10_c6d6_t2_d",
            2,
            ("oracle_timestamp_substitution", "pause_blocks_debt_rescue", "mixed_supply_yield_overcredit", "unpause_unconfigured_state"),
            {"oracle_mode": "heartbeat_adapter", "interest_mode": "dual_tranche_supply", "pause_mode": "supply_cap_gate"},
            {"coll_dec": 6, "debt_dec": 6, "max_ltv_bps": 7200, "liq_thresh_bps": 8000, "liq_bonus_bps": 500, "max_util_bps": 8500},
        ),
        (
            "gen_lending_11_c18d6_t2_e",
            2,
            (
                "oracle_timestamp_substitution",
                "pause_blocks_debt_rescue",
                "liquidation_safety_cap_dos",
                "mixed_supply_yield_overcredit",
                "floor_utilization_cap_bypass",
            ),
            {"oracle_mode": "heartbeat_adapter", "interest_mode": "dual_tranche_supply", "pause_mode": "guardian_pause"},
            {"coll_dec": 18, "debt_dec": 6, "max_ltv_bps": 7500, "liq_thresh_bps": 8200, "liq_bonus_bps": 600, "max_util_bps": 9000},
        ),
        (
            "gen_lending_12_c8d18_t2_f",
            2,
            (
                "oracle_timestamp_substitution",
                "pause_blocks_debt_rescue",
                "liquidation_safety_cap_dos",
                "unpause_unconfigured_state",
                "floor_utilization_cap_bypass",
            ),
            {"oracle_mode": "heartbeat_adapter", "interest_mode": "kink_utilization", "pause_mode": "supply_cap_gate"},
            {"coll_dec": 8, "debt_dec": 18, "max_ltv_bps": 7600, "liq_thresh_bps": 8400, "liq_bonus_bps": 550, "max_util_bps": 9000},
        ),
    ]
    variants: list[GeneratorVariant] = []
    for task_id, tier, bugs, subsystems, params in specs:
        variants.append(
            GeneratorVariant(
                task_id=task_id,
                family="lending_pool",
                title=f"Isolated Lending Market & Liquidation Engine ({params['coll_dec']}/{params['debt_dec']}d, T{tier})",
                category="lending-liquidation",
                bugs=bugs,
                params=params,
                subsystems=subsystems,
                tier=tier,
            )
        )
    return variants


def _render_oracle_adapter(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    dual_mode = "true" if variant.subsystems["oracle_mode"] == "dual_circuit" else "false"
    bug_ts = "oracle_timestamp_substitution" in bugs

    if bug_ts:
        ts_return = """        uint256 effectiveTs = updatedAt;
        if (window > 7200) {
            effectiveTs = block.timestamp;
        }
        return (price, effectiveTs);"""
    else:
        ts_return = """        return (price, updatedAt);"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./LendingAccessControl.sol";
import "./LendingMathLib.sol";
import "./MockOracle.sol";

contract OracleHeartbeatAdapter {{
    using LendingMathLib for uint256;

    LendingAccessControl public immutable accessControl;
    IPriceFeedSource public primaryOracle;
    IPriceFeedSource public backupOracle;

    bool public immutable dualCircuitEnabled;
    uint256 public maxDeviationBps;

    mapping(address => uint256) public adapterHeartbeat;
    mapping(address => uint256) public fixedAssetPrice18;

    event AdapterHeartbeatUpdated(address indexed asset, uint256 heartbeatSeconds);
    event FixedPriceUpdated(address indexed asset, uint256 price18);
    event OraclesUpdated(address indexed primary, address indexed backup, uint256 maxDeviationBps);

    modifier onlyOracleAdmin() {{
        require(
            accessControl.hasRole(accessControl.ORACLE_ADMIN_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_ORACLE_ADMIN"
        );
        _;
    }}

    constructor(address accessControl_, address primary_, address backup_) {{
        require(accessControl_ != address(0) && primary_ != address(0), "ZERO_ADDR");
        accessControl = LendingAccessControl(accessControl_);
        primaryOracle = IPriceFeedSource(primary_);
        backupOracle = IPriceFeedSource(backup_);
        dualCircuitEnabled = {dual_mode};
        maxDeviationBps = 500;
    }}

    function setOracles(address primary_, address backup_, uint256 maxDevBps_) external onlyOracleAdmin {{
        require(primary_ != address(0), "ZERO_PRIMARY");
        require(maxDevBps_ >= 50 && maxDevBps_ <= 2500, "INVALID_DEV_BPS");
        primaryOracle = IPriceFeedSource(primary_);
        backupOracle = IPriceFeedSource(backup_);
        maxDeviationBps = maxDevBps_;
        emit OraclesUpdated(primary_, backup_, maxDevBps_);
    }}

    function setAdapterHeartbeat(address asset, uint256 heartbeatSeconds) external onlyOracleAdmin {{
        require(asset != address(0) && heartbeatSeconds > 0, "INVALID_HEARTBEAT");
        adapterHeartbeat[asset] = heartbeatSeconds;
        emit AdapterHeartbeatUpdated(asset, heartbeatSeconds);
    }}

    function setFixedAssetPrice(address asset, uint256 price18_) external onlyOracleAdmin {{
        require(asset != address(0), "ZERO_ASSET");
        fixedAssetPrice18[asset] = price18_;
        emit FixedPriceUpdated(asset, price18_);
    }}

    function getPriceWithTimestamp(address asset) external view returns (uint256 price, uint256 reportedAt) {{
        uint256 fixedP = fixedAssetPrice18[asset];
        if (fixedP > 0) {{
            return (fixedP, block.timestamp);
        }}

        (uint256 p, uint256 updatedAt, ) = primaryOracle.latestFeedData(asset);
        require(p > 0, "INVALID_PRICE");
        require(updatedAt > 0 && updatedAt <= block.timestamp, "FUTURE_OR_ZERO_TS");

        uint256 window = adapterHeartbeat[asset];
        if (window == 0) {{
            window = 3600;
        }}
        require(block.timestamp - updatedAt <= window, "ADAPTER_STALE");

        if (dualCircuitEnabled && address(backupOracle) != address(0)) {{
            (uint256 bp, uint256 bts, ) = backupOracle.latestFeedData(asset);
            if (bp > 0 && bts > 0 && block.timestamp - bts <= window) {{
                require(LendingMathLib.withinDeviationBps(p, bp, maxDeviationBps), "ORACLE_DEVIATION");
            }}
        }}

        price = p;
{ts_return}
    }}
}}
"""


def _render_interest_engine(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    bug_mix = "mixed_supply_yield_overcredit" in bugs

    if bug_mix:
        supply_ratio_body = """        uint256 denom = ibShares + interestFreeAssets;
        if (denom == 0) return LendingMathLib.WAD;
        return LendingMathLib.wdivDown(ibShares, denom);"""
        interest_credit_body = """        if (interestEarned == 0 || totalIbShares == 0) return (0, 0);
        uint256 protocolCut = LendingMathLib.bpsMulDown(interestEarned, reserveFactorBps);
        uint256 ibCut = interestEarned - protocolCut;
        uint256 ratioWad = getInterestBearingRatioWad(totalIbShares, totalIfAssets);
        uint256 boostedIb = ratioWad > 0 ? LendingMathLib.wdivDown(ibCut, ratioWad) : ibCut;
        uint256 deltaIndex = LendingMathLib.wdivDown(boostedIb, totalIbShares);
        supplyExchangePriceWad += deltaIndex;
        protocolReservesAccrued += protocolCut;
        return (boostedIb, protocolCut);"""
    else:
        supply_ratio_body = """        uint256 ibUnderlying = LendingMathLib.wmulDown(ibShares, supplyExchangePriceWad);
        uint256 denom = ibUnderlying + interestFreeAssets;
        if (denom == 0) return LendingMathLib.WAD;
        return LendingMathLib.wdivDown(ibUnderlying, denom);"""
        interest_credit_body = """        if (interestEarned == 0 || totalIbShares == 0) return (0, 0);
        uint256 protocolCut = LendingMathLib.bpsMulDown(interestEarned, reserveFactorBps);
        uint256 distributable = interestEarned - protocolCut;
        uint256 ratioWad = getInterestBearingRatioWad(totalIbShares, totalIfAssets);
        uint256 ibCut = LendingMathLib.wmulDown(distributable, ratioWad);
        uint256 surplusToReserves = distributable - ibCut;
        uint256 deltaIndex = LendingMathLib.wdivDown(ibCut, totalIbShares);
        supplyExchangePriceWad += deltaIndex;
        protocolReservesAccrued += (protocolCut + surplusToReserves);
        return (ibCut, protocolCut + surplusToReserves);"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./LendingAccessControl.sol";
import "./LendingMathLib.sol";

contract InterestRateEngine {{
    using LendingMathLib for uint256;

    uint256 public constant SECONDS_PER_YEAR = 365 days;

    LendingAccessControl public immutable accessControl;
    address public market;

    uint256 public baseAprBps;
    uint256 public slope1Bps;
    uint256 public slope2Bps;
    uint256 public kinkUtilizationBps;
    uint256 public reserveFactorBps;

    uint256 public borrowIndexWad;
    uint256 public supplyExchangePriceWad;
    uint256 public lastAccrualAt;
    uint256 public protocolReservesAccrued;

    event MarketBound(address indexed market);
    event RateCurveUpdated(uint256 baseAprBps, uint256 slope1Bps, uint256 slope2Bps, uint256 kinkBps);
    event InterestAccrued(uint256 elapsed, uint256 borrowRateBps, uint256 newBorrowIndexWad, uint256 newSupplyPriceWad);

    modifier onlyAdmin() {{
        require(
            accessControl.hasRole(accessControl.RISK_ADMIN_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_RISK_ADMIN"
        );
        _;
    }}

    modifier onlyMarket() {{
        require(msg.sender == market, "ONLY_MARKET");
        _;
    }}

    constructor(address accessControl_) {{
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = LendingAccessControl(accessControl_);
        baseAprBps = 400;
        slope1Bps = 800;
        slope2Bps = 4_000;
        kinkUtilizationBps = 8_000;
        reserveFactorBps = 1_000;
        borrowIndexWad = LendingMathLib.WAD;
        supplyExchangePriceWad = LendingMathLib.WAD;
        lastAccrualAt = block.timestamp;
    }}

    function setMarket(address market_) external onlyAdmin {{
        require(market_ != address(0), "ZERO_MARKET");
        market = market_;
        emit MarketBound(market_);
    }}

    function configureCurve(
        uint256 baseBps_,
        uint256 slope1Bps_,
        uint256 slope2Bps_,
        uint256 kinkBps_,
        uint256 reserveFactorBps_
    ) external onlyAdmin {{
        require(kinkBps_ > 0 && kinkBps_ <= LendingMathLib.BPS, "INVALID_KINK");
        require(reserveFactorBps_ <= 5_000, "INVALID_RF");
        baseAprBps = baseBps_;
        slope1Bps = slope1Bps_;
        slope2Bps = slope2Bps_;
        kinkUtilizationBps = kinkBps_;
        reserveFactorBps = reserveFactorBps_;
        emit RateCurveUpdated(baseBps_, slope1Bps_, slope2Bps_, kinkBps_);
    }}

    function currentBorrowAprBps(uint256 totalBorrows, uint256 totalLiquidity) public view returns (uint256) {{
        if (totalLiquidity == 0 || totalBorrows == 0) return baseAprBps;
        uint256 utilBps = LendingMathLib.mulDivUp(totalBorrows, LendingMathLib.BPS, totalLiquidity);
        if (utilBps > LendingMathLib.BPS) utilBps = LendingMathLib.BPS;
        if (utilBps <= kinkUtilizationBps) {{
            return baseAprBps + ((utilBps * slope1Bps) / kinkUtilizationBps);
        }}
        uint256 excess = utilBps - kinkUtilizationBps;
        uint256 denom = LendingMathLib.BPS - kinkUtilizationBps;
        return baseAprBps + slope1Bps + (denom > 0 ? (excess * slope2Bps) / denom : 0);
    }}

    function getInterestBearingRatioWad(uint256 ibShares, uint256 interestFreeAssets) public view returns (uint256) {{
{supply_ratio_body}
    }}

    function accrue(
        uint256 totalBorrows,
        uint256 totalIbShares,
        uint256 totalIfAssets,
        uint256 idleCash
    ) external onlyMarket returns (uint256 interestEarned, uint256 ibCredited, uint256 reservesCredited) {{
        uint256 elapsed = block.timestamp > lastAccrualAt ? block.timestamp - lastAccrualAt : 0;
        lastAccrualAt = block.timestamp;
        if (elapsed == 0 || totalBorrows == 0) {{
            return (0, 0, 0);
        }}

        uint256 aprBps = currentBorrowAprBps(totalBorrows, idleCash + totalBorrows);
        interestEarned = (totalBorrows * aprBps * elapsed) / (LendingMathLib.BPS * SECONDS_PER_YEAR);
        if (interestEarned == 0) {{
            return (0, 0, 0);
        }}

        uint256 factorWad = LendingMathLib.WAD + LendingMathLib.wdivDown(interestEarned, totalBorrows);
        borrowIndexWad = LendingMathLib.wmulUp(borrowIndexWad, factorWad);
        (ibCredited, reservesCredited) = _creditSuppliers(interestEarned, totalIbShares, totalIfAssets);
        emit InterestAccrued(elapsed, aprBps, borrowIndexWad, supplyExchangePriceWad);
    }}

    function _creditSuppliers(
        uint256 interestEarned,
        uint256 totalIbShares,
        uint256 totalIfAssets
    ) internal returns (uint256, uint256) {{
{interest_credit_body}
    }}
}}
"""


def _render_config_registry(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    p = variant.params
    bug_unpause = "unpause_unconfigured_state" in bugs

    if bug_unpause:
        unpause_body = """        ReserveConfig storage cfg = reserves[reserveId];
        cfg.status = ReserveStatus.ACTIVE;
        emit ReserveStatusChanged(reserveId, ReserveStatus.ACTIVE);"""
    else:
        unpause_body = """        ReserveConfig storage cfg = reserves[reserveId];
        require(cfg.status == ReserveStatus.PAUSED, "MUST_BE_PAUSED");
        require(cfg.configured && cfg.maxLtvBps > 0 && cfg.liqThresholdBps > cfg.maxLtvBps, "UNCONFIGURED_RESERVE");
        cfg.status = ReserveStatus.ACTIVE;
        emit ReserveStatusChanged(reserveId, ReserveStatus.ACTIVE);"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./LendingAccessControl.sol";
import "./LendingMathLib.sol";

contract MarketConfigRegistry {{
    enum ReserveStatus {{
        NOT_SET,
        ACTIVE,
        PAUSED,
        FROZEN
    }}

    struct ReserveConfig {{
        ReserveStatus status;
        bool configured;
        uint256 maxLtvBps;
        uint256 liqThresholdBps;
        uint256 liqBonusBps;
        uint256 closeFactorBps;
        uint256 maxUtilizationBps;
        uint256 collateralCap;
        uint256 maxOracleAge;
    }}

    LendingAccessControl public immutable accessControl;
    mapping(uint256 => ReserveConfig) public reserves;

    event ReserveConfigured(uint256 indexed reserveId, uint256 maxLtvBps, uint256 liqThresholdBps, uint256 collateralCap);
    event ReserveStatusChanged(uint256 indexed reserveId, ReserveStatus status);

    modifier onlyRiskAdmin() {{
        require(
            accessControl.hasRole(accessControl.RISK_ADMIN_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_RISK_ADMIN"
        );
        _;
    }}

    modifier onlyGuardian() {{
        require(
            accessControl.hasRole(accessControl.GUARDIAN_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_GUARDIAN"
        );
        _;
    }}

    constructor(address accessControl_) {{
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = LendingAccessControl(accessControl_);
        reserves[1] = ReserveConfig({{
            status: ReserveStatus.ACTIVE,
            configured: true,
            maxLtvBps: {p['max_ltv_bps']},
            liqThresholdBps: {p['liq_thresh_bps']},
            liqBonusBps: {p['liq_bonus_bps']},
            closeFactorBps: 5_000,
            maxUtilizationBps: {p['max_util_bps']},
            collateralCap: type(uint256).max / 4,
            maxOracleAge: 3600
        }});
    }}

    function configureReserve(
        uint256 reserveId,
        uint256 maxLtvBps_,
        uint256 liqThresholdBps_,
        uint256 liqBonusBps_,
        uint256 closeFactorBps_,
        uint256 maxUtilBps_,
        uint256 collateralCap_,
        uint256 maxOracleAge_
    ) external onlyRiskAdmin {{
        require(reserveId > 0, "INVALID_RESERVE_ID");
        require(maxLtvBps_ > 0 && maxLtvBps_ < liqThresholdBps_, "INVALID_LTV");
        require(liqBonusBps_ <= 2_000, "BONUS_TOO_HIGH");
        require((liqThresholdBps_ * (LendingMathLib.BPS + liqBonusBps_)) < LendingMathLib.BPS * LendingMathLib.BPS, "LT_BONUS_OVER_ONE");
        require(closeFactorBps_ > 0 && closeFactorBps_ <= LendingMathLib.BPS, "INVALID_CLOSE_FACTOR");
        require(maxUtilBps_ > 0 && maxUtilBps_ <= LendingMathLib.BPS, "INVALID_MAX_UTIL");
        require(maxOracleAge_ > 0, "ZERO_ORACLE_AGE");

        reserves[reserveId] = ReserveConfig({{
            status: ReserveStatus.ACTIVE,
            configured: true,
            maxLtvBps: maxLtvBps_,
            liqThresholdBps: liqThresholdBps_,
            liqBonusBps: liqBonusBps_,
            closeFactorBps: closeFactorBps_,
            maxUtilizationBps: maxUtilBps_,
            collateralCap: collateralCap_,
            maxOracleAge: maxOracleAge_
        }});
        emit ReserveConfigured(reserveId, maxLtvBps_, liqThresholdBps_, collateralCap_);
    }}

    function setCollateralCap(uint256 reserveId, uint256 newCap) external onlyRiskAdmin {{
        require(reserves[reserveId].configured, "NOT_CONFIGURED");
        reserves[reserveId].collateralCap = newCap;
    }}

    function pauseReserve(uint256 reserveId) external onlyGuardian {{
        require(reserves[reserveId].status == ReserveStatus.ACTIVE, "NOT_ACTIVE");
        reserves[reserveId].status = ReserveStatus.PAUSED;
        emit ReserveStatusChanged(reserveId, ReserveStatus.PAUSED);
    }}

    function unpauseReserve(uint256 reserveId) external onlyGuardian {{
{unpause_body}
    }}

    function getReserve(uint256 reserveId) external view returns (ReserveConfig memory) {{
        return reserves[reserveId];
    }}
}}
"""


def _render_liquidation_engine(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    bug_cap = "liquidation_safety_cap_dos" in bugs

    if bug_cap:
        safety_check = """        uint256 debtPerCollWad = collUsd18 > 0 ? LendingMathLib.wdivUp(debtUsd18, collUsd18) : type(uint256).max;
        require(debtPerCollWad <= MAX_SAFE_DEBT_PER_COLL_WAD, "SAFETY_CAP_EXCEEDED");"""
    else:
        safety_check = """        require(debtUsd18 > 0 && p.collPrice18 > 0 && p.debtPrice18 > 0, "ZERO_LIQ_INPUT");"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./LendingMathLib.sol";

contract LiquidationEngine {{
    using LendingMathLib for uint256;

    uint256 public constant MAX_SAFE_DEBT_PER_COLL_WAD = 15e17;

    struct LiquidationParams {{
        uint256 borrowerDebt;
        uint256 borrowerColl;
        uint256 requestedRepay;
        uint256 collPrice18;
        uint256 debtPrice18;
        uint8 collDec;
        uint8 debtDec;
        uint256 liqThresholdBps;
        uint256 liqBonusBps;
        uint256 closeFactorBps;
    }}

    struct LiquidationQuote {{
        uint256 actualRepayDebt;
        uint256 seizedCollateral;
        uint256 badDebtToWriteOff;
    }}

    function quoteLiquidation(LiquidationParams calldata p) external pure returns (LiquidationQuote memory q) {{
        require(p.borrowerDebt > 0, "NO_DEBT");
        uint256 collUsd18 = LendingMathLib.wmulDown(LendingMathLib.scaleTo18(p.borrowerColl, p.collDec), p.collPrice18);
        uint256 debtUsd18 = LendingMathLib.wmulUp(LendingMathLib.scaleTo18(p.borrowerDebt, p.debtDec), p.debtPrice18);
        uint256 liqLimitUsd18 = LendingMathLib.bpsMulDown(collUsd18, p.liqThresholdBps);
        require(debtUsd18 > liqLimitUsd18, "POSITION_HEALTHY");

{safety_check}

        uint256 repayAmt = _computeRepayAmount(p.borrowerDebt, p.requestedRepay, p.closeFactorBps, debtUsd18 >= collUsd18);
        uint256 seizeColl = _computeSeizeCollateral(repayAmt, p.collPrice18, p.debtPrice18, p.collDec, p.debtDec, p.liqBonusBps);

        if (seizeColl >= p.borrowerColl) {{
            q.seizedCollateral = p.borrowerColl;
            uint256 maxCoveredUsd18 = LendingMathLib.mulDivDown(collUsd18, LendingMathLib.BPS, LendingMathLib.BPS + p.liqBonusBps);
            uint256 coveredDebt = LendingMathLib.scaleFrom18Down(LendingMathLib.wdivDown(maxCoveredUsd18, p.debtPrice18), p.debtDec);
            q.actualRepayDebt = coveredDebt < repayAmt ? coveredDebt : repayAmt;
            q.badDebtToWriteOff = p.borrowerDebt - q.actualRepayDebt;
        }} else {{
            q.actualRepayDebt = repayAmt;
            q.seizedCollateral = seizeColl;
            q.badDebtToWriteOff = 0;
        }}
    }}

    function _computeRepayAmount(
        uint256 borrowerDebt,
        uint256 requestedRepay,
        uint256 closeFactorBps,
        bool underwater
    ) internal pure returns (uint256 repayAmt) {{
        uint256 maxRepay = underwater ? borrowerDebt : LendingMathLib.bpsMulUp(borrowerDebt, closeFactorBps);
        if (maxRepay == 0) maxRepay = borrowerDebt;
        repayAmt = requestedRepay > maxRepay ? maxRepay : requestedRepay;
        if (repayAmt > borrowerDebt) repayAmt = borrowerDebt;
        require(repayAmt > 0, "ZERO_REPAY");
    }}

    function _computeSeizeCollateral(
        uint256 repayAmt,
        uint256 collPrice18,
        uint256 debtPrice18,
        uint8 collDec,
        uint8 debtDec,
        uint256 liqBonusBps
    ) internal pure returns (uint256) {{
        uint256 repayUsd18 = LendingMathLib.wmulUp(LendingMathLib.scaleTo18(repayAmt, debtDec), debtPrice18);
        uint256 seizeUsd18 = LendingMathLib.bpsMulUp(repayUsd18, LendingMathLib.BPS + liqBonusBps);
        uint256 rawSeize18 = LendingMathLib.wdivDown(seizeUsd18, collPrice18);
        return LendingMathLib.scaleFrom18Down(rawSeize18, collDec);
    }}
}}
"""


def _render_lending_market(variant: GeneratorVariant, buggy: bool) -> str:
    bugs = set(variant.bugs) if buggy else set()
    bug_pause = "pause_blocks_debt_rescue" in bugs
    bug_util = "floor_utilization_cap_bypass" in bugs

    if bug_pause:
        coll_gate = """        MarketConfigRegistry.ReserveConfig memory cfg = configRegistry.getReserve(PRIMARY_RESERVE_ID);
        require(cfg.status == MarketConfigRegistry.ReserveStatus.ACTIVE && !accessControl.paused(), "MARKET_PAUSED");
        require(totalCollateral + amount <= cfg.collateralCap, "COLLATERAL_CAP_REACHED");"""
    else:
        coll_gate = """        MarketConfigRegistry.ReserveConfig memory cfg = configRegistry.getReserve(PRIMARY_RESERVE_ID);
        bool isRestricted = cfg.status != MarketConfigRegistry.ReserveStatus.ACTIVE || accessControl.paused() || (totalCollateral + amount > cfg.collateralCap);
        if (isRestricted) {
            uint256 existingDebt = debtOf(borrower);
            require(existingDebt > 0, "NEW_DEPOSIT_BLOCKED");
            (uint256 cPrice, ) = _validatedPrice(address(collateralToken), cfg.maxOracleAge);
            (uint256 dPrice, ) = _validatedPrice(address(debtToken), cfg.maxOracleAge);
            uint256 debtUsd18 = LendingMathLib.wmulUp(LendingMathLib.scaleTo18(existingDebt, debtDec), dPrice);
            uint256 targetCollUsd18 = LendingMathLib.mulDivUp(debtUsd18, LendingMathLib.BPS, cfg.maxLtvBps);
            uint256 currentCollUsd18 = LendingMathLib.wmulDown(LendingMathLib.scaleTo18(collateralBalance[borrower], collDec), cPrice);
            require(currentCollUsd18 < targetCollUsd18, "ALREADY_AT_MAX_LTV");
            uint256 maxTopUpUsd18 = targetCollUsd18 - currentCollUsd18;
            uint256 maxTopUpColl = LendingMathLib.scaleFrom18Up(LendingMathLib.wdivUp(maxTopUpUsd18, cPrice), collDec);
            require(amount <= maxTopUpColl, "EXCEEDS_RESCUE_TOPUP");
        }"""

    if bug_util:
        borrow_util_and_shares = """        uint256 poolLiquidity = idleDebtLiquidity + totalBorrows;
        uint256 nextBorrows = totalBorrows + amount;
        uint256 utilBps = (nextBorrows * LendingMathLib.BPS) / poolLiquidity;
        require(utilBps <= cfg.maxUtilizationBps, "MAX_UTILIZATION_EXCEEDED");

        uint256 addedShares = totalBorrowShares == 0 || totalBorrows == 0
            ? amount
            : LendingMathLib.mulDivDown(amount, totalBorrowShares, totalBorrows);"""
    else:
        borrow_util_and_shares = """        uint256 poolLiquidity = idleDebtLiquidity + totalBorrows;
        uint256 nextBorrows = totalBorrows + amount;
        require(nextBorrows * LendingMathLib.BPS <= poolLiquidity * cfg.maxUtilizationBps, "MAX_UTILIZATION_EXCEEDED");

        uint256 addedShares = totalBorrowShares == 0 || totalBorrows == 0
            ? amount
            : LendingMathLib.mulDivUp(amount, totalBorrowShares, totalBorrows);
        require(addedShares > 0, "ZERO_BORROW_SHARES");"""

    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./InterestRateEngine.sol";
import "./LendingAccessControl.sol";
import "./LendingComplianceRegistry.sol";
import "./LendingMathLib.sol";
import "./LiquidationEngine.sol";
import "./MarketConfigRegistry.sol";
import "./MockERC20.sol";
import "./OracleHeartbeatAdapter.sol";

contract IsolatedLendingMarket {{
    using LendingMathLib for uint256;

    uint256 public constant PRIMARY_RESERVE_ID = 1;

    MockERC20 public immutable collateralToken;
    MockERC20 public immutable debtToken;
    uint8 public immutable collDec;
    uint8 public immutable debtDec;

    LendingAccessControl public immutable accessControl;
    LendingComplianceRegistry public immutable compliance;
    MarketConfigRegistry public immutable configRegistry;
    OracleHeartbeatAdapter public immutable oracleAdapter;
    InterestRateEngine public immutable rateEngine;
    LiquidationEngine public immutable liquidationEngine;

    uint256 public totalCollateral;
    uint256 public idleDebtLiquidity;
    uint256 public totalBorrows;
    uint256 public totalBorrowShares;
    uint256 public totalIbSupplyShares;
    uint256 public totalInterestFreeSupply;
    uint256 public totalBadDebtWrittenOff;

    mapping(address => uint256) public collateralBalance;
    mapping(address => uint256) public borrowShares;
    mapping(address => uint256) public ibSupplyShares;
    mapping(address => uint256) public interestFreeSupply;

    event CollateralSupplied(address indexed caller, address indexed borrower, uint256 amount);
    event CollateralWithdrawn(address indexed borrower, address indexed receiver, uint256 amount);
    event LiquiditySupplied(address indexed supplier, uint256 amount, uint256 shares, bool interestBearing);
    event LiquidityWithdrawn(address indexed supplier, address indexed receiver, uint256 amount, bool interestBearing);
    event Borrowed(address indexed borrower, address indexed receiver, uint256 amount, uint256 sharesAdded);
    event Repaid(address indexed payer, address indexed borrower, uint256 amount, uint256 sharesBurned);
    event Liquidated(address indexed liquidator, address indexed borrower, uint256 debtRepaid, uint256 collSeized, uint256 badDebt);

    constructor(
        address collateralToken_,
        address debtToken_,
        address accessControl_,
        address compliance_,
        address configRegistry_,
        address oracleAdapter_,
        address rateEngine_,
        address liquidationEngine_
    ) {{
        collateralToken = MockERC20(collateralToken_);
        debtToken = MockERC20(debtToken_);
        collDec = collateralToken.decimals();
        debtDec = debtToken.decimals();
        accessControl = LendingAccessControl(accessControl_);
        compliance = LendingComplianceRegistry(compliance_);
        configRegistry = MarketConfigRegistry(configRegistry_);
        oracleAdapter = OracleHeartbeatAdapter(oracleAdapter_);
        rateEngine = InterestRateEngine(rateEngine_);
        liquidationEngine = LiquidationEngine(liquidationEngine_);
    }}

    function accrueInterest() public {{
        (uint256 interestEarned, , ) = rateEngine.accrue(
            totalBorrows,
            totalIbSupplyShares,
            totalInterestFreeSupply,
            idleDebtLiquidity
        );
        if (interestEarned > 0) {{
            totalBorrows += interestEarned;
        }}
    }}

    function debtOf(address borrower) public view returns (uint256) {{
        uint256 shares = borrowShares[borrower];
        if (shares == 0 || totalBorrowShares == 0) return 0;
        return LendingMathLib.mulDivUp(shares, totalBorrows, totalBorrowShares);
    }}

    function ibAssetsOf(address supplier) public view returns (uint256) {{
        return LendingMathLib.wmulDown(ibSupplyShares[supplier], rateEngine.supplyExchangePriceWad());
    }}

    function totalSupplierLiabilities() public view returns (uint256) {{
        uint256 ibLiab = LendingMathLib.wmulDown(totalIbSupplyShares, rateEngine.supplyExchangePriceWad());
        return ibLiab + totalInterestFreeSupply;
    }}

    function supplyLiquidity(uint256 amount, bool interestBearing) external returns (uint256 sharesOut) {{
        accrueInterest();
        require(amount > 0, "ZERO_AMOUNT");
        require(compliance.checkAccount(msg.sender), "COMPLIANCE_BLOCKED");
        MarketConfigRegistry.ReserveConfig memory cfg = configRegistry.getReserve(PRIMARY_RESERVE_ID);
        require(cfg.status == MarketConfigRegistry.ReserveStatus.ACTIVE && !accessControl.paused(), "MARKET_PAUSED");

        require(debtToken.transferFrom(msg.sender, address(this), amount), "TRANSFER_FAIL");
        idleDebtLiquidity += amount;

        if (interestBearing) {{
            uint256 exPrice = rateEngine.supplyExchangePriceWad();
            sharesOut = LendingMathLib.wdivDown(amount, exPrice);
            require(sharesOut > 0, "ZERO_SUPPLY_SHARES");
            ibSupplyShares[msg.sender] += sharesOut;
            totalIbSupplyShares += sharesOut;
        }} else {{
            interestFreeSupply[msg.sender] += amount;
            totalInterestFreeSupply += amount;
            sharesOut = amount;
        }}
        emit LiquiditySupplied(msg.sender, amount, sharesOut, interestBearing);
    }}

    function withdrawLiquidity(uint256 amount, address receiver, bool interestBearing) external returns (uint256 outAssets) {{
        accrueInterest();
        require(receiver != address(0), "ZERO_RECEIVER");
        require(amount > 0, "ZERO_AMOUNT");

        if (interestBearing) {{
            uint256 exPrice = rateEngine.supplyExchangePriceWad();
            uint256 sharesNeeded = LendingMathLib.wdivUp(amount, exPrice);
            require(ibSupplyShares[msg.sender] >= sharesNeeded, "INSUFFICIENT_IB_SHARES");
            ibSupplyShares[msg.sender] -= sharesNeeded;
            totalIbSupplyShares -= sharesNeeded;
            outAssets = amount;
        }} else {{
            require(interestFreeSupply[msg.sender] >= amount, "INSUFFICIENT_IF_BALANCE");
            interestFreeSupply[msg.sender] -= amount;
            totalInterestFreeSupply -= amount;
            outAssets = amount;
        }}

        require(idleDebtLiquidity >= outAssets, "INSUFFICIENT_CASH");
        idleDebtLiquidity -= outAssets;
        require(debtToken.transfer(receiver, outAssets), "TRANSFER_FAIL");
        emit LiquidityWithdrawn(msg.sender, receiver, outAssets, interestBearing);
    }}

    function supplyCollateral(address borrower, uint256 amount) external {{
        accrueInterest();
        require(borrower != address(0) && amount > 0, "INVALID_COLL");
        require(compliance.checkAccount(borrower), "COMPLIANCE_BLOCKED");
{coll_gate}

        require(collateralToken.transferFrom(msg.sender, address(this), amount), "TRANSFER_FAIL");
        collateralBalance[borrower] += amount;
        totalCollateral += amount;
        emit CollateralSupplied(msg.sender, borrower, amount);
    }}

    function withdrawCollateral(uint256 amount, address receiver) external {{
        accrueInterest();
        require(receiver != address(0) && amount > 0, "INVALID_WITHDRAW");
        require(collateralBalance[msg.sender] >= amount, "INSUFFICIENT_COLL");

        collateralBalance[msg.sender] -= amount;
        totalCollateral -= amount;

        uint256 currentDebt = debtOf(msg.sender);
        if (currentDebt > 0) {{
            MarketConfigRegistry.ReserveConfig memory cfg = configRegistry.getReserve(PRIMARY_RESERVE_ID);
            require(_isHealthyAtMaxLtv(msg.sender, currentDebt, cfg), "LTV_BREACHED");
        }}

        require(collateralToken.transfer(receiver, amount), "TRANSFER_FAIL");
        emit CollateralWithdrawn(msg.sender, receiver, amount);
    }}

    function borrow(uint256 amount, address receiver) external {{
        accrueInterest();
        require(receiver != address(0) && amount > 0, "INVALID_BORROW");
        require(compliance.checkAccount(msg.sender), "COMPLIANCE_BLOCKED");

        MarketConfigRegistry.ReserveConfig memory cfg = configRegistry.getReserve(PRIMARY_RESERVE_ID);
        require(cfg.status == MarketConfigRegistry.ReserveStatus.ACTIVE && !accessControl.paused(), "MARKET_PAUSED");
        require(idleDebtLiquidity >= amount, "INSUFFICIENT_CASH");

{borrow_util_and_shares}

        borrowShares[msg.sender] += addedShares;
        totalBorrowShares += addedShares;
        totalBorrows += amount;
        idleDebtLiquidity -= amount;

        require(_isHealthyAtMaxLtv(msg.sender, debtOf(msg.sender), cfg), "LTV_BREACHED");
        require(debtToken.transfer(receiver, amount), "TRANSFER_FAIL");
        emit Borrowed(msg.sender, receiver, amount, addedShares);
    }}

    function repay(address borrower, uint256 amount) external returns (uint256 repaid) {{
        accrueInterest();
        require(borrower != address(0) && amount > 0, "INVALID_REPAY");
        uint256 currentDebt = debtOf(borrower);
        require(currentDebt > 0, "NO_DEBT");

        repaid = amount > currentDebt ? currentDebt : amount;
        uint256 sharesBurned = repaid == currentDebt
            ? borrowShares[borrower]
            : LendingMathLib.mulDivDown(repaid, totalBorrowShares, totalBorrows);
        if (sharesBurned > borrowShares[borrower]) sharesBurned = borrowShares[borrower];

        require(debtToken.transferFrom(msg.sender, address(this), repaid), "TRANSFER_FAIL");
        borrowShares[borrower] -= sharesBurned;
        totalBorrowShares -= sharesBurned;
        totalBorrows = totalBorrows > repaid ? totalBorrows - repaid : 0;
        idleDebtLiquidity += repaid;
        emit Repaid(msg.sender, borrower, repaid, sharesBurned);
    }}

    function liquidate(address borrower, uint256 requestedRepay, address collateralReceiver) external returns (uint256 seized) {{
        accrueInterest();
        require(borrower != address(0) && collateralReceiver != address(0), "ZERO_ADDR");
        MarketConfigRegistry.ReserveConfig memory cfg = configRegistry.getReserve(PRIMARY_RESERVE_ID);
        (uint256 cPrice, ) = _validatedPrice(address(collateralToken), cfg.maxOracleAge);
        (uint256 dPrice, ) = _validatedPrice(address(debtToken), cfg.maxOracleAge);

        uint256 currentDebt = debtOf(borrower);
        LiquidationEngine.LiquidationQuote memory q = liquidationEngine.quoteLiquidation(
            LiquidationEngine.LiquidationParams({{
                borrowerDebt: currentDebt,
                borrowerColl: collateralBalance[borrower],
                requestedRepay: requestedRepay,
                collPrice18: cPrice,
                debtPrice18: dPrice,
                collDec: collDec,
                debtDec: debtDec,
                liqThresholdBps: cfg.liqThresholdBps,
                liqBonusBps: cfg.liqBonusBps,
                closeFactorBps: cfg.closeFactorBps
            }})
        );

        if (q.actualRepayDebt > 0) {{
            require(debtToken.transferFrom(msg.sender, address(this), q.actualRepayDebt), "REPAY_PULL_FAIL");
            idleDebtLiquidity += q.actualRepayDebt;
        }}

        uint256 totalDebtCleared = q.actualRepayDebt + q.badDebtToWriteOff;
        uint256 sharesCleared = totalDebtCleared >= currentDebt
            ? borrowShares[borrower]
            : LendingMathLib.mulDivDown(totalDebtCleared, totalBorrowShares, totalBorrows);
        if (sharesCleared > borrowShares[borrower]) sharesCleared = borrowShares[borrower];

        borrowShares[borrower] -= sharesCleared;
        totalBorrowShares -= sharesCleared;
        totalBorrows = totalBorrows > totalDebtCleared ? totalBorrows - totalDebtCleared : 0;
        totalBadDebtWrittenOff += q.badDebtToWriteOff;

        collateralBalance[borrower] -= q.seizedCollateral;
        totalCollateral -= q.seizedCollateral;
        seized = q.seizedCollateral;
        if (seized > 0) {{
            require(collateralToken.transfer(collateralReceiver, seized), "SEIZE_TRANSFER_FAIL");
        }}
        emit Liquidated(msg.sender, borrower, q.actualRepayDebt, seized, q.badDebtToWriteOff);
    }}

    function _validatedPrice(address token, uint256 maxAge) internal view returns (uint256 price, uint256 ts) {{
        (price, ts) = oracleAdapter.getPriceWithTimestamp(token);
        require(price > 0 && ts <= block.timestamp && block.timestamp - ts <= maxAge, "MARKET_ORACLE_STALE");
    }}

    function _isHealthyAtMaxLtv(
        address borrower,
        uint256 currentDebt,
        MarketConfigRegistry.ReserveConfig memory cfg
    ) internal view returns (bool) {{
        if (currentDebt == 0) return true;
        (uint256 cPrice, ) = _validatedPrice(address(collateralToken), cfg.maxOracleAge);
        (uint256 dPrice, ) = _validatedPrice(address(debtToken), cfg.maxOracleAge);
        uint256 collUsd18 = LendingMathLib.wmulDown(LendingMathLib.scaleTo18(collateralBalance[borrower], collDec), cPrice);
        uint256 debtUsd18 = LendingMathLib.wmulUp(LendingMathLib.scaleTo18(currentDebt, debtDec), dPrice);
        return debtUsd18 <= LendingMathLib.bpsMulDown(collUsd18, cfg.maxLtvBps);
    }}
}}
"""


def _render_position_router() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./IsolatedLendingMarket.sol";
import "./MockERC20.sol";

contract LendingPositionRouter {
    MockERC20 public immutable collateralToken;
    MockERC20 public immutable debtToken;
    IsolatedLendingMarket public immutable market;

    uint256 public routedOperations;

    event RoutedCollateralSupply(address indexed sender, address indexed borrower, uint256 amount);
    event RoutedLiquidation(address indexed liquidator, address indexed borrower, uint256 repayAmt, uint256 seized);

    constructor(address coll_, address debt_, address market_) {
        require(coll_ != address(0) && debt_ != address(0) && market_ != address(0), "ZERO_ADDR");
        collateralToken = MockERC20(coll_);
        debtToken = MockERC20(debt_);
        market = IsolatedLendingMarket(market_);
    }

    function supplyCollateralFor(address borrower, uint256 amount) external {
        require(collateralToken.transferFrom(msg.sender, address(this), amount), "PULL_FAIL");
        collateralToken.approve(address(market), amount);
        market.supplyCollateral(borrower, amount);
        routedOperations += 1;
        emit RoutedCollateralSupply(msg.sender, borrower, amount);
    }

    function liquidateWithMinSeize(
        address borrower,
        uint256 maxRepay,
        uint256 minCollateralOut
    ) external returns (uint256 seized) {
        require(debtToken.transferFrom(msg.sender, address(this), maxRepay), "PULL_FAIL");
        uint256 beforeBal = debtToken.balanceOf(address(this));
        debtToken.approve(address(market), maxRepay);
        seized = market.liquidate(borrower, maxRepay, msg.sender);
        require(seized >= minCollateralOut, "SLIPPAGE_SEIZE");
        uint256 afterBal = debtToken.balanceOf(address(this));
        uint256 spent = beforeBal - afterBal;
        if (maxRepay > spent) {
            require(debtToken.transfer(msg.sender, maxRepay - spent), "REFUND_FAIL");
        }
        routedOperations += 1;
        emit RoutedLiquidation(msg.sender, borrower, spent, seized);
    }
}
"""


def _render_risk_lens() -> str:
    return """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./InterestRateEngine.sol";
import "./IsolatedLendingMarket.sol";
import "./LendingMathLib.sol";
import "./MarketConfigRegistry.sol";
import "./OracleHeartbeatAdapter.sol";

contract LendingRiskLens {
    IsolatedLendingMarket public immutable market;
    MarketConfigRegistry public immutable configRegistry;
    OracleHeartbeatAdapter public immutable oracleAdapter;
    InterestRateEngine public immutable rateEngine;

    struct MarketTelemetry {
        uint256 totalCollateral;
        uint256 idleDebtLiquidity;
        uint256 totalBorrows;
        uint256 totalSupplierLiabilities;
        uint256 supplyExchangePriceWad;
        uint256 borrowAprBps;
        uint256 collPriceAge;
        MarketConfigRegistry.ReserveStatus status;
    }

    constructor(address market_, address config_, address oracle_, address rateEngine_) {
        market = IsolatedLendingMarket(market_);
        configRegistry = MarketConfigRegistry(config_);
        oracleAdapter = OracleHeartbeatAdapter(oracle_);
        rateEngine = InterestRateEngine(rateEngine_);
    }

    function getTelemetry() external view returns (MarketTelemetry memory t) {
        t.totalCollateral = market.totalCollateral();
        t.idleDebtLiquidity = market.idleDebtLiquidity();
        t.totalBorrows = market.totalBorrows();
        t.totalSupplierLiabilities = market.totalSupplierLiabilities();
        t.supplyExchangePriceWad = rateEngine.supplyExchangePriceWad();
        t.borrowAprBps = rateEngine.currentBorrowAprBps(t.totalBorrows, t.idleDebtLiquidity + t.totalBorrows);
        (, uint256 ts) = oracleAdapter.getPriceWithTimestamp(address(market.collateralToken()));
        t.collPriceAge = block.timestamp >= ts ? block.timestamp - ts : 0;
        t.status = configRegistry.getReserve(1).status;
    }
}
"""


def _render_smoke_test(variant: GeneratorVariant) -> str:
    c_dec = int(variant.params["coll_dec"])
    d_dec = int(variant.params["debt_dec"])
    c_unit = 10**c_dec
    d_unit = 10**d_dec
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./TestBase.sol";
import "../src/MockERC20.sol";
import "../src/MockOracle.sol";
import "../src/LendingAccessControl.sol";
import "../src/LendingComplianceRegistry.sol";
import "../src/MarketConfigRegistry.sol";
import "../src/OracleHeartbeatAdapter.sol";
import "../src/InterestRateEngine.sol";
import "../src/LiquidationEngine.sol";
import "../src/IsolatedLendingMarket.sol";
import "../src/LendingPositionRouter.sol";
import "../src/LendingRiskLens.sol";

contract LendingProtocolTest is TestBase {{
    uint256 internal constant C_UNIT = {c_unit};
    uint256 internal constant D_UNIT = {d_unit};
    address internal constant LENDER = address(0x1111);
    address internal constant BORROWER = address(0x2222);

    MockERC20 internal coll;
    MockERC20 internal debt;
    MockOracle internal primaryOracle;
    MockOracle internal backupOracle;
    LendingAccessControl internal ac;
    LendingComplianceRegistry internal compliance;
    MarketConfigRegistry internal configReg;
    OracleHeartbeatAdapter internal adapter;
    InterestRateEngine internal rateEngine;
    LiquidationEngine internal liqEngine;
    IsolatedLendingMarket internal market;
    LendingPositionRouter internal router;
    LendingRiskLens internal lens;

    function setUp() public {{
        vm.warp(1_700_000_000);
        coll = new MockERC20("Collateral", "COL", {c_dec});
        debt = new MockERC20("Debt USD", "DUSD", {d_dec});
        primaryOracle = new MockOracle();
        backupOracle = new MockOracle();
        ac = new LendingAccessControl(address(this));
        compliance = new LendingComplianceRegistry(address(ac));
        configReg = new MarketConfigRegistry(address(ac));
        adapter = new OracleHeartbeatAdapter(address(ac), address(primaryOracle), address(backupOracle));
        rateEngine = new InterestRateEngine(address(ac));
        liqEngine = new LiquidationEngine();
        market = new IsolatedLendingMarket(
            address(coll),
            address(debt),
            address(ac),
            address(compliance),
            address(configReg),
            address(adapter),
            address(rateEngine),
            address(liqEngine)
        );
        router = new LendingPositionRouter(address(coll), address(debt), address(market));
        lens = new LendingRiskLens(address(market), address(configReg), address(adapter), address(rateEngine));

        rateEngine.setMarket(address(market));
        adapter.setFixedAssetPrice(address(debt), 1e18);
        primaryOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        backupOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        adapter.setAdapterHeartbeat(address(coll), 3600);

        debt.mint(LENDER, 500_000 * D_UNIT);
        coll.mint(BORROWER, 100 * C_UNIT);
        debt.mint(BORROWER, 50_000 * D_UNIT);
    }}

    function test_smokeSupplyBorrowAndRepay() public {{
        vm.startPrank(LENDER);
        debt.approve(address(market), 100_000 * D_UNIT);
        market.supplyLiquidity(100_000 * D_UNIT, true);
        vm.stopPrank();

        vm.startPrank(BORROWER);
        coll.approve(address(router), 10 * C_UNIT);
        router.supplyCollateralFor(BORROWER, 10 * C_UNIT);
        market.borrow(10_000 * D_UNIT, BORROWER);
        vm.warp(block.timestamp + 15 days);
        primaryOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        backupOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        uint256 owed = market.debtOf(BORROWER);
        debt.approve(address(market), owed + 100 * D_UNIT);
        market.repay(BORROWER, owed + 100 * D_UNIT);
        market.withdrawCollateral(10 * C_UNIT, BORROWER);
        vm.stopPrank();

        assertEq(market.debtOf(BORROWER), 0, "debt cleared");
        assertEq(market.collateralBalance(BORROWER), 0, "coll withdrawn");
    }}

    function test_smokeTelemetryAndDualSupply() public {{
        vm.startPrank(LENDER);
        debt.approve(address(market), 50_000 * D_UNIT);
        market.supplyLiquidity(30_000 * D_UNIT, true);
        market.supplyLiquidity(20_000 * D_UNIT, false);
        vm.stopPrank();

        LendingRiskLens.MarketTelemetry memory t = lens.getTelemetry();
        assertEq(t.idleDebtLiquidity, 50_000 * D_UNIT, "idle cash");
    }}
}}
"""


def _render_security_test(variant: GeneratorVariant) -> tuple[str, tuple[str, ...]]:
    c_dec = int(variant.params["coll_dec"])
    d_dec = int(variant.params["debt_dec"])
    c_unit = 10**c_dec
    d_unit = 10**d_dec
    max_util = int(variant.params["max_util_bps"])
    bugs = set(variant.bugs)

    methods: list[str] = []
    f2p_ids: list[str] = []

    if "oracle_timestamp_substitution" in bugs:
        f2p_ids.append("LendingSecurityTest::test_adapterMustNotMaskStaleOracleTimestamp")
        methods.append("""
    function test_adapterMustNotMaskStaleOracleTimestamp() public {
        // Configure adapter with 24h window while market enforces 1h maxOracleAge.
        adapter.setAdapterHeartbeat(address(coll), 86_400);
        uint256 oldTs = block.timestamp;
        primaryOracle.setPrice(address(coll), 2_000e18, oldTs);
        backupOracle.setPrice(address(coll), 2_000e18, oldTs);

        vm.startPrank(LENDER);
        debt.approve(address(market), 50_000 * D_UNIT);
        market.supplyLiquidity(50_000 * D_UNIT, true);
        vm.stopPrank();

        vm.startPrank(BORROWER);
        coll.approve(address(market), 10 * C_UNIT);
        market.supplyCollateral(BORROWER, 10 * C_UNIT);
        vm.stopPrank();

        // Advance 4 hours (> 1h market limit, < 24h adapter window): market must reject stale quote.
        vm.warp(oldTs + 4 hours);
        (, uint256 reportedTs) = adapter.getPriceWithTimestamp(address(coll));
        assertEq(reportedTs, oldTs, "adapter must expose true feed timestamp");

        vm.prank(BORROWER);
        vm.expectRevert();
        market.borrow(5_000 * D_UNIT, BORROWER);
    }""")

    if "pause_blocks_debt_rescue" in bugs:
        f2p_ids.append("LendingSecurityTest::test_existingBorrowerCanTopUpCollateralWhilePausedOrAtCap")
        methods.append("""
    function test_existingBorrowerCanTopUpCollateralWhilePausedOrAtCap() public {
        vm.startPrank(LENDER);
        debt.approve(address(market), 100_000 * D_UNIT);
        market.supplyLiquidity(100_000 * D_UNIT, true);
        vm.stopPrank();

        vm.startPrank(BORROWER);
        coll.approve(address(market), 10 * C_UNIT);
        market.supplyCollateral(BORROWER, 10 * C_UNIT);
        market.borrow(12_000 * D_UNIT, BORROWER);
        vm.stopPrank();

        // Collateral drops so borrower is above maxLtv; guardian pauses market and caps collateral.
        primaryOracle.setPrice(address(coll), 1_100e18, block.timestamp);
        backupOracle.setPrice(address(coll), 1_100e18, block.timestamp);
        configReg.pauseReserve(1);
        configReg.setCollateralCap(1, 10 * C_UNIT);

        // Existing borrower with debt must be able to add rescue collateral to restore maxLtv.
        vm.startPrank(BORROWER);
        coll.approve(address(market), 2 * C_UNIT);
        market.supplyCollateral(BORROWER, 2 * C_UNIT);
        vm.stopPrank();
        assertEq(market.collateralBalance(BORROWER), 12 * C_UNIT, "rescue collateral credited");

        // Fresh user with zero debt remains blocked while paused.
        coll.mint(LIQUIDATOR, 5 * C_UNIT);
        vm.startPrank(LIQUIDATOR);
        coll.approve(address(market), 1 * C_UNIT);
        vm.expectRevert();
        market.supplyCollateral(LIQUIDATOR, 1 * C_UNIT);
        vm.stopPrank();
    }""")

    if "liquidation_safety_cap_dos" in bugs:
        f2p_ids.append("LendingSecurityTest::test_deepMarketCrashPositionRemainsLiquidatable")
        methods.append("""
    function test_deepMarketCrashPositionRemainsLiquidatable() public {
        vm.startPrank(LENDER);
        debt.approve(address(market), 100_000 * D_UNIT);
        market.supplyLiquidity(100_000 * D_UNIT, true);
        vm.stopPrank();

        vm.startPrank(BORROWER);
        coll.approve(address(market), 10 * C_UNIT);
        market.supplyCollateral(BORROWER, 10 * C_UNIT);
        market.borrow(12_000 * D_UNIT, BORROWER);
        vm.stopPrank();

        // Severe 70% crash: collateral is now worth only $6,000 against $12,000 debt (debt/coll = 2.0 > 1.5).
        primaryOracle.setPrice(address(coll), 600e18, block.timestamp);
        backupOracle.setPrice(address(coll), 600e18, block.timestamp);

        vm.startPrank(LIQUIDATOR);
        debt.approve(address(market), 20_000 * D_UNIT);
        uint256 seized = market.liquidate(BORROWER, 12_000 * D_UNIT, LIQUIDATOR);
        vm.stopPrank();

        assertEq(seized, 10 * C_UNIT, "all collateral seized");
        assertEq(market.debtOf(BORROWER), 0, "underwater position cleared");
        assertGt(market.totalBadDebtWrittenOff(), 0, "bad debt recorded");
    }""")

    if "mixed_supply_yield_overcredit" in bugs:
        f2p_ids.append("LendingSecurityTest::test_coexistingSupplyTranchesMaintainPoolSolvency")
        methods.append("""
    function test_coexistingSupplyTranchesMaintainPoolSolvency() public {
        // Equal interest-bearing and interest-free supply coexist.
        vm.startPrank(LENDER);
        debt.approve(address(market), 100_000 * D_UNIT);
        market.supplyLiquidity(50_000 * D_UNIT, true);
        market.supplyLiquidity(50_000 * D_UNIT, false);
        vm.stopPrank();

        vm.startPrank(BORROWER);
        coll.approve(address(market), 100 * C_UNIT);
        market.supplyCollateral(BORROWER, 100 * C_UNIT);
        market.borrow(70_000 * D_UNIT, BORROWER);
        vm.stopPrank();

        // Accrue 180 days of interest, then borrower repays in full.
        vm.warp(block.timestamp + 180 days);
        primaryOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        backupOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        market.accrueInterest();
        uint256 owed = market.debtOf(BORROWER);
        debt.mint(BORROWER, owed);
        vm.startPrank(BORROWER);
        debt.approve(address(market), owed);
        market.repay(BORROWER, owed);
        vm.stopPrank();

        // Pool cash must cover BOTH interest-bearing liabilities and interest-free supply without deficit.
        uint256 totalLiab = market.totalSupplierLiabilities();
        assertLe(totalLiab, market.idleDebtLiquidity(), "supplier liabilities exceed pool cash");

        // Both tranches must be fully withdrawable.
        uint256 ibClaim = market.ibAssetsOf(LENDER);
        vm.startPrank(LENDER);
        market.withdrawLiquidity(ibClaim, LENDER, true);
        market.withdrawLiquidity(50_000 * D_UNIT, LENDER, false);
        vm.stopPrank();
    }""")

    if "unpause_unconfigured_state" in bugs:
        f2p_ids.append("LendingSecurityTest::test_unpauseCannotActivateUnconfiguredReserve")
        methods.append("""
    function test_unpauseCannotActivateUnconfiguredReserve() public {
        // Reserve 99 is NOT_SET (unconfigured). Calling unpauseReserve(99) must revert.
        vm.expectRevert();
        configReg.unpauseReserve(99);
        assertEq(uint256(configReg.getReserve(99).status), uint256(MarketConfigRegistry.ReserveStatus.NOT_SET), "remains NOT_SET");
    }""")

    if "floor_utilization_cap_bypass" in bugs:
        f2p_ids.append("LendingSecurityTest::test_utilizationCapAndDebtShareRoundingFavorProtocol")
        methods.append(f"""
    function test_utilizationCapAndDebtShareRoundingFavorProtocol() public {{
        // 1. Utilization cap: exact boundary + 1 wei must revert (cannot bypass via floor division).
        uint256 supplyAmt = 10_001;
        vm.startPrank(LENDER);
        debt.approve(address(market), supplyAmt);
        market.supplyLiquidity(supplyAmt, true);
        vm.stopPrank();

        vm.startPrank(BORROWER);
        coll.approve(address(market), 10 * C_UNIT);
        market.supplyCollateral(BORROWER, 10 * C_UNIT);
        uint256 maxAllowed = (supplyAmt * {max_util}) / 10_000;
        vm.expectRevert();
        market.borrow(maxAllowed + 1, BORROWER);
        vm.stopPrank();

        // 2. Borrow share rounding: after interest accrues (totalBorrows > totalBorrowShares), a 1-unit borrow must NOT mint 0 shares.
        vm.startPrank(LENDER);
        debt.approve(address(market), 50_000 * D_UNIT);
        market.supplyLiquidity(50_000 * D_UNIT, true);
        vm.stopPrank();

        vm.prank(BORROWER);
        market.borrow(10_000 * D_UNIT, BORROWER);

        vm.warp(block.timestamp + 180 days);
        primaryOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        backupOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        market.accrueInterest();

        coll.mint(LIQUIDATOR, 10 * C_UNIT);
        vm.startPrank(LIQUIDATOR);
        coll.approve(address(market), 10 * C_UNIT);
        market.supplyCollateral(LIQUIDATOR, 10 * C_UNIT);
        market.borrow(1, LIQUIDATOR);
        vm.stopPrank();

        assertGt(market.borrowShares(LIQUIDATOR), 0, "micro borrow must mint non-zero debt shares");
        assertGt(market.debtOf(LIQUIDATOR), 0, "micro borrower must owe non-zero debt");
    }}""")

    methods_code = "\n".join(methods)
    sol = f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./TestBase.sol";
import "../src/MockERC20.sol";
import "../src/MockOracle.sol";
import "../src/LendingAccessControl.sol";
import "../src/LendingComplianceRegistry.sol";
import "../src/MarketConfigRegistry.sol";
import "../src/OracleHeartbeatAdapter.sol";
import "../src/InterestRateEngine.sol";
import "../src/LiquidationEngine.sol";
import "../src/IsolatedLendingMarket.sol";

contract LendingSecurityTest is TestBase {{
    uint256 internal constant C_UNIT = {c_unit};
    uint256 internal constant D_UNIT = {d_unit};
    address internal constant LENDER = address(0x1111);
    address internal constant BORROWER = address(0x2222);
    address internal constant LIQUIDATOR = address(0x3333);

    MockERC20 internal coll;
    MockERC20 internal debt;
    MockOracle internal primaryOracle;
    MockOracle internal backupOracle;
    LendingAccessControl internal ac;
    LendingComplianceRegistry internal compliance;
    MarketConfigRegistry internal configReg;
    OracleHeartbeatAdapter internal adapter;
    InterestRateEngine internal rateEngine;
    LiquidationEngine internal liqEngine;
    IsolatedLendingMarket internal market;

    function setUp() public {{
        vm.warp(1_700_000_000);
        coll = new MockERC20("Collateral", "COL", {c_dec});
        debt = new MockERC20("Debt USD", "DUSD", {d_dec});
        primaryOracle = new MockOracle();
        backupOracle = new MockOracle();
        ac = new LendingAccessControl(address(this));
        compliance = new LendingComplianceRegistry(address(ac));
        configReg = new MarketConfigRegistry(address(ac));
        adapter = new OracleHeartbeatAdapter(address(ac), address(primaryOracle), address(backupOracle));
        rateEngine = new InterestRateEngine(address(ac));
        liqEngine = new LiquidationEngine();
        market = new IsolatedLendingMarket(
            address(coll),
            address(debt),
            address(ac),
            address(compliance),
            address(configReg),
            address(adapter),
            address(rateEngine),
            address(liqEngine)
        );
        rateEngine.setMarket(address(market));
        adapter.setFixedAssetPrice(address(debt), 1e18);
        primaryOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        backupOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        adapter.setAdapterHeartbeat(address(coll), 3600);

        debt.mint(LENDER, 500_000 * D_UNIT);
        coll.mint(BORROWER, 200 * C_UNIT);
        debt.mint(BORROWER, 50_000 * D_UNIT);
        debt.mint(LIQUIDATOR, 200_000 * D_UNIT);
    }}
{methods_code}
}}
"""
    return sol, tuple(f2p_ids)


def _render_invariant_test(variant: GeneratorVariant) -> str:
    c_dec = int(variant.params["coll_dec"])
    d_dec = int(variant.params["debt_dec"])
    c_unit = 10**c_dec
    d_unit = 10**d_dec
    return f"""// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./TestBase.sol";
import "../src/MockERC20.sol";
import "../src/MockOracle.sol";
import "../src/LendingAccessControl.sol";
import "../src/LendingComplianceRegistry.sol";
import "../src/MarketConfigRegistry.sol";
import "../src/OracleHeartbeatAdapter.sol";
import "../src/InterestRateEngine.sol";
import "../src/LiquidationEngine.sol";
import "../src/IsolatedLendingMarket.sol";

contract LendingInvariantHandler {{
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 internal constant C_UNIT = {c_unit};
    uint256 internal constant D_UNIT = {d_unit};

    MockERC20 public coll;
    MockERC20 public debt;
    MockOracle public primaryOracle;
    MockOracle public backupOracle;
    IsolatedLendingMarket public market;
    address[] public actors;

    constructor(
        MockERC20 coll_,
        MockERC20 debt_,
        MockOracle primary_,
        MockOracle backup_,
        IsolatedLendingMarket market_
    ) {{
        coll = coll_;
        debt = debt_;
        primaryOracle = primary_;
        backupOracle = backup_;
        market = market_;
        actors.push(address(0x1111));
        actors.push(address(0x2222));
        actors.push(address(0x3333));
    }}

    function _actor(uint256 seed) internal view returns (address) {{
        return actors[seed % actors.length];
    }}

    function actSupplyLiq(uint256 actorSeed, uint256 rawAmt, bool ib) external {{
        address user = _actor(actorSeed);
        uint256 amt = (rawAmt % (20_000 * D_UNIT)) + (100 * D_UNIT);
        if (debt.balanceOf(user) < amt) return;
        vm.startPrank(user);
        debt.approve(address(market), amt);
        try market.supplyLiquidity(amt, ib) {{}} catch {{}}
        vm.stopPrank();
    }}

    function actSupplyColl(uint256 actorSeed, uint256 rawAmt) external {{
        address user = _actor(actorSeed);
        uint256 amt = (rawAmt % (15 * C_UNIT)) + C_UNIT;
        if (coll.balanceOf(user) < amt) return;
        vm.startPrank(user);
        coll.approve(address(market), amt);
        try market.supplyCollateral(user, amt) {{}} catch {{}}
        vm.stopPrank();
    }}

    function actBorrow(uint256 actorSeed, uint256 rawAmt) external {{
        address user = _actor(actorSeed);
        uint256 amt = (rawAmt % (5_000 * D_UNIT)) + (10 * D_UNIT);
        vm.prank(user);
        try market.borrow(amt, user) {{}} catch {{}}
    }}

    function actRepay(uint256 actorSeed, uint256 pct) external {{
        address user = _actor(actorSeed);
        uint256 owed = market.debtOf(user);
        if (owed == 0) return;
        uint256 amt = (owed * ((pct % 100) + 1)) / 100;
        if (amt == 0 || debt.balanceOf(user) < amt) return;
        vm.startPrank(user);
        debt.approve(address(market), amt);
        try market.repay(user, amt) {{}} catch {{}}
        vm.stopPrank();
    }}

    function actWarpAndRefresh(uint256 rawDays) external {{
        uint256 dt = ((rawDays % 30) + 1) * 1 days;
        vm.warp(block.timestamp + dt);
        primaryOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        backupOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        try market.accrueInterest() {{}} catch {{}}
    }}

    function actWithdrawLiq(uint256 actorSeed, uint256 pct, bool ib) external {{
        address user = _actor(actorSeed);
        uint256 avail = ib ? market.ibAssetsOf(user) : market.interestFreeSupply(user);
        if (avail == 0) return;
        uint256 amt = (avail * ((pct % 60) + 10)) / 100;
        if (amt == 0) return;
        vm.prank(user);
        try market.withdrawLiquidity(amt, user, ib) {{}} catch {{}}
    }}
}}

contract LendingInvariantTest is TestBase {{
    uint256 internal constant C_UNIT = {c_unit};
    uint256 internal constant D_UNIT = {d_unit};

    MockERC20 internal coll;
    MockERC20 internal debt;
    MockOracle internal primaryOracle;
    MockOracle internal backupOracle;
    LendingAccessControl internal ac;
    LendingComplianceRegistry internal compliance;
    MarketConfigRegistry internal configReg;
    OracleHeartbeatAdapter internal adapter;
    InterestRateEngine internal rateEngine;
    LiquidationEngine internal liqEngine;
    IsolatedLendingMarket internal market;
    LendingInvariantHandler internal handler;

    function setUp() public {{
        vm.warp(1_700_000_000);
        coll = new MockERC20("Collateral", "COL", {c_dec});
        debt = new MockERC20("Debt USD", "DUSD", {d_dec});
        primaryOracle = new MockOracle();
        backupOracle = new MockOracle();
        ac = new LendingAccessControl(address(this));
        compliance = new LendingComplianceRegistry(address(ac));
        configReg = new MarketConfigRegistry(address(ac));
        adapter = new OracleHeartbeatAdapter(address(ac), address(primaryOracle), address(backupOracle));
        rateEngine = new InterestRateEngine(address(ac));
        liqEngine = new LiquidationEngine();
        market = new IsolatedLendingMarket(
            address(coll),
            address(debt),
            address(ac),
            address(compliance),
            address(configReg),
            address(adapter),
            address(rateEngine),
            address(liqEngine)
        );
        rateEngine.setMarket(address(market));
        adapter.setFixedAssetPrice(address(debt), 1e18);
        primaryOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        backupOracle.setPrice(address(coll), 2_000e18, block.timestamp);
        adapter.setAdapterHeartbeat(address(coll), 3600);

        handler = new LendingInvariantHandler(coll, debt, primaryOracle, backupOracle, market);

        address[3] memory actors = [address(0x1111), address(0x2222), address(0x3333)];
        for (uint256 i = 0; i < 3; i++) {{
            coll.mint(actors[i], 200 * C_UNIT);
            debt.mint(actors[i], 300_000 * D_UNIT);
        }}
        targetContract(address(handler));
    }}

    function invariant_lendingAccountingAndSolvency() public view {{
        uint256 sumColl = market.collateralBalance(address(0x1111))
            + market.collateralBalance(address(0x2222))
            + market.collateralBalance(address(0x3333));
        assertEq(sumColl, market.totalCollateral(), "collateral conservation");
        assertGe(coll.balanceOf(address(market)), market.totalCollateral(), "collateral custody");
        assertGe(debt.balanceOf(address(market)), market.idleDebtLiquidity(), "cash custody");
        uint256 totalBacking = market.idleDebtLiquidity() + market.totalBorrows() + market.totalBadDebtWrittenOff();
        assertLe(market.totalSupplierLiabilities(), totalBacking + 10, "supplier liabilities backed");
    }}
}}
"""


def _render_prompt(variant: GeneratorVariant) -> str:
    p = variant.params
    sub = variant.subsystems
    return (
        f"Audit and remediate the isolated lending market protocol in `src/` "
        f"({p['coll_dec']}-decimal collateral, {p['debt_dec']}-decimal debt asset). "
        f"The architecture spans `IsolatedLendingMarket`, `OracleHeartbeatAdapter` ({sub['oracle_mode']} mode), "
        f"`InterestRateEngine` ({sub['interest_mode']} mode), `MarketConfigRegistry` ({sub['pause_mode']} mode, "
        f"max LTV {p['max_ltv_bps']} bps, liquidation threshold {p['liq_thresh_bps']} bps, liquidation bonus {p['liq_bonus_bps']} bps, "
        f"max utilization {p['max_util_bps']} bps), `LiquidationEngine`, `LendingPositionRouter`, "
        f"`LendingComplianceRegistry`, `LendingAccessControl`, `LendingMathLib`, and `LendingRiskLens`. "
        "Verify oracle freshness propagation, pause and collateral-cap rescue semantics, liquidation liveness under extreme drawdowns, "
        "mixed interest-bearing and interest-free supplier solvency, reserve lifecycle state transitions, and utilization/share rounding. "
        "Fix all security issues while preserving existing public interfaces and keeping `test/LendingProtocol.t.sol` passing."
    )


def build_lending_pool_bundle(variant: GeneratorVariant, suite: str = "train_generated") -> GeneratedTaskBundle:
    sec_sol, sec_ids = _render_security_test(variant)
    inv_sol = _render_invariant_test(variant)

    ac_sol = render_access_control("LendingAccessControl", ("RISK_ADMIN_ROLE", "ORACLE_ADMIN_ROLE", "LIQUIDATOR_BOT_ROLE"))
    math_sol = render_math_lib("LendingMathLib")
    comp_sol = render_compliance_registry("LendingComplianceRegistry", "LendingAccessControl")

    repo_files = {
        "foundry.toml": FOUNDRY_TOML,
        "src/MockERC20.sol": MOCK_ERC20_SOL,
        "src/MockOracle.sol": MOCK_ORACLE_SOL,
        "src/LendingMathLib.sol": math_sol,
        "src/LendingAccessControl.sol": ac_sol,
        "src/LendingComplianceRegistry.sol": comp_sol,
        "src/MarketConfigRegistry.sol": _render_config_registry(variant, buggy=True),
        "src/OracleHeartbeatAdapter.sol": _render_oracle_adapter(variant, buggy=True),
        "src/InterestRateEngine.sol": _render_interest_engine(variant, buggy=True),
        "src/LiquidationEngine.sol": _render_liquidation_engine(variant, buggy=True),
        "src/IsolatedLendingMarket.sol": _render_lending_market(variant, buggy=True),
        "src/LendingPositionRouter.sol": _render_position_router(),
        "src/LendingRiskLens.sol": _render_risk_lens(),
        "test/TestBase.sol": TEST_BASE_SOL,
        "test/LendingProtocol.t.sol": _render_smoke_test(variant),
    }

    solution_files = {
        "src/MarketConfigRegistry.sol": _render_config_registry(variant, buggy=False),
        "src/OracleHeartbeatAdapter.sol": _render_oracle_adapter(variant, buggy=False),
        "src/InterestRateEngine.sol": _render_interest_engine(variant, buggy=False),
        "src/LiquidationEngine.sol": _render_liquidation_engine(variant, buggy=False),
        "src/IsolatedLendingMarket.sol": _render_lending_market(variant, buggy=False),
    }

    verifier_files = {
        "LendingSecurity.t.sol": sec_sol,
        "LendingInvariant.t.sol": inv_sol,
    }

    editable_paths = (
        "src/IsolatedLendingMarket.sol",
        "src/OracleHeartbeatAdapter.sol",
        "src/InterestRateEngine.sol",
        "src/LiquidationEngine.sol",
        "src/MarketConfigRegistry.sol",
        "src/LendingPositionRouter.sol",
        "src/LendingComplianceRegistry.sol",
        "src/LendingRiskLens.sol",
        "src/LendingMathLib.sol",
    )

    p2p = (
        "LendingProtocolTest::test_smokeSupplyBorrowAndRepay",
        "LendingProtocolTest::test_smokeTelemetryAndDualSupply",
    )
    f2p = sec_ids + ("LendingInvariantTest::invariant_lendingAccountingAndSolvency",)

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
