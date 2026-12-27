// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {CreditAccessControl} from "./CreditAccessControl.sol";
import {CreditOracleRegistry} from "./CreditOracleRegistry.sol";
import {CreditCollateralController} from "./CreditCollateralController.sol";
import {CreditLineMarket} from "./CreditLineMarket.sol";
import {CreditMathLib} from "./CreditMathLib.sol";

/// @title CreditLiquidationEngine
/// @notice Executes partial and full foreclosures across collateral escrows and socializes residual bad debt.
contract CreditLiquidationEngine {
    uint256 public constant BPS = 10_000;
    uint256 public constant WAD = 1e18;

    CreditAccessControl public immutable access;
    CreditOracleRegistry public immutable oracle;
    CreditCollateralController public immutable collateralController;
    CreditLineMarket public immutable market;

    uint256 public totalLiquidations;
    uint256 public totalDebtLiquidated;
    uint256 public totalBadDebtEvents;

    event PositionLiquidated(
        address indexed liquidator,
        address indexed borrower,
        address indexed collateral,
        uint256 repaidAssets,
        uint256 seizedAssets
    );

    constructor(
        address _access,
        address _oracle,
        address _collateralController,
        address _market
    ) {
        require(
            _access != address(0) && _oracle != address(0)
                && _collateralController != address(0) && _market != address(0),
            "ZERO_ADDR"
        );
        access = CreditAccessControl(_access);
        oracle = CreditOracleRegistry(_oracle);
        collateralController = CreditCollateralController(_collateralController);
        market = CreditLineMarket(_market);
    }

    function previewSeizeAssets(address collateral, uint256 repayAssets) public view returns (uint256) {
        uint256 bonusBps = collateralController.liquidationBonusFor(collateral);
        uint256 rewardValue18 = CreditMathLib.mulDivUp(repayAssets, BPS + bonusBps, BPS);
        uint256 price18 = oracle.getPrice18(collateral);
        uint8 dec = MockERC20(collateral).decimals();
        return CreditMathLib.fromValue18Up(rewardValue18, price18, dec);
    }

    function liquidate(address borrower, address collateral, uint256 repayAssets)
        external
        returns (uint256 actualRepaid, uint256 seizedAssets)
    {
        require(!access.globalPaused(), "PAUSED");
        require(borrower != address(0) && collateral != address(0), "ZERO_ADDR");
        require(repayAssets > 0, "ZERO_REPAY");

        market.accrueInterest();
        require(market.isForeclosable(borrower), "NOT_FORECLOSABLE");

        uint256 availableCol = collateralController.accountCollateralAssets(borrower, collateral);
        require(availableCol > 0, "NO_COLLATERAL");

        (actualRepaid,) = market.applyLiquidationRepayment(borrower, msg.sender, repayAssets);

        uint256 targetSeize = previewSeizeAssets(collateral, actualRepaid);
        uint256 boundedSeize = targetSeize > availableCol ? availableCol : targetSeize;
        (seizedAssets,) = collateralController.seizeCollateral(borrower, collateral, boundedSeize, msg.sender);

        totalLiquidations += 1;
        totalDebtLiquidated += actualRepaid;

        if (!collateralController.hasAnyLockedCollateral(borrower) && market.borrowSharesOf(borrower) > 0) {
            market.writeOffBadDebt(borrower);
            totalBadDebtEvents += 1;
        }

        emit PositionLiquidated(msg.sender, borrower, collateral, actualRepaid, seizedAssets);
    }

    function liquidateMultiCollateral(
        address borrower,
        address[] calldata collateralOrder,
        uint256 repayAssets
    ) external returns (uint256 actualRepaid, uint256 totalSeizedValue18) {
        require(!access.globalPaused(), "PAUSED");
        require(borrower != address(0) && collateralOrder.length > 0 && repayAssets > 0, "INVALID_ARGS");

        market.accrueInterest();
        require(market.isForeclosable(borrower), "NOT_FORECLOSABLE");

        (actualRepaid,) = market.applyLiquidationRepayment(borrower, msg.sender, repayAssets);
        uint256 remainingDebtValue = actualRepaid;

        for (uint256 i = 0; i < collateralOrder.length && remainingDebtValue > 0; i++) {
            (uint256 seizedVal18, uint256 debtCovered) = _seizeFromCollateral(
                borrower,
                collateralOrder[i],
                remainingDebtValue,
                msg.sender
            );
            totalSeizedValue18 += seizedVal18;
            remainingDebtValue = debtCovered >= remainingDebtValue ? 0 : remainingDebtValue - debtCovered;
        }

        totalLiquidations += 1;
        totalDebtLiquidated += actualRepaid;

        if (!collateralController.hasAnyLockedCollateral(borrower) && market.borrowSharesOf(borrower) > 0) {
            market.writeOffBadDebt(borrower);
            totalBadDebtEvents += 1;
        }
    }

    function _seizeFromCollateral(
        address borrower,
        address col,
        uint256 remainingDebtValue,
        address receiver
    ) internal returns (uint256 seizedVal18, uint256 debtCovered) {
        uint256 avail = collateralController.accountCollateralAssets(borrower, col);
        if (avail == 0) {
            return (0, 0);
        }
        uint256 bonusBps = collateralController.liquidationBonusFor(col);
        uint256 price18 = oracle.getPrice18(col);
        uint8 dec = MockERC20(col).decimals();
        uint256 rewardVal = CreditMathLib.mulDivUp(remainingDebtValue, BPS + bonusBps, BPS);
        uint256 wantAssets = CreditMathLib.fromValue18Up(rewardVal, price18, dec);
        uint256 seizeReq = wantAssets > avail ? avail : wantAssets;
        if (seizeReq == 0) {
            return (0, 0);
        }
        (uint256 seized,) = collateralController.seizeCollateral(borrower, col, seizeReq, receiver);
        seizedVal18 = CreditMathLib.toValue18Down(seized, price18, dec);
        debtCovered = CreditMathLib.mulDivDown(seizedVal18, BPS, BPS + bonusBps);
    }
}
