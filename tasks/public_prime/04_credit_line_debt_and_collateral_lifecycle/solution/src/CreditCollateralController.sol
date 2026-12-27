// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {CollateralEscrowVault} from "./CollateralEscrowVault.sol";
import {CreditOracleRegistry} from "./CreditOracleRegistry.sol";
import {CreditAccessControl} from "./CreditAccessControl.sol";
import {CreditMathLib} from "./CreditMathLib.sol";

interface IHealthCheckMarket {
    function isAccountHealthyForWithdrawal(address account) external view returns (bool);
}

/// @title CreditCollateralController
/// @notice Coordinates multi-collateral escrow locks, withdrawals, valuation, and liquidation seizures for credit accounts.
contract CreditCollateralController {
    struct CollateralConfig {
        CollateralEscrowVault escrow;
        uint256 liquidationBonusBps;
        bool active;
    }

    uint256 public constant MAX_BONUS_BPS = 2_000;

    CreditAccessControl public immutable access;
    CreditOracleRegistry public immutable oracle;

    address public market;
    address public liquidationEngine;

    mapping(address => CollateralConfig) public collaterals;
    mapping(address => mapping(address => uint256)) public lockedShares;
    mapping(address => uint256) public totalLockedShares;

    mapping(address => address[]) private _accountCollaterals;
    mapping(address => mapping(address => bool)) private _isAccountCollateral;

    event CollateralRegistered(address indexed collateral, address indexed escrow, uint256 liquidationBonusBps);
    event CollateralDeposited(address indexed account, address indexed collateral, uint256 assets, uint256 shares);
    event CollateralWithdrawn(address indexed account, address indexed collateral, uint256 assets, uint256 shares);
    event CollateralSeized(
        address indexed borrower,
        address indexed collateral,
        address indexed receiver,
        uint256 assets,
        uint256 shares
    );

    modifier onlyAdmin() {
        require(msg.sender == access.admin(), "ONLY_ADMIN");
        _;
    }

    modifier onlyAuthorizedSeizer() {
        require(msg.sender == liquidationEngine || msg.sender == market, "ONLY_SEIZER");
        _;
    }

    constructor(address _access, address _oracle) {
        require(_access != address(0) && _oracle != address(0), "ZERO_ADDR");
        access = CreditAccessControl(_access);
        oracle = CreditOracleRegistry(_oracle);
    }

    function setMarketAndLiquidator(address _market, address _liquidationEngine) external onlyAdmin {
        require(_market != address(0) && _liquidationEngine != address(0), "ZERO_ADDR");
        market = _market;
        liquidationEngine = _liquidationEngine;
    }

    function registerCollateral(address collateral, address escrow, uint256 liquidationBonusBps) external onlyAdmin {
        require(collateral != address(0) && escrow != address(0), "ZERO_ADDR");
        require(address(CollateralEscrowVault(escrow).asset()) == collateral, "ESCROW_ASSET_MISMATCH");
        require(liquidationBonusBps <= MAX_BONUS_BPS, "BONUS_TOO_HIGH");
        require(oracle.isPriceable(collateral), "COLLATERAL_NOT_PRICEABLE");

        collaterals[collateral] = CollateralConfig({
            escrow: CollateralEscrowVault(escrow),
            liquidationBonusBps: liquidationBonusBps,
            active: true
        });
        emit CollateralRegistered(collateral, escrow, liquidationBonusBps);
    }

    function depositCollateral(address collateral, uint256 assets, address onBehalfOf)
        external
        returns (uint256 sharesMinted)
    {
        require(!access.globalPaused(), "PAUSED");
        require(!access.depositsFrozen(), "DEPOSITS_FROZEN");
        require(assets > 0 && onBehalfOf != address(0), "INVALID_DEPOSIT");

        CollateralConfig memory cfg = collaterals[collateral];
        require(cfg.active, "COLLATERAL_INACTIVE");
        require(oracle.isPriceable(collateral), "COLLATERAL_NOT_PRICEABLE");

        MockERC20 tok = MockERC20(collateral);
        require(tok.transferFrom(msg.sender, address(this), assets), "PULL_FAILED");
        require(tok.approve(address(cfg.escrow), assets), "APPROVE_FAILED");

        sharesMinted = cfg.escrow.deposit(assets, address(this));
        lockedShares[onBehalfOf][collateral] += sharesMinted;
        totalLockedShares[collateral] += sharesMinted;

        if (!_isAccountCollateral[onBehalfOf][collateral]) {
            _isAccountCollateral[onBehalfOf][collateral] = true;
            _accountCollaterals[onBehalfOf].push(collateral);
        }

        emit CollateralDeposited(onBehalfOf, collateral, assets, sharesMinted);
    }

    function withdrawCollateral(address collateral, uint256 assetAmount, address receiver)
        external
        returns (uint256 sharesBurned)
    {
        require(!access.globalPaused(), "PAUSED");
        require(assetAmount > 0 && receiver != address(0), "INVALID_WITHDRAW");

        CollateralConfig memory cfg = collaterals[collateral];
        require(cfg.active, "COLLATERAL_INACTIVE");

        sharesBurned = cfg.escrow.withdraw(assetAmount, receiver, address(this));
        require(lockedShares[msg.sender][collateral] >= sharesBurned, "INSUFFICIENT_LOCKED");
        lockedShares[msg.sender][collateral] -= sharesBurned;
        totalLockedShares[collateral] -= sharesBurned;

        if (market != address(0)) {
            require(IHealthCheckMarket(market).isAccountHealthyForWithdrawal(msg.sender), "INSUFFICIENT_HEALTH");
        }
        emit CollateralWithdrawn(msg.sender, collateral, assetAmount, sharesBurned);
    }

    function withdrawAllCollateral(address collateral, address receiver)
        external
        returns (uint256 assetsOut, uint256 sharesBurned)
    {
        require(!access.globalPaused(), "PAUSED");
        require(receiver != address(0), "ZERO_RECEIVER");

        CollateralConfig memory cfg = collaterals[collateral];
        require(cfg.active, "COLLATERAL_INACTIVE");

        sharesBurned = lockedShares[msg.sender][collateral];
        require(sharesBurned > 0, "NO_LOCKED_SHARES");

        lockedShares[msg.sender][collateral] = 0;
        totalLockedShares[collateral] -= sharesBurned;
        assetsOut = cfg.escrow.redeem(sharesBurned, receiver, address(this));

        if (market != address(0)) {
            require(IHealthCheckMarket(market).isAccountHealthyForWithdrawal(msg.sender), "INSUFFICIENT_HEALTH");
        }
        emit CollateralWithdrawn(msg.sender, collateral, assetsOut, sharesBurned);
    }

    function seizeCollateral(address borrower, address collateral, uint256 requestedAssets, address receiver)
        external
        onlyAuthorizedSeizer
        returns (uint256 seizedAssets, uint256 sharesBurned)
    {
        require(borrower != address(0) && receiver != address(0), "ZERO_ADDR");
        CollateralConfig memory cfg = collaterals[collateral];
        require(cfg.active, "COLLATERAL_INACTIVE");

        uint256 userShares = lockedShares[borrower][collateral];
        require(userShares > 0 && requestedAssets > 0, "NOTHING_TO_SEIZE");

        uint256 maxAssets = cfg.escrow.previewRedeem(userShares);
        if (requestedAssets >= maxAssets) {
            sharesBurned = userShares;
            lockedShares[borrower][collateral] = 0;
            totalLockedShares[collateral] -= sharesBurned;
            seizedAssets = cfg.escrow.redeem(sharesBurned, receiver, address(this));
        } else {
            sharesBurned = cfg.escrow.withdraw(requestedAssets, receiver, address(this));
            require(userShares >= sharesBurned, "SEIZE_SHARES_EXCEED_LOCKED");
            lockedShares[borrower][collateral] = userShares - sharesBurned;
            totalLockedShares[collateral] -= sharesBurned;
            seizedAssets = requestedAssets;
        }

        emit CollateralSeized(borrower, collateral, receiver, seizedAssets, sharesBurned);
    }

    function accountCollateralAssets(address account, address collateral) public view returns (uint256) {
        uint256 shares = lockedShares[account][collateral];
        if (shares == 0) {
            return 0;
        }
        return collaterals[collateral].escrow.previewRedeem(shares);
    }

    function collateralValue18(address account, address collateral) public view returns (uint256) {
        uint256 assets = accountCollateralAssets(account, collateral);
        if (assets == 0) {
            return 0;
        }
        uint256 price18 = oracle.getPrice18(collateral);
        uint8 dec = MockERC20(collateral).decimals();
        return CreditMathLib.toValue18Down(assets, price18, dec);
    }

    function totalCollateralValue18(address account) external view returns (uint256 totalVal) {
        address[] storage list = _accountCollaterals[account];
        uint256 len = list.length;
        for (uint256 i = 0; i < len; i++) {
            address col = list[i];
            if (lockedShares[account][col] > 0) {
                totalVal += collateralValue18(account, col);
            }
        }
    }

    function hasAnyLockedCollateral(address account) external view returns (bool) {
        address[] storage list = _accountCollaterals[account];
        for (uint256 i = 0; i < list.length; i++) {
            if (lockedShares[account][list[i]] > 0) {
                return true;
            }
        }
        return false;
    }

    function accountCollaterals(address account) external view returns (address[] memory) {
        return _accountCollaterals[account];
    }

    function liquidationBonusFor(address collateral) external view returns (uint256) {
        return collaterals[collateral].liquidationBonusBps;
    }
}
