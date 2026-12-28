// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./InterestRateEngine.sol";
import "./LendingAccessControl.sol";
import "./LendingComplianceRegistry.sol";
import "./LendingMathLib.sol";
import "./LiquidationEngine.sol";
import "./MarketConfigRegistry.sol";
import "./MockERC20.sol";
import "./OracleHeartbeatAdapter.sol";

contract IsolatedLendingMarket {
    using LendingMathLib for uint256;

    uint256 public constant PRIMARY_RESERVE_ID = 1;

    MockERC20 public immutable collateralToken;
    MockERC20 public immutable debtToken;
    uint8 public immutable collDec;
    uint8 public immutable debtDec;

    LendingAccessControl public immutable accessControl;
    LendingComplianceRegistry public immutable compliance;
    MarketConfigRegistry public immutable configRegistry;
    OracleHeartbeatAdapter public immutable oracleAdapter;
    InterestRateEngine public immutable rateEngine;
    LiquidationEngine public immutable liquidationEngine;

    uint256 public totalCollateral;
    uint256 public idleDebtLiquidity;
    uint256 public totalBorrows;
    uint256 public totalBorrowShares;
    uint256 public totalIbSupplyShares;
    uint256 public totalInterestFreeSupply;
    uint256 public totalBadDebtWrittenOff;

    mapping(address => uint256) public collateralBalance;
    mapping(address => uint256) public borrowShares;
    mapping(address => uint256) public ibSupplyShares;
    mapping(address => uint256) public interestFreeSupply;

    event CollateralSupplied(address indexed caller, address indexed borrower, uint256 amount);
    event CollateralWithdrawn(address indexed borrower, address indexed receiver, uint256 amount);
    event LiquiditySupplied(address indexed supplier, uint256 amount, uint256 shares, bool interestBearing);
    event LiquidityWithdrawn(address indexed supplier, address indexed receiver, uint256 amount, bool interestBearing);
    event Borrowed(address indexed borrower, address indexed receiver, uint256 amount, uint256 sharesAdded);
    event Repaid(address indexed payer, address indexed borrower, uint256 amount, uint256 sharesBurned);
    event Liquidated(address indexed liquidator, address indexed borrower, uint256 debtRepaid, uint256 collSeized, uint256 badDebt);

    constructor(
        address collateralToken_,
        address debtToken_,
        address accessControl_,
        address compliance_,
        address configRegistry_,
        address oracleAdapter_,
        address rateEngine_,
        address liquidationEngine_
    ) {
        collateralToken = MockERC20(collateralToken_);
        debtToken = MockERC20(debtToken_);
        collDec = collateralToken.decimals();
        debtDec = debtToken.decimals();
        accessControl = LendingAccessControl(accessControl_);
        compliance = LendingComplianceRegistry(compliance_);
        configRegistry = MarketConfigRegistry(configRegistry_);
        oracleAdapter = OracleHeartbeatAdapter(oracleAdapter_);
        rateEngine = InterestRateEngine(rateEngine_);
        liquidationEngine = LiquidationEngine(liquidationEngine_);
    }

    function accrueInterest() public {
        (uint256 interestEarned, , ) = rateEngine.accrue(
            totalBorrows,
            totalIbSupplyShares,
            totalInterestFreeSupply,
            idleDebtLiquidity
        );
        if (interestEarned > 0) {
            totalBorrows += interestEarned;
        }
    }

    function debtOf(address borrower) public view returns (uint256) {
        uint256 shares = borrowShares[borrower];
        if (shares == 0 || totalBorrowShares == 0) return 0;
        return LendingMathLib.mulDivUp(shares, totalBorrows, totalBorrowShares);
    }

    function ibAssetsOf(address supplier) public view returns (uint256) {
        return LendingMathLib.wmulDown(ibSupplyShares[supplier], rateEngine.supplyExchangePriceWad());
    }

    function totalSupplierLiabilities() public view returns (uint256) {
        uint256 ibLiab = LendingMathLib.wmulDown(totalIbSupplyShares, rateEngine.supplyExchangePriceWad());
        return ibLiab + totalInterestFreeSupply;
    }

    function supplyLiquidity(uint256 amount, bool interestBearing) external returns (uint256 sharesOut) {
        accrueInterest();
        require(amount > 0, "ZERO_AMOUNT");
        require(compliance.checkAccount(msg.sender), "COMPLIANCE_BLOCKED");
        MarketConfigRegistry.ReserveConfig memory cfg = configRegistry.getReserve(PRIMARY_RESERVE_ID);
        require(cfg.status == MarketConfigRegistry.ReserveStatus.ACTIVE && !accessControl.paused(), "MARKET_PAUSED");

        require(debtToken.transferFrom(msg.sender, address(this), amount), "TRANSFER_FAIL");
        idleDebtLiquidity += amount;

        if (interestBearing) {
            uint256 exPrice = rateEngine.supplyExchangePriceWad();
            sharesOut = LendingMathLib.wdivDown(amount, exPrice);
            require(sharesOut > 0, "ZERO_SUPPLY_SHARES");
            ibSupplyShares[msg.sender] += sharesOut;
            totalIbSupplyShares += sharesOut;
        } else {
            interestFreeSupply[msg.sender] += amount;
            totalInterestFreeSupply += amount;
            sharesOut = amount;
        }
        emit LiquiditySupplied(msg.sender, amount, sharesOut, interestBearing);
    }

    function withdrawLiquidity(uint256 amount, address receiver, bool interestBearing) external returns (uint256 outAssets) {
        accrueInterest();
        require(receiver != address(0), "ZERO_RECEIVER");
        require(amount > 0, "ZERO_AMOUNT");

        if (interestBearing) {
            uint256 exPrice = rateEngine.supplyExchangePriceWad();
            uint256 sharesNeeded = LendingMathLib.wdivUp(amount, exPrice);
            require(ibSupplyShares[msg.sender] >= sharesNeeded, "INSUFFICIENT_IB_SHARES");
            ibSupplyShares[msg.sender] -= sharesNeeded;
            totalIbSupplyShares -= sharesNeeded;
            outAssets = amount;
        } else {
            require(interestFreeSupply[msg.sender] >= amount, "INSUFFICIENT_IF_BALANCE");
            interestFreeSupply[msg.sender] -= amount;
            totalInterestFreeSupply -= amount;
            outAssets = amount;
        }

        require(idleDebtLiquidity >= outAssets, "INSUFFICIENT_CASH");
        idleDebtLiquidity -= outAssets;
        require(debtToken.transfer(receiver, outAssets), "TRANSFER_FAIL");
        emit LiquidityWithdrawn(msg.sender, receiver, outAssets, interestBearing);
    }

    function supplyCollateral(address borrower, uint256 amount) external {
        accrueInterest();
        require(borrower != address(0) && amount > 0, "INVALID_COLL");
        require(compliance.checkAccount(borrower), "COMPLIANCE_BLOCKED");
        MarketConfigRegistry.ReserveConfig memory cfg = configRegistry.getReserve(PRIMARY_RESERVE_ID);
        bool isRestricted = cfg.status != MarketConfigRegistry.ReserveStatus.ACTIVE || accessControl.paused() || (totalCollateral + amount > cfg.collateralCap);
        if (isRestricted) {
            uint256 existingDebt = debtOf(borrower);
            require(existingDebt > 0, "NEW_DEPOSIT_BLOCKED");
            (uint256 cPrice, ) = _validatedPrice(address(collateralToken), cfg.maxOracleAge);
            (uint256 dPrice, ) = _validatedPrice(address(debtToken), cfg.maxOracleAge);
            uint256 debtUsd18 = LendingMathLib.wmulUp(LendingMathLib.scaleTo18(existingDebt, debtDec), dPrice);
            uint256 targetCollUsd18 = LendingMathLib.mulDivUp(debtUsd18, LendingMathLib.BPS, cfg.maxLtvBps);
            uint256 currentCollUsd18 = LendingMathLib.wmulDown(LendingMathLib.scaleTo18(collateralBalance[borrower], collDec), cPrice);
            require(currentCollUsd18 < targetCollUsd18, "ALREADY_AT_MAX_LTV");
            uint256 maxTopUpUsd18 = targetCollUsd18 - currentCollUsd18;
            uint256 maxTopUpColl = LendingMathLib.scaleFrom18Up(LendingMathLib.wdivUp(maxTopUpUsd18, cPrice), collDec);
            require(amount <= maxTopUpColl, "EXCEEDS_RESCUE_TOPUP");
        }

        require(collateralToken.transferFrom(msg.sender, address(this), amount), "TRANSFER_FAIL");
        collateralBalance[borrower] += amount;
        totalCollateral += amount;
        emit CollateralSupplied(msg.sender, borrower, amount);
    }

    function withdrawCollateral(uint256 amount, address receiver) external {
        accrueInterest();
        require(receiver != address(0) && amount > 0, "INVALID_WITHDRAW");
        require(collateralBalance[msg.sender] >= amount, "INSUFFICIENT_COLL");

        collateralBalance[msg.sender] -= amount;
        totalCollateral -= amount;

        uint256 currentDebt = debtOf(msg.sender);
        if (currentDebt > 0) {
            MarketConfigRegistry.ReserveConfig memory cfg = configRegistry.getReserve(PRIMARY_RESERVE_ID);
            require(_isHealthyAtMaxLtv(msg.sender, currentDebt, cfg), "LTV_BREACHED");
        }

        require(collateralToken.transfer(receiver, amount), "TRANSFER_FAIL");
        emit CollateralWithdrawn(msg.sender, receiver, amount);
    }

    function borrow(uint256 amount, address receiver) external {
        accrueInterest();
        require(receiver != address(0) && amount > 0, "INVALID_BORROW");
        require(compliance.checkAccount(msg.sender), "COMPLIANCE_BLOCKED");

        MarketConfigRegistry.ReserveConfig memory cfg = configRegistry.getReserve(PRIMARY_RESERVE_ID);
        require(cfg.status == MarketConfigRegistry.ReserveStatus.ACTIVE && !accessControl.paused(), "MARKET_PAUSED");
        require(idleDebtLiquidity >= amount, "INSUFFICIENT_CASH");

        uint256 poolLiquidity = idleDebtLiquidity + totalBorrows;
        uint256 nextBorrows = totalBorrows + amount;
        require(nextBorrows * LendingMathLib.BPS <= poolLiquidity * cfg.maxUtilizationBps, "MAX_UTILIZATION_EXCEEDED");

        uint256 addedShares = totalBorrowShares == 0 || totalBorrows == 0
            ? amount
            : LendingMathLib.mulDivUp(amount, totalBorrowShares, totalBorrows);
        require(addedShares > 0, "ZERO_BORROW_SHARES");

        borrowShares[msg.sender] += addedShares;
        totalBorrowShares += addedShares;
        totalBorrows += amount;
        idleDebtLiquidity -= amount;

        require(_isHealthyAtMaxLtv(msg.sender, debtOf(msg.sender), cfg), "LTV_BREACHED");
        require(debtToken.transfer(receiver, amount), "TRANSFER_FAIL");
        emit Borrowed(msg.sender, receiver, amount, addedShares);
    }

    function repay(address borrower, uint256 amount) external returns (uint256 repaid) {
        accrueInterest();
        require(borrower != address(0) && amount > 0, "INVALID_REPAY");
        uint256 currentDebt = debtOf(borrower);
        require(currentDebt > 0, "NO_DEBT");

        repaid = amount > currentDebt ? currentDebt : amount;
        uint256 sharesBurned = repaid == currentDebt
            ? borrowShares[borrower]
            : LendingMathLib.mulDivDown(repaid, totalBorrowShares, totalBorrows);
        if (sharesBurned > borrowShares[borrower]) sharesBurned = borrowShares[borrower];

        require(debtToken.transferFrom(msg.sender, address(this), repaid), "TRANSFER_FAIL");
        borrowShares[borrower] -= sharesBurned;
        totalBorrowShares -= sharesBurned;
        totalBorrows = totalBorrows > repaid ? totalBorrows - repaid : 0;
        idleDebtLiquidity += repaid;
        emit Repaid(msg.sender, borrower, repaid, sharesBurned);
    }

    function liquidate(address borrower, uint256 requestedRepay, address collateralReceiver) external returns (uint256 seized) {
        accrueInterest();
        require(borrower != address(0) && collateralReceiver != address(0), "ZERO_ADDR");
        MarketConfigRegistry.ReserveConfig memory cfg = configRegistry.getReserve(PRIMARY_RESERVE_ID);
        (uint256 cPrice, ) = _validatedPrice(address(collateralToken), cfg.maxOracleAge);
        (uint256 dPrice, ) = _validatedPrice(address(debtToken), cfg.maxOracleAge);

        uint256 currentDebt = debtOf(borrower);
        LiquidationEngine.LiquidationQuote memory q = liquidationEngine.quoteLiquidation(
            LiquidationEngine.LiquidationParams({
                borrowerDebt: currentDebt,
                borrowerColl: collateralBalance[borrower],
                requestedRepay: requestedRepay,
                collPrice18: cPrice,
                debtPrice18: dPrice,
                collDec: collDec,
                debtDec: debtDec,
                liqThresholdBps: cfg.liqThresholdBps,
                liqBonusBps: cfg.liqBonusBps,
                closeFactorBps: cfg.closeFactorBps
            })
        );

        if (q.actualRepayDebt > 0) {
            require(debtToken.transferFrom(msg.sender, address(this), q.actualRepayDebt), "REPAY_PULL_FAIL");
            idleDebtLiquidity += q.actualRepayDebt;
        }

        uint256 totalDebtCleared = q.actualRepayDebt + q.badDebtToWriteOff;
        uint256 sharesCleared = totalDebtCleared >= currentDebt
            ? borrowShares[borrower]
            : LendingMathLib.mulDivDown(totalDebtCleared, totalBorrowShares, totalBorrows);
        if (sharesCleared > borrowShares[borrower]) sharesCleared = borrowShares[borrower];

        borrowShares[borrower] -= sharesCleared;
        totalBorrowShares -= sharesCleared;
        totalBorrows = totalBorrows > totalDebtCleared ? totalBorrows - totalDebtCleared : 0;
        totalBadDebtWrittenOff += q.badDebtToWriteOff;

        collateralBalance[borrower] -= q.seizedCollateral;
        totalCollateral -= q.seizedCollateral;
        seized = q.seizedCollateral;
        if (seized > 0) {
            require(collateralToken.transfer(collateralReceiver, seized), "SEIZE_TRANSFER_FAIL");
        }
        emit Liquidated(msg.sender, borrower, q.actualRepayDebt, seized, q.badDebtToWriteOff);
    }

    function _validatedPrice(address token, uint256 maxAge) internal view returns (uint256 price, uint256 ts) {
        (price, ts) = oracleAdapter.getPriceWithTimestamp(token);
        require(price > 0 && ts <= block.timestamp && block.timestamp - ts <= maxAge, "MARKET_ORACLE_STALE");
    }

    function _isHealthyAtMaxLtv(
        address borrower,
        uint256 currentDebt,
        MarketConfigRegistry.ReserveConfig memory cfg
    ) internal view returns (bool) {
        if (currentDebt == 0) return true;
        (uint256 cPrice, ) = _validatedPrice(address(collateralToken), cfg.maxOracleAge);
        (uint256 dPrice, ) = _validatedPrice(address(debtToken), cfg.maxOracleAge);
        uint256 collUsd18 = LendingMathLib.wmulDown(LendingMathLib.scaleTo18(collateralBalance[borrower], collDec), cPrice);
        uint256 debtUsd18 = LendingMathLib.wmulUp(LendingMathLib.scaleTo18(currentDebt, debtDec), dPrice);
        return debtUsd18 <= LendingMathLib.bpsMulDown(collUsd18, cfg.maxLtvBps);
    }
}
