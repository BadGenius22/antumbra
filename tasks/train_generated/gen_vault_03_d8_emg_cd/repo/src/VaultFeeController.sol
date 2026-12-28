// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./VaultAccessControl.sol";
import "./VaultMathLib.sol";

contract VaultFeeController {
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

    modifier onlyAdmin() {
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }

    modifier onlyVault() {
        require(msg.sender == vault, "ONLY_VAULT");
        _;
    }

    constructor(address accessControl_, address feeRecipient_) {
        require(accessControl_ != address(0) && feeRecipient_ != address(0), "ZERO_ADDR");
        accessControl = VaultAccessControl(accessControl_);
        feeRecipient = feeRecipient_;
        performanceFeeBps = 2000;
        maxFeeBps = 600;
        exitFeeBps = 50;
        highWaterMarkWad = VaultMathLib.WAD;
        lastCrystallizedAt = block.timestamp;
    }

    function setVault(address vault_) external onlyAdmin {
        require(vault_ != address(0), "ZERO_VAULT");
        vault = vault_;
        emit VaultBound(vault_);
    }

    function setFeeRecipient(address nextRecipient) external onlyAdmin {
        require(nextRecipient != address(0), "ZERO_RECIPIENT");
        feeRecipient = nextRecipient;
        emit FeeRecipientUpdated(nextRecipient);
    }

    function configureFees(uint256 nextPerfBps, uint256 nextMaxFeeBps, uint256 nextExitFeeBps) external onlyAdmin {
        require(nextPerfBps <= 5_000, "PERF_FEE_HIGH");
        require(nextMaxFeeBps > 0 && nextMaxFeeBps <= 2_500, "MAX_FEE_RANGE");
        require(nextExitFeeBps <= 500, "EXIT_FEE_HIGH");
        performanceFeeBps = nextPerfBps;
        maxFeeBps = nextMaxFeeBps;
        exitFeeBps = nextExitFeeBps;
        emit FeeConfigUpdated(nextPerfBps, nextMaxFeeBps, nextExitFeeBps);
    }

    function previewExitFee(uint256 grossAssets) external view returns (uint256) {
        if (exitFeeBps == 0 || grossAssets == 0) return 0;
        return VaultMathLib.bpsMulUp(grossAssets, exitFeeBps);
    }

    function recordExitFee(uint256 feeAssets) external onlyVault {
        totalExitFeesAccrued += feeAssets;
        emit ExitFeeRecorded(feeAssets);
    }

    function crystallizePerformanceFee(
        uint256 totalAssets,
        uint256 totalSupply
    ) external onlyVault returns (uint256 feeShares, uint256 feeAssets) {
        lastCrystallizedAt = block.timestamp;
        if (totalSupply == 0 || totalAssets == 0 || performanceFeeBps == 0) {
            return (0, 0);
        }

        uint256 currentSharePriceWad = VaultMathLib.wdivDown(totalAssets, totalSupply);
        if (currentSharePriceWad <= highWaterMarkWad) {
            return (0, 0);
        }

        uint256 priceGainWad = currentSharePriceWad - highWaterMarkWad;
        uint256 totalGainAssets = VaultMathLib.wmulDown(priceGainWad, totalSupply);
        feeAssets = VaultMathLib.bpsMulDown(totalGainAssets, performanceFeeBps);
        uint256 maxFeeAssets = VaultMathLib.bpsMulDown(totalAssets, maxFeeBps);

        if (feeAssets > maxFeeAssets) {
            feeAssets = maxFeeAssets;
            uint256 coveredGainAssets = VaultMathLib.mulDivDown(feeAssets, VaultMathLib.BPS, performanceFeeBps);
            uint256 coveredGainPerShare = VaultMathLib.wdivDown(coveredGainAssets, totalSupply);
            uint256 nextHwm = highWaterMarkWad + coveredGainPerShare;
            highWaterMarkWad = nextHwm < currentSharePriceWad ? nextHwm : currentSharePriceWad;
        } else {
            highWaterMarkWad = currentSharePriceWad;
        }

        if (feeAssets == 0 || feeAssets >= totalAssets) {
            return (0, 0);
        }
        feeShares = VaultMathLib.mulDivDown(feeAssets, totalSupply, totalAssets - feeAssets);
        totalFeeSharesMinted += feeShares;
        emit PerformanceFeeCrystallized(feeAssets, feeShares, highWaterMarkWad);
    }
}
