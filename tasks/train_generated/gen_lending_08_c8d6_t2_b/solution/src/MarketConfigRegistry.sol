// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./LendingAccessControl.sol";
import "./LendingMathLib.sol";

contract MarketConfigRegistry {
    enum ReserveStatus {
        NOT_SET,
        ACTIVE,
        PAUSED,
        FROZEN
    }

    struct ReserveConfig {
        ReserveStatus status;
        bool configured;
        uint256 maxLtvBps;
        uint256 liqThresholdBps;
        uint256 liqBonusBps;
        uint256 closeFactorBps;
        uint256 maxUtilizationBps;
        uint256 collateralCap;
        uint256 maxOracleAge;
    }

    LendingAccessControl public immutable accessControl;
    mapping(uint256 => ReserveConfig) public reserves;

    event ReserveConfigured(uint256 indexed reserveId, uint256 maxLtvBps, uint256 liqThresholdBps, uint256 collateralCap);
    event ReserveStatusChanged(uint256 indexed reserveId, ReserveStatus status);

    modifier onlyRiskAdmin() {
        require(
            accessControl.hasRole(accessControl.RISK_ADMIN_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_RISK_ADMIN"
        );
        _;
    }

    modifier onlyGuardian() {
        require(
            accessControl.hasRole(accessControl.GUARDIAN_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_GUARDIAN"
        );
        _;
    }

    constructor(address accessControl_) {
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = LendingAccessControl(accessControl_);
        reserves[1] = ReserveConfig({
            status: ReserveStatus.ACTIVE,
            configured: true,
            maxLtvBps: 7400,
            liqThresholdBps: 8200,
            liqBonusBps: 500,
            closeFactorBps: 5_000,
            maxUtilizationBps: 8800,
            collateralCap: type(uint256).max / 4,
            maxOracleAge: 3600
        });
    }

    function configureReserve(
        uint256 reserveId,
        uint256 maxLtvBps_,
        uint256 liqThresholdBps_,
        uint256 liqBonusBps_,
        uint256 closeFactorBps_,
        uint256 maxUtilBps_,
        uint256 collateralCap_,
        uint256 maxOracleAge_
    ) external onlyRiskAdmin {
        require(reserveId > 0, "INVALID_RESERVE_ID");
        require(maxLtvBps_ > 0 && maxLtvBps_ < liqThresholdBps_, "INVALID_LTV");
        require(liqBonusBps_ <= 2_000, "BONUS_TOO_HIGH");
        require((liqThresholdBps_ * (LendingMathLib.BPS + liqBonusBps_)) < LendingMathLib.BPS * LendingMathLib.BPS, "LT_BONUS_OVER_ONE");
        require(closeFactorBps_ > 0 && closeFactorBps_ <= LendingMathLib.BPS, "INVALID_CLOSE_FACTOR");
        require(maxUtilBps_ > 0 && maxUtilBps_ <= LendingMathLib.BPS, "INVALID_MAX_UTIL");
        require(maxOracleAge_ > 0, "ZERO_ORACLE_AGE");

        reserves[reserveId] = ReserveConfig({
            status: ReserveStatus.ACTIVE,
            configured: true,
            maxLtvBps: maxLtvBps_,
            liqThresholdBps: liqThresholdBps_,
            liqBonusBps: liqBonusBps_,
            closeFactorBps: closeFactorBps_,
            maxUtilizationBps: maxUtilBps_,
            collateralCap: collateralCap_,
            maxOracleAge: maxOracleAge_
        });
        emit ReserveConfigured(reserveId, maxLtvBps_, liqThresholdBps_, collateralCap_);
    }

    function setCollateralCap(uint256 reserveId, uint256 newCap) external onlyRiskAdmin {
        require(reserves[reserveId].configured, "NOT_CONFIGURED");
        reserves[reserveId].collateralCap = newCap;
    }

    function pauseReserve(uint256 reserveId) external onlyGuardian {
        require(reserves[reserveId].status == ReserveStatus.ACTIVE, "NOT_ACTIVE");
        reserves[reserveId].status = ReserveStatus.PAUSED;
        emit ReserveStatusChanged(reserveId, ReserveStatus.PAUSED);
    }

    function unpauseReserve(uint256 reserveId) external onlyGuardian {
        ReserveConfig storage cfg = reserves[reserveId];
        require(cfg.status == ReserveStatus.PAUSED, "MUST_BE_PAUSED");
        require(cfg.configured && cfg.maxLtvBps > 0 && cfg.liqThresholdBps > cfg.maxLtvBps, "UNCONFIGURED_RESERVE");
        cfg.status = ReserveStatus.ACTIVE;
        emit ReserveStatusChanged(reserveId, ReserveStatus.ACTIVE);
    }

    function getReserve(uint256 reserveId) external view returns (ReserveConfig memory) {
        return reserves[reserveId];
    }
}
