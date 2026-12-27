// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {CreditDebtToken} from "./CreditDebtToken.sol";
import {CreditCollateralController} from "./CreditCollateralController.sol";
import {CreditLineMarket} from "./CreditLineMarket.sol";
import {CreditLiquidationEngine} from "./CreditLiquidationEngine.sol";
import {CreditPositionSettlement} from "./CreditPositionSettlement.sol";
import {CreditMathLib} from "./CreditMathLib.sol";

/// @title CreditRiskReporter
/// @notice Portfolio-level solvency, ceiling stress, and liquidation readiness reporter across credit accounts.
contract CreditRiskReporter {
    struct PortfolioRiskSummary {
        uint256 accountsChecked;
        uint256 activeDebtAccounts;
        uint256 foreclosableAccounts;
        uint256 totalCollateralValue18;
        uint256 totalDebtAssets;
        uint256 lowestHealthFactorWad;
        uint256 ceilingUtilizationBps;
        bool debtShareParityOk;
    }

    CreditDebtToken public immutable debtToken;
    CreditCollateralController public immutable collateralController;
    CreditLineMarket public immutable market;
    CreditLiquidationEngine public immutable liquidationEngine;
    CreditPositionSettlement public immutable settlement;

    constructor(
        address _debtToken,
        address _collateralController,
        address _market,
        address _liquidationEngine,
        address _settlement
    ) {
        require(
            _debtToken != address(0) && _collateralController != address(0)
                && _market != address(0) && _liquidationEngine != address(0)
                && _settlement != address(0),
            "ZERO_ADDR"
        );
        debtToken = CreditDebtToken(_debtToken);
        collateralController = CreditCollateralController(_collateralController);
        market = CreditLineMarket(_market);
        liquidationEngine = CreditLiquidationEngine(_liquidationEngine);
        settlement = CreditPositionSettlement(_settlement);
    }

    function portfolioSummary(address[] calldata accounts)
        external
        view
        returns (PortfolioRiskSummary memory summary)
    {
        summary.accountsChecked = accounts.length;
        summary.lowestHealthFactorWad = type(uint256).max;

        for (uint256 i = 0; i < accounts.length; i++) {
            address acct = accounts[i];
            uint256 colVal = collateralController.totalCollateralValue18(acct);
            uint256 debt = market.accountDebtAssets(acct);

            summary.totalCollateralValue18 += colVal;
            summary.totalDebtAssets += debt;

            if (debt > 0) {
                summary.activeDebtAccounts += 1;
                uint256 hf = market.healthFactorWad(acct);
                if (hf < summary.lowestHealthFactorWad) {
                    summary.lowestHealthFactorWad = hf;
                }
                if (market.isForeclosable(acct)) {
                    summary.foreclosableAccounts += 1;
                }
            }
        }

        uint256 ceiling = debtToken.minterCeiling(address(market));
        uint256 minted = debtToken.marketMinted(address(market));
        summary.ceilingUtilizationBps = CreditMathLib.utilizationBps(minted, ceiling);
        summary.debtShareParityOk = (market.totalBorrowedAssets() == 0) == (market.totalBorrowedShares() == 0);
    }

    function pendingFeeCeilingDeficit() external view returns (uint256) {
        uint256 headroom = debtToken.availableMintHeadroom(address(market));
        uint256 fees = market.pendingFees();
        return fees > headroom ? fees - headroom : 0;
    }

    function protocolActivityCounters()
        external
        view
        returns (uint256 liquidations, uint256 debtLiquidated, uint256 badDebtEvents, uint256 settlements)
    {
        return (
            liquidationEngine.totalLiquidations(),
            liquidationEngine.totalDebtLiquidated(),
            liquidationEngine.totalBadDebtEvents(),
            settlement.totalSettlements()
        );
    }

    function canRotateActiveAccount() external view returns (bool) {
        address active = market.creditAccount();
        return market.borrowSharesOf(active) == 0 && !collateralController.hasAnyLockedCollateral(active);
    }
}
