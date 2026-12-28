// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockAssetToken} from "./MockAssetToken.sol";
import {TrancheAccessControl} from "./TrancheAccessControl.sol";
import {TrancheComplianceRegistry} from "./TrancheComplianceRegistry.sol";
import {YieldSleeveAllocator} from "./YieldSleeveAllocator.sol";
import {SeniorTrancheVault} from "./SeniorTrancheVault.sol";
import {JuniorTrancheVault} from "./JuniorTrancheVault.sol";
import {TrancheFeeCollector} from "./TrancheFeeCollector.sol";
import {TrancheAccountant} from "./TrancheAccountant.sol";
import {TrancheMathLib} from "./TrancheMathLib.sol";

/// @title TrancheKernel
/// @notice Main entry and exit coordinator synchronizing sleeve NAVs, tranche shares, protocol fees, and liquidity.
contract TrancheKernel {
    MockAssetToken public immutable asset;
    TrancheAccessControl public immutable acl;
    TrancheComplianceRegistry public immutable compliance;
    YieldSleeveAllocator public immutable allocator;
    TrancheFeeCollector public immutable feeCollector;
    TrancheAccountant public immutable accountant;

    SeniorTrancheVault public seniorVault;
    JuniorTrancheVault public juniorVault;
    bool public vaultsConfigured;

    uint256 private _locked = 1;

    event VaultsConfigured(address indexed seniorVault, address indexed juniorVault);
    event SeniorDeposited(address indexed caller, address indexed receiver, uint256 assets, uint256 shares);
    event JuniorDeposited(address indexed caller, address indexed receiver, uint256 assets, uint256 shares);
    event SeniorRedeemed(
        address indexed caller,
        address indexed receiver,
        uint256 shares,
        uint256 navAssets,
        uint256 bonusAssets
    );
    event JuniorRedeemed(address indexed caller, address indexed receiver, uint256 shares, uint256 assets);

    modifier nonReentrant() {
        require(_locked == 1, "REENTRANT");
        _locked = 2;
        _;
        _locked = 1;
    }

    modifier whenNotPaused() {
        require(!acl.globalPaused(), "PAUSED");
        _;
    }

    modifier onlyAdmin() {
        require(acl.hasRole(acl.ADMIN_ROLE(), msg.sender), "NOT_ADMIN");
        _;
    }

    constructor(
        address _asset,
        address _acl,
        address _compliance,
        address _allocator,
        address _feeCollector,
        address _accountant
    ) {
        require(
            _asset != address(0) &&
                _acl != address(0) &&
                _compliance != address(0) &&
                _allocator != address(0) &&
                _feeCollector != address(0) &&
                _accountant != address(0),
            "ZERO_ADDR"
        );
        asset = MockAssetToken(_asset);
        acl = TrancheAccessControl(_acl);
        compliance = TrancheComplianceRegistry(_compliance);
        allocator = YieldSleeveAllocator(_allocator);
        feeCollector = TrancheFeeCollector(_feeCollector);
        accountant = TrancheAccountant(_accountant);
    }

    function configureVaults(address _seniorVault, address _juniorVault) external onlyAdmin {
        require(!vaultsConfigured, "ALREADY_CONFIGURED");
        require(_seniorVault != address(0) && _juniorVault != address(0), "ZERO_ADDR");
        seniorVault = SeniorTrancheVault(_seniorVault);
        juniorVault = JuniorTrancheVault(_juniorVault);
        vaultsConfigured = true;
        emit VaultsConfigured(_seniorVault, _juniorVault);
    }

    /// @notice Synchronizes raw sleeve NAVs into effective tranche NAVs and settles accrued protocol fees.
    function syncAccounting() public nonReentrant {
        _syncAccountingInternal();
    }

    function depositSenior(uint256 assets, address receiver)
        external
        nonReentrant
        whenNotPaused
        returns (uint256 shares)
    {
        require(vaultsConfigured, "NO_VAULTS");
        require(assets > 0, "ZERO_ASSETS");
        require(receiver != address(0), "ZERO_RECEIVER");
        compliance.checkAccount(msg.sender);
        compliance.checkAccount(receiver);

        _syncAccountingInternal();

        uint256 stEff = accountant.seniorEffectiveNav();
        uint256 stSupply = seniorVault.totalSupply();
        shares = TrancheMathLib.assetsToSharesDown(assets, stEff, stSupply);
        require(shares > 0, "ZERO_SHARES");

        require(asset.transferFrom(msg.sender, address(this), assets), "TRANSFER_FAIL");
        require(asset.approve(address(allocator), assets), "APPROVE_FAIL");
        allocator.depositToPool(true, assets);

        accountant.postOpSyncSeniorDeposit(assets);
        seniorVault.mint(receiver, shares);

        emit SeniorDeposited(msg.sender, receiver, assets, shares);
    }

    function depositJunior(uint256 assets, address receiver)
        external
        nonReentrant
        whenNotPaused
        returns (uint256 shares)
    {
        require(vaultsConfigured, "NO_VAULTS");
        require(assets > 0, "ZERO_ASSETS");
        require(receiver != address(0), "ZERO_RECEIVER");
        compliance.checkAccount(msg.sender);
        compliance.checkAccount(receiver);

        _syncAccountingInternal();

        uint256 jtEff = accountant.juniorEffectiveNav();
        uint256 jtSupply = juniorVault.totalSupply();
        shares = TrancheMathLib.assetsToSharesDown(assets, jtEff, jtSupply);
        require(shares > 0, "ZERO_SHARES");

        require(asset.transferFrom(msg.sender, address(this), assets), "TRANSFER_FAIL");
        require(asset.approve(address(allocator), assets), "APPROVE_FAIL");
        allocator.depositToPool(false, assets);

        accountant.postOpSyncJuniorDeposit(assets);
        juniorVault.mint(receiver, shares);

        emit JuniorDeposited(msg.sender, receiver, assets, shares);
    }

    function redeemSenior(uint256 shares, address receiver)
        external
        nonReentrant
        whenNotPaused
        returns (uint256 totalAssetsOut)
    {
        require(vaultsConfigured, "NO_VAULTS");
        require(shares > 0, "ZERO_SHARES");
        require(receiver != address(0), "ZERO_RECEIVER");
        compliance.checkAccount(msg.sender);
        compliance.checkAccount(receiver);

        _syncAccountingInternal();

        uint256 stSupply = seniorVault.totalSupply();
        uint256 stEff = accountant.seniorEffectiveNav();
        uint256 navAssets = TrancheMathLib.sharesToAssetsDown(shares, stEff, stSupply);
        require(navAssets > 0, "ZERO_ASSETS");

        uint256 bonus = accountant.previewSelfLiquidationBonus(navAssets);
        totalAssetsOut = navAssets + bonus;

        uint256 stRaw = allocator.poolRawNav(true);
        uint256 fromSt = TrancheMathLib.min(totalAssetsOut, stRaw);
        uint256 fromJt = totalAssetsOut - fromSt;

        seniorVault.burn(msg.sender, shares);
        accountant.postOpSyncSeniorRedeem(navAssets, bonus, fromSt, fromJt);

        if (fromSt > 0) {
            allocator.withdrawFromPool(true, fromSt, receiver);
        }
        if (fromJt > 0) {
            allocator.withdrawFromPool(false, fromJt, receiver);
        }

        emit SeniorRedeemed(msg.sender, receiver, shares, navAssets, bonus);
    }

    function redeemJunior(uint256 shares, address receiver)
        external
        nonReentrant
        whenNotPaused
        returns (uint256 assetsOut)
    {
        require(vaultsConfigured, "NO_VAULTS");
        require(shares > 0, "ZERO_SHARES");
        require(receiver != address(0), "ZERO_RECEIVER");
        compliance.checkAccount(msg.sender);
        compliance.checkAccount(receiver);

        _syncAccountingInternal();

        uint256 jtSupply = juniorVault.totalSupply();
        uint256 jtEff = accountant.juniorEffectiveNav();
        assetsOut = TrancheMathLib.sharesToAssetsDown(shares, jtEff, jtSupply);
        require(assetsOut > 0, "ZERO_ASSETS");

        uint256 jtRaw = allocator.poolRawNav(false);
        uint256 fromJt = TrancheMathLib.min(assetsOut, jtRaw);
        uint256 fromSt = assetsOut - fromJt;

        juniorVault.burn(msg.sender, shares);
        accountant.postOpSyncJuniorRedeem(assetsOut, fromSt, fromJt);

        if (fromJt > 0) {
            allocator.withdrawFromPool(false, fromJt, receiver);
        }
        if (fromSt > 0) {
            allocator.withdrawFromPool(true, fromSt, receiver);
        }

        emit JuniorRedeemed(msg.sender, receiver, shares, assetsOut);
    }

    function previewRedeemSenior(uint256 shares) external view returns (uint256 navAssets, uint256 bonusAssets) {
        if (!vaultsConfigured || shares == 0) return (0, 0);
        uint256 stSupply = seniorVault.totalSupply();
        if (stSupply == 0) return (0, 0);
        TrancheAccountant.SyncPreview memory p = accountant.previewSync(
            allocator.poolRawNav(true),
            allocator.poolRawNav(false),
            stSupply,
            juniorVault.totalSupply()
        );
        navAssets = TrancheMathLib.sharesToAssetsDown(shares, p.newStEffectiveNav, stSupply);
        uint256 ltv = TrancheMathLib.computeLtvWad(p.newStEffectiveNav, p.newJtEffectiveNav);
        if (ltv >= accountant.lltvWad() && p.newJtEffectiveNav > 0 && navAssets > 0) {
            uint256 bonusWad = accountant.selfLiqBonusWad();
            uint256 cureEligible = TrancheMathLib.computeCureEligibleSeniorNav(
                p.newStEffectiveNav,
                p.newJtEffectiveNav,
                accountant.lltvWad(),
                bonusWad
            );
            uint256 eligibleNav = TrancheMathLib.min(navAssets, cureEligible);
            uint256 rawBonus = (eligibleNav * bonusWad) / TrancheMathLib.WAD;
            bonusAssets = TrancheMathLib.min(rawBonus, p.newJtEffectiveNav);
        }
    }

    function previewRedeemJunior(uint256 shares) external view returns (uint256 assetsOut) {
        if (!vaultsConfigured || shares == 0) return 0;
        uint256 jtSupply = juniorVault.totalSupply();
        if (jtSupply == 0) return 0;
        TrancheAccountant.SyncPreview memory p = accountant.previewSync(
            allocator.poolRawNav(true),
            allocator.poolRawNav(false),
            seniorVault.totalSupply(),
            jtSupply
        );
        return TrancheMathLib.sharesToAssetsDown(shares, p.newJtEffectiveNav, jtSupply);
    }

    function _syncAccountingInternal() internal {
        require(vaultsConfigured, "NO_VAULTS");
        uint256 stRaw = allocator.poolRawNav(true);
        uint256 jtRaw = allocator.poolRawNav(false);
        uint256 stSupply = seniorVault.totalSupply();
        uint256 jtSupply = juniorVault.totalSupply();

        (uint256 stFeeAssets, uint256 jtFeeAssets) = accountant.preOpSync(stRaw, jtRaw, stSupply, jtSupply);
        if (stFeeAssets > 0 || jtFeeAssets > 0) {
            feeCollector.accrueFees(stFeeAssets, jtFeeAssets);
        }

        (uint256 stFeeShares, uint256 jtFeeShares) = feeCollector.computeAndClearFeeShares(
            accountant.seniorEffectiveNav(),
            accountant.juniorEffectiveNav(),
            stSupply,
            jtSupply
        );

        address recipient = feeCollector.feeRecipient();
        if (stFeeShares > 0) {
            seniorVault.mint(recipient, stFeeShares);
        }
        if (jtFeeShares > 0) {
            juniorVault.mint(recipient, jtFeeShares);
        }
    }
}
