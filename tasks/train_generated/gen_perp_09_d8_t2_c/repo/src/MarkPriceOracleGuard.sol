// SPDX-License-Identifier: MIT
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
