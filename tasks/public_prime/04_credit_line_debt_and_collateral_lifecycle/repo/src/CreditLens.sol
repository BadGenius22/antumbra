// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {CreditDebtToken} from "./CreditDebtToken.sol";
import {CreditCollateralController} from "./CreditCollateralController.sol";
import {CreditLineMarket} from "./CreditLineMarket.sol";
import {CreditMathLib} from "./CreditMathLib.sol";

/// @title CreditLens
/// @notice Read-only account and market telemetry lens for credit-line monitoring and off-chain keepers.
contract CreditLens {
    struct AccountSnapshot {
        address account;
        uint256 collateralValue18;
        uint256 debtAssets;
        uint256 debtShares;
        uint256 carryoverFee;
        uint256 healthFactorWad;
        uint256 maxBorrowCapacity18;
        uint256 remainingBorrowable18;
        bool foreclosable;
    }

    struct MarketSnapshot {
        address activeCreditAccount;
        uint256 creditLimit;
        uint256 totalBorrowedAssets;
        uint256 totalBorrowedShares;
        uint256 pendingFees;
        uint256 marketMinted;
        uint256 minterCeiling;
        uint256 availableMintHeadroom;
        uint256 utilizationBps;
        uint256 revokeAt;
        bool revoked;
    }

    CreditDebtToken public immutable debtToken;
    CreditCollateralController public immutable collateralController;
    CreditLineMarket public immutable market;

    constructor(address _debtToken, address _collateralController, address _market) {
        require(_debtToken != address(0) && _collateralController != address(0) && _market != address(0), "ZERO_ADDR");
        debtToken = CreditDebtToken(_debtToken);
        collateralController = CreditCollateralController(_collateralController);
        market = CreditLineMarket(_market);
    }

    function accountSnapshot(address account) external view returns (AccountSnapshot memory snap) {
        uint256 colVal = collateralController.totalCollateralValue18(account);
        uint256 debt = market.accountDebtAssets(account);
        uint256 maxBorrow = CreditMathLib.mulDivDown(colVal, market.maxLtvBps(), CreditMathLib.BPS);
        uint256 rem = maxBorrow > debt ? maxBorrow - debt : 0;

        snap = AccountSnapshot({
            account: account,
            collateralValue18: colVal,
            debtAssets: debt,
            debtShares: market.borrowSharesOf(account),
            carryoverFee: market.carryoverFeeOf(account),
            healthFactorWad: market.healthFactorWad(account),
            maxBorrowCapacity18: maxBorrow,
            remainingBorrowable18: rem,
            foreclosable: market.isForeclosable(account)
        });
    }

    function marketSnapshot() external view returns (MarketSnapshot memory snap) {
        uint256 borrowed = market.totalBorrowedAssets();
        uint256 limit = market.creditLimit();
        snap = MarketSnapshot({
            activeCreditAccount: market.creditAccount(),
            creditLimit: limit,
            totalBorrowedAssets: borrowed,
            totalBorrowedShares: market.totalBorrowedShares(),
            pendingFees: market.pendingFees(),
            marketMinted: debtToken.marketMinted(address(market)),
            minterCeiling: debtToken.minterCeiling(address(market)),
            availableMintHeadroom: debtToken.availableMintHeadroom(address(market)),
            utilizationBps: CreditMathLib.utilizationBps(borrowed, limit),
            revokeAt: market.revokeAt(),
            revoked: market.revoked()
        });
    }

    function escrowShareParityOk(address collateral) external view returns (bool) {
        (CollateralEscrowVaultLike escrow,, bool active) = _collateralCfg(collateral);
        if (!active) {
            return true;
        }
        return escrow.balanceOf(address(collateralController)) == collateralController.totalLockedShares(collateral);
    }

    function debtShareInvariantOk() external view returns (bool) {
        if (market.totalBorrowedAssets() == 0) {
            return market.totalBorrowedShares() == 0;
        }
        return market.totalBorrowedShares() > 0;
    }

    function _collateralCfg(address collateral)
        internal
        view
        returns (CollateralEscrowVaultLike escrow, uint256 bonusBps, bool active)
    {
        (address escAddr, uint256 bonus, bool act) = _readCollateralRaw(collateral);
        return (CollateralEscrowVaultLike(escAddr), bonus, act);
    }

    function _readCollateralRaw(address collateral)
        internal
        view
        returns (address escAddr, uint256 bonus, bool act)
    {
        (bool ok, bytes memory data) = address(collateralController).staticcall(
            abi.encodeWithSignature("collaterals(address)", collateral)
        );
        require(ok, "COLLATERAL_READ_FAILED");
        (escAddr, bonus, act) = abi.decode(data, (address, uint256, bool));
    }
}

interface CollateralEscrowVaultLike {
    function balanceOf(address owner) external view returns (uint256);
}
