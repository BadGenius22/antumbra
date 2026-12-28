// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {VaultAccessControl} from "./VaultAccessControl.sol";
import {VaultMathLib} from "./VaultMathLib.sol";

/// @title VaultFeeController
/// @notice Calculates annual management fees and high-water-mark performance fee shares for DeltaNeutralVault.
contract VaultFeeController {
    uint256 public constant WAD = 1e18;
    uint256 public constant BPS = 10_000;
    uint256 public constant MAX_MGMT_FEE_BPS = 500;
    uint256 public constant MAX_PERF_FEE_BPS = 3_000;

    VaultAccessControl public immutable acl;
    address public vault;
    address public feeRecipient;

    uint256 public managementFeeBps;
    uint256 public performanceFeeBps;
    uint256 public highWaterMarkWad;
    uint256 public lastManagementFeeTimestamp;
    bool public activated;

    event Activated(address indexed vault, uint256 initialHighWaterMarkWad);
    event FeesCrystallized(uint256 managementFeeShares, uint256 performanceFeeShares, uint256 newHighWaterMarkWad);
    event FeeConfigUpdated(uint256 managementFeeBps, uint256 performanceFeeBps, address feeRecipient);

    modifier onlyVault() {
        require(msg.sender == vault, "ONLY_VAULT");
        _;
    }

    modifier onlyAdmin() {
        require(acl.hasRole(acl.ADMIN_ROLE(), msg.sender), "NOT_ADMIN");
        _;
    }

    constructor(
        address _acl,
        address _feeRecipient,
        uint256 _managementFeeBps,
        uint256 _performanceFeeBps
    ) {
        require(_acl != address(0) && _feeRecipient != address(0), "ZERO_ADDR");
        require(_managementFeeBps <= MAX_MGMT_FEE_BPS, "BAD_MGMT_FEE");
        require(_performanceFeeBps <= MAX_PERF_FEE_BPS, "BAD_PERF_FEE");
        acl = VaultAccessControl(_acl);
        feeRecipient = _feeRecipient;
        managementFeeBps = _managementFeeBps;
        performanceFeeBps = _performanceFeeBps;
        highWaterMarkWad = WAD;
        lastManagementFeeTimestamp = block.timestamp;
    }

    function setFeeConfig(
        uint256 newManagementFeeBps,
        uint256 newPerformanceFeeBps,
        address newFeeRecipient
    ) external onlyAdmin {
        require(newFeeRecipient != address(0), "ZERO_RECIPIENT");
        require(newManagementFeeBps <= MAX_MGMT_FEE_BPS, "BAD_MGMT_FEE");
        require(newPerformanceFeeBps <= MAX_PERF_FEE_BPS, "BAD_PERF_FEE");
        managementFeeBps = newManagementFeeBps;
        performanceFeeBps = newPerformanceFeeBps;
        feeRecipient = newFeeRecipient;
        emit FeeConfigUpdated(newManagementFeeBps, newPerformanceFeeBps, newFeeRecipient);
    }

    /// @notice Activates this controller while preserving at least the outgoing controller's high-water mark.
    function activate(address _vault, uint256 currentSharePriceWad, uint256 previousHighWaterMarkWad) external {
        require(!activated, "ALREADY_ACTIVATED");
        require(_vault != address(0), "ZERO_VAULT");
        require(msg.sender == _vault || acl.hasRole(acl.ADMIN_ROLE(), msg.sender), "NOT_AUTHORIZED");

        vault = _vault;
        activated = true;
        uint256 basePrice = currentSharePriceWad > 0 ? currentSharePriceWad : WAD;
        highWaterMarkWad = VaultMathLib.max(basePrice, previousHighWaterMarkWad);
        lastManagementFeeTimestamp = block.timestamp;
        emit Activated(_vault, highWaterMarkWad);
    }

    /// @notice Crystallizes elapsed management fees and above-HWM performance fees without charging empty-vault time.
    function crystallizeFees(
        uint256 totalAssets,
        uint256 totalSupply
    ) external onlyVault returns (uint256 mgmtFeeShares, uint256 perfFeeShares) {
        if (totalSupply == 0 || totalAssets == 0) {
            lastManagementFeeTimestamp = block.timestamp;
            return (0, 0);
        }

        uint256 elapsed = block.timestamp > lastManagementFeeTimestamp
            ? block.timestamp - lastManagementFeeTimestamp
            : 0;

        if (elapsed > 0 && managementFeeBps > 0) {
            uint256 mgmtFeeAssets = (totalAssets * managementFeeBps * elapsed) / (BPS * VaultMathLib.SECONDS_PER_YEAR);
            if (mgmtFeeAssets > 0 && totalAssets > mgmtFeeAssets) {
                mgmtFeeShares = (mgmtFeeAssets * totalSupply) / (totalAssets - mgmtFeeAssets);
            }
            lastManagementFeeTimestamp = block.timestamp;
        }

        uint256 supplyAfterMgmt = totalSupply + mgmtFeeShares;
        uint256 currentPrice = VaultMathLib.sharePriceWad(totalAssets, supplyAfterMgmt);
        if (currentPrice > highWaterMarkWad && performanceFeeBps > 0) {
            uint256 gainPerShare = currentPrice - highWaterMarkWad;
            uint256 totalGain = (gainPerShare * supplyAfterMgmt) / WAD;
            uint256 perfFeeAssets = (totalGain * performanceFeeBps) / BPS;
            if (perfFeeAssets > 0 && totalAssets > perfFeeAssets) {
                perfFeeShares = (perfFeeAssets * supplyAfterMgmt) / (totalAssets - perfFeeAssets);
            }
            highWaterMarkWad = VaultMathLib.sharePriceWad(totalAssets, supplyAfterMgmt + perfFeeShares);
        }

        if (mgmtFeeShares > 0 || perfFeeShares > 0) {
            emit FeesCrystallized(mgmtFeeShares, perfFeeShares, highWaterMarkWad);
        }
    }
}
