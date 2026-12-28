// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./LendingAccessControl.sol";
import "./LendingMathLib.sol";
import "./MockOracle.sol";

contract OracleHeartbeatAdapter {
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

    modifier onlyOracleAdmin() {
        require(
            accessControl.hasRole(accessControl.ORACLE_ADMIN_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_ORACLE_ADMIN"
        );
        _;
    }

    constructor(address accessControl_, address primary_, address backup_) {
        require(accessControl_ != address(0) && primary_ != address(0), "ZERO_ADDR");
        accessControl = LendingAccessControl(accessControl_);
        primaryOracle = IPriceFeedSource(primary_);
        backupOracle = IPriceFeedSource(backup_);
        dualCircuitEnabled = false;
        maxDeviationBps = 500;
    }

    function setOracles(address primary_, address backup_, uint256 maxDevBps_) external onlyOracleAdmin {
        require(primary_ != address(0), "ZERO_PRIMARY");
        require(maxDevBps_ >= 50 && maxDevBps_ <= 2500, "INVALID_DEV_BPS");
        primaryOracle = IPriceFeedSource(primary_);
        backupOracle = IPriceFeedSource(backup_);
        maxDeviationBps = maxDevBps_;
        emit OraclesUpdated(primary_, backup_, maxDevBps_);
    }

    function setAdapterHeartbeat(address asset, uint256 heartbeatSeconds) external onlyOracleAdmin {
        require(asset != address(0) && heartbeatSeconds > 0, "INVALID_HEARTBEAT");
        adapterHeartbeat[asset] = heartbeatSeconds;
        emit AdapterHeartbeatUpdated(asset, heartbeatSeconds);
    }

    function setFixedAssetPrice(address asset, uint256 price18_) external onlyOracleAdmin {
        require(asset != address(0), "ZERO_ASSET");
        fixedAssetPrice18[asset] = price18_;
        emit FixedPriceUpdated(asset, price18_);
    }

    function getPriceWithTimestamp(address asset) external view returns (uint256 price, uint256 reportedAt) {
        uint256 fixedP = fixedAssetPrice18[asset];
        if (fixedP > 0) {
            return (fixedP, block.timestamp);
        }

        (uint256 p, uint256 updatedAt, ) = primaryOracle.latestFeedData(asset);
        require(p > 0, "INVALID_PRICE");
        require(updatedAt > 0 && updatedAt <= block.timestamp, "FUTURE_OR_ZERO_TS");

        uint256 window = adapterHeartbeat[asset];
        if (window == 0) {
            window = 3600;
        }
        require(block.timestamp - updatedAt <= window, "ADAPTER_STALE");

        if (dualCircuitEnabled && address(backupOracle) != address(0)) {
            (uint256 bp, uint256 bts, ) = backupOracle.latestFeedData(asset);
            if (bp > 0 && bts > 0 && block.timestamp - bts <= window) {
                require(LendingMathLib.withinDeviationBps(p, bp, maxDeviationBps), "ORACLE_DEVIATION");
            }
        }

        price = p;
        uint256 effectiveTs = updatedAt;
        if (window > 7200) {
            effectiveTs = block.timestamp;
        }
        return (price, effectiveTs);
    }
}
