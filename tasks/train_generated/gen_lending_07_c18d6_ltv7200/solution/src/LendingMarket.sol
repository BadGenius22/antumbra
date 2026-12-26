// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {IPriceOracle} from "./MockOracle.sol";
import {MarketAccessControl} from "./MarketAccessControl.sol";
import {InterestRateLib} from "./InterestRateLib.sol";
import {CollateralVault} from "./CollateralVault.sol";

/// @title LendingMarket
/// @notice Isolated collateralized lending pool with linear borrow-index accrual, liquidation, and reserves.
contract LendingMarket {
    uint256 public constant WAD = 1e18;
    uint256 public constant BPS = 10_000;

    MockERC20 public immutable collateral;
    MockERC20 public immutable debtToken;
    IPriceOracle public immutable oracle;
    CollateralVault public immutable collateralVault;
    MarketAccessControl public immutable access;

    uint256 public immutable ltvBps;
    uint256 public immutable liqBonusBps;
    uint256 public immutable aprBps;
    uint256 public immutable reserveFactorBps;

    uint256 public borrowIndex;
    uint256 public lastAccrualTime;
    uint256 public totalSupplied;
    uint256 public totalScaledBorrows;
    uint256 public protocolReserves;
    uint256 public totalBadDebt;

    mapping(address => uint256) public suppliedOf;
    mapping(address => uint256) public scaledDebtOf;

    event LiquiditySupplied(address indexed lender, uint256 amount);
    event LiquidityWithdrawn(address indexed lender, uint256 amount);
    event Borrowed(address indexed borrower, uint256 amount);
    event Repaid(address indexed payer, address indexed borrower, uint256 amount);
    event Liquidated(
        address indexed liquidator,
        address indexed borrower,
        uint256 repaid,
        uint256 seized,
        uint256 badDebt
    );
    event ReservesWithdrawn(address indexed to, uint256 amount);

    modifier onlyOwner() {
        require(msg.sender == access.owner(), "ONLY_OWNER");
        _;
    }

    constructor(
        address _collateral,
        address _debtToken,
        address _oracle,
        address _collateralVault,
        address _access,
        uint256 _ltvBps,
        uint256 _liqBonusBps,
        uint256 _aprBps,
        uint256 _reserveFactorBps
    ) {
        require(
            _collateral != address(0) && _debtToken != address(0) && _oracle != address(0)
                && _collateralVault != address(0) && _access != address(0),
            "ZERO_ADDR"
        );
        require(_ltvBps > 0 && _ltvBps < BPS, "INVALID_LTV");
        collateral = MockERC20(_collateral);
        debtToken = MockERC20(_debtToken);
        oracle = IPriceOracle(_oracle);
        collateralVault = CollateralVault(_collateralVault);
        access = MarketAccessControl(_access);
        ltvBps = _ltvBps;
        liqBonusBps = _liqBonusBps;
        aprBps = _aprBps;
        reserveFactorBps = _reserveFactorBps;
        borrowIndex = WAD;
        lastAccrualTime = block.timestamp;
    }

    function accrueInterest() public {
        uint256 elapsed = block.timestamp > lastAccrualTime ? block.timestamp - lastAccrualTime : 0;
        if (elapsed == 0) return;
        uint256 prevIndex = borrowIndex;
        uint256 nextIndex = InterestRateLib.nextBorrowIndex(prevIndex, aprBps, elapsed);
        if (nextIndex > prevIndex && totalScaledBorrows > 0) {
            uint256 prevTotalDebt = InterestRateLib.toUnderlyingUp(totalScaledBorrows, prevIndex);
            uint256 nextTotalDebt = InterestRateLib.toUnderlyingUp(totalScaledBorrows, nextIndex);
            uint256 interestEarned = nextTotalDebt > prevTotalDebt ? nextTotalDebt - prevTotalDebt : 0;
            uint256 reserveCut = (interestEarned * reserveFactorBps) / BPS;
            protocolReserves += reserveCut;
        }
        borrowIndex = nextIndex;
        lastAccrualTime = block.timestamp;
    }

    function supplyLiquidity(uint256 amount) external {
        require(amount > 0, "ZERO_AMOUNT");
        accrueInterest();
        require(debtToken.transferFrom(msg.sender, address(this), amount), "SUPPLY_FAILED");
        suppliedOf[msg.sender] += amount;
        totalSupplied += amount;
        emit LiquiditySupplied(msg.sender, amount);
    }

    function withdrawLiquidity(uint256 amount) external {
        require(amount > 0 && suppliedOf[msg.sender] >= amount, "INSUFFICIENT_SUPPLY");
        accrueInterest();
        uint256 cash = debtToken.balanceOf(address(this));
        require(cash >= protocolReserves + amount, "INSUFFICIENT_LIQUIDITY");
        suppliedOf[msg.sender] -= amount;
        totalSupplied -= amount;
        require(debtToken.transfer(msg.sender, amount), "WITHDRAW_FAILED");
        emit LiquidityWithdrawn(msg.sender, amount);
    }

    function depositCollateral(uint256 amount) external {
        collateralVault.depositFor(msg.sender, msg.sender, amount);
    }

    function depositCollateralFor(address user, uint256 amount) external {
        require(user != address(0), "ZERO_USER");
        collateralVault.depositFor(msg.sender, user, amount);
    }

    function withdrawCollateral(uint256 amount) external {
        accrueInterest();
        collateralVault.withdrawFor(msg.sender, msg.sender, amount);
        require(_isHealthy(msg.sender), "UNDERCOLLATERALIZED");
    }

    function borrow(uint256 amount) external {
        _borrowFor(msg.sender, msg.sender, amount);
    }

    function borrowFor(address borrower, address receiver, uint256 amount) external {
        require(msg.sender == borrower, "ONLY_BORROWER");
        _borrowFor(borrower, receiver, amount);
    }

    function _borrowFor(address borrower, address receiver, uint256 amount) internal {
        require(!access.borrowPaused(), "BORROW_PAUSED");
        require(amount > 0, "ZERO_AMOUNT");
        accrueInterest();
        uint256 cash = debtToken.balanceOf(address(this));
        require(cash >= protocolReserves + amount, "INSUFFICIENT_LIQUIDITY");

        uint256 addScaled = InterestRateLib.toScaledUp(amount, borrowIndex);
        scaledDebtOf[borrower] += addScaled;
        totalScaledBorrows += addScaled;
        require(_isHealthy(borrower), "UNDERCOLLATERALIZED");

        require(debtToken.transfer(receiver, amount), "BORROW_SEND_FAILED");
        emit Borrowed(borrower, amount);
    }

    function repay(address borrower, uint256 amount) external returns (uint256 actualRepay) {
        require(borrower != address(0) && amount > 0, "INVALID_REPAY");
        accrueInterest();
        uint256 debt = debtBalanceOf(borrower);
        require(debt > 0, "NO_DEBT");
        actualRepay = amount > debt ? debt : amount;
        require(debtToken.transferFrom(msg.sender, address(this), actualRepay), "REPAY_PULL_FAILED");
        _reduceBorrow(borrower, actualRepay);
        emit Repaid(msg.sender, borrower, actualRepay);
    }

    function liquidate(address borrower, uint256 repayAmount)
        external
        returns (uint256 repaid, uint256 seized)
    {
        require(borrower != address(0) && repayAmount > 0, "INVALID_LIQ");
        accrueInterest();
        require(!_isHealthy(borrower), "POSITION_HEALTHY");
        uint256 debt = debtBalanceOf(borrower);
        require(debt > 0, "NO_DEBT");

        uint256 actualRepay = repayAmount > debt ? debt : repayAmount;
        uint256 seizeAmount = _seizeForRepay(actualRepay);
        uint256 borrowerCol = collateralVault.collateralOf(borrower);
        require(borrowerCol > 0, "NO_COLLATERAL");

        uint256 badDebtWrittenOff = 0;
        if (seizeAmount >= borrowerCol) {
            seizeAmount = borrowerCol;
            uint256 backedRepay = _repayForSeize(borrowerCol);
            if (backedRepay < actualRepay) {
                actualRepay = backedRepay;
            }
            if (actualRepay > 0) {
                require(debtToken.transferFrom(msg.sender, address(this), actualRepay), "REPAY_PULL_FAILED");
            }
            badDebtWrittenOff = debt > actualRepay ? debt - actualRepay : 0;
            uint256 oldScaled = scaledDebtOf[borrower];
            scaledDebtOf[borrower] = 0;
            totalScaledBorrows -= oldScaled;
            totalBadDebt += badDebtWrittenOff;
        } else {
            require(seizeAmount > 0, "ZERO_SEIZE");
            require(debtToken.transferFrom(msg.sender, address(this), actualRepay), "REPAY_PULL_FAILED");
            _reduceBorrow(borrower, actualRepay);
        }

        collateralVault.seize(borrower, msg.sender, seizeAmount);
        emit Liquidated(msg.sender, borrower, actualRepay, seizeAmount, badDebtWrittenOff);
        return (actualRepay, seizeAmount);
    }

    function withdrawReserves(address to) external onlyOwner returns (uint256 swept) {
        require(to != address(0), "ZERO_TO");
        accrueInterest();
        swept = protocolReserves;
        require(swept > 0, "NO_RESERVES");
        require(debtToken.balanceOf(address(this)) >= swept, "INSUFFICIENT_CASH");
        protocolReserves = 0;
        require(debtToken.transfer(to, swept), "RESERVE_SEND_FAILED");
        emit ReservesWithdrawn(to, swept);
    }

    function debtBalanceOf(address borrower) public view returns (uint256) {
        return InterestRateLib.toUnderlyingUp(scaledDebtOf[borrower], borrowIndex);
    }

    function healthFactor(address borrower) public view returns (uint256) {
        uint256 debt = debtBalanceOf(borrower);
        if (debt == 0) return type(uint256).max;
        uint256 colUsd18 = _collateralValueUsd18(collateralVault.collateralOf(borrower));
        uint256 maxBorrowUsd18 = (colUsd18 * ltvBps) / BPS;
        uint256 debtUsd18 = _debtValueUsd18(debt);
        if (debtUsd18 == 0) return type(uint256).max;
        return (maxBorrowUsd18 * WAD) / debtUsd18;
    }

    function _isHealthy(address borrower) internal view returns (bool) {
        return healthFactor(borrower) >= WAD;
    }

    function _reduceBorrow(address borrower, uint256 amount) internal {
        uint256 debt = debtBalanceOf(borrower);
        uint256 oldScaled = scaledDebtOf[borrower];
        if (amount >= debt) {
            scaledDebtOf[borrower] = 0;
            totalScaledBorrows -= oldScaled;
        } else {
            uint256 subScaled = InterestRateLib.toScaledDown(amount, borrowIndex);
            if (subScaled > oldScaled) subScaled = oldScaled;
            scaledDebtOf[borrower] = oldScaled - subScaled;
            totalScaledBorrows -= subScaled;
        }
    }

    function _collateralValueUsd18(uint256 colAmount) internal view returns (uint256) {
        uint256 px = oracle.price18(address(collateral));
        require(px > 0, "INVALID_COL_PRICE");
        uint8 dec = collateral.decimals();
        return (colAmount * px) / (10 ** dec);
    }

    function _debtValueUsd18(uint256 debtAmount) internal view returns (uint256) {
        uint256 px = oracle.price18(address(debtToken));
        require(px > 0, "INVALID_DEBT_PRICE");
        uint8 dec = debtToken.decimals();
        return (debtAmount * px) / (10 ** dec);
    }

    function _seizeForRepay(uint256 repayAmount) internal view returns (uint256) {
        uint256 colPx = oracle.price18(address(collateral));
        require(colPx > 0, "INVALID_COL_PRICE");
        uint256 repayUsd18 = _debtValueUsd18(repayAmount);
        uint256 seizeUsd18 = (repayUsd18 * (BPS + liqBonusBps)) / BPS;
        uint8 colDec = collateral.decimals();
        return (seizeUsd18 * (10 ** colDec)) / colPx;
    }

    function _repayForSeize(uint256 colAmount) internal view returns (uint256) {
        uint256 debtPx = oracle.price18(address(debtToken));
        require(debtPx > 0, "INVALID_DEBT_PRICE");
        uint256 colUsd18 = _collateralValueUsd18(colAmount);
        uint256 maxRepayUsd18 = (colUsd18 * BPS) / (BPS + liqBonusBps);
        uint8 debtDec = debtToken.decimals();
        return (maxRepayUsd18 * (10 ** debtDec)) / debtPx;
    }
}
