// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TrancheAccessControl} from "./TrancheAccessControl.sol";
import {SeniorTrancheVault} from "./SeniorTrancheVault.sol";
import {JuniorTrancheVault} from "./JuniorTrancheVault.sol";

/// @title TrancheFeeCollector
/// @notice Accumulates Senior and Junior protocol performance fees and settles them as tranche fee shares.
contract TrancheFeeCollector {
    TrancheAccessControl public immutable acl;
    address public kernel;
    SeniorTrancheVault public seniorVault;
    JuniorTrancheVault public juniorVault;
    address public feeRecipient;

    uint256 public seniorFeeAccrued;
    uint256 public juniorFeeAccrued;
    uint256 public totalSeniorFeeSharesMinted;
    uint256 public totalJuniorFeeSharesMinted;

    event FeeRecipientUpdated(address indexed oldRecipient, address indexed newRecipient);
    event FeesAccrued(uint256 seniorFeeAssets, uint256 juniorFeeAssets);
    event ProtocolFeesMinted(uint256 seniorFeeShares, uint256 juniorFeeShares);

    modifier onlyKernel() {
        require(msg.sender == kernel, "ONLY_KERNEL");
        _;
    }

    modifier onlyFeeManager() {
        require(
            acl.hasRole(acl.FEE_MANAGER_ROLE(), msg.sender) || acl.hasRole(acl.ADMIN_ROLE(), msg.sender),
            "NOT_FEE_MANAGER"
        );
        _;
    }

    modifier onlyAdmin() {
        require(acl.hasRole(acl.ADMIN_ROLE(), msg.sender), "NOT_ADMIN");
        _;
    }

    constructor(address _acl, address _feeRecipient) {
        require(_acl != address(0) && _feeRecipient != address(0), "ZERO_ADDR");
        acl = TrancheAccessControl(_acl);
        feeRecipient = _feeRecipient;
    }

    function configure(address _kernel, address _seniorVault, address _juniorVault) external onlyAdmin {
        require(_kernel != address(0) && _seniorVault != address(0) && _juniorVault != address(0), "ZERO_ADDR");
        require(kernel == address(0), "ALREADY_CONFIGURED");
        kernel = _kernel;
        seniorVault = SeniorTrancheVault(_seniorVault);
        juniorVault = JuniorTrancheVault(_juniorVault);
    }

    function setFeeRecipient(address newRecipient) external onlyFeeManager {
        require(newRecipient != address(0), "ZERO_RECIPIENT");
        address old = feeRecipient;
        feeRecipient = newRecipient;
        emit FeeRecipientUpdated(old, newRecipient);
    }

    function accrueFees(uint256 seniorFeeAssets, uint256 juniorFeeAssets) external onlyKernel {
        if (seniorFeeAssets == 0 && juniorFeeAssets == 0) return;
        seniorFeeAccrued += seniorFeeAssets;
        juniorFeeAccrued += juniorFeeAssets;
        emit FeesAccrued(seniorFeeAssets, juniorFeeAssets);
    }

    /// @notice Computes fee shares safely without underflow and retains dust accruals until at least 1 share mints.
    function computeAndClearFeeShares(
        uint256 stEffectiveNav,
        uint256 jtEffectiveNav,
        uint256 stSupply,
        uint256 jtSupply
    ) external onlyKernel returns (uint256 stFeeShares, uint256 jtFeeShares) {
        if (seniorFeeAccrued > 0 && stSupply > 0 && stEffectiveNav > seniorFeeAccrued) {
            uint256 stFee = seniorFeeAccrued;
            uint256 shares = (stFee * stSupply) / (stEffectiveNav - stFee);
            if (shares > 0) {
                seniorFeeAccrued = 0;
                stFeeShares = shares;
                totalSeniorFeeSharesMinted += shares;
            }
        }

        if (juniorFeeAccrued > 0 && jtSupply > 0 && jtEffectiveNav > juniorFeeAccrued) {
            uint256 jtFee = juniorFeeAccrued;
            uint256 shares = (jtFee * jtSupply) / (jtEffectiveNav - jtFee);
            if (shares > 0) {
                juniorFeeAccrued = 0;
                jtFeeShares = shares;
                totalJuniorFeeSharesMinted += shares;
            }
        }

        if (stFeeShares > 0 || jtFeeShares > 0) {
            emit ProtocolFeesMinted(stFeeShares, jtFeeShares);
        }
    }

    function previewFeeShares(
        bool isSenior,
        uint256 effectiveNav,
        uint256 totalSupply
    ) external view returns (uint256) {
        uint256 accrued = isSenior ? seniorFeeAccrued : juniorFeeAccrued;
        if (accrued == 0 || totalSupply == 0 || effectiveNav <= accrued) return 0;
        return (accrued * totalSupply) / (effectiveNav - accrued);
    }
}
