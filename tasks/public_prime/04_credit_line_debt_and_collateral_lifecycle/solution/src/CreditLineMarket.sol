// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {CreditAccessControl} from "./CreditAccessControl.sol";
import {CreditDebtToken} from "./CreditDebtToken.sol";
import {CreditInterestModel} from "./CreditInterestModel.sol";
import {CreditCollateralController} from "./CreditCollateralController.sol";
import {CreditMathLib} from "./CreditMathLib.sol";

/// @title CreditLineMarket
/// @notice Isolated collateralized credit-line market with share-based debt accounting, fee minting, revocation scheduling, and account rotation.
contract CreditLineMarket {
    uint256 public constant BPS = 10_000;
    uint256 public constant WAD = 1e18;

    CreditAccessControl public immutable access;
    CreditDebtToken public immutable debtToken;
    CreditInterestModel public immutable interestModel;
    CreditCollateralController public immutable collateralController;

    address public feeRecipient;
    address public liquidationEngine;
    address public creditAccount;

    uint256 public creditLimit;
    uint256 public maxLtvBps;
    uint256 public foreclosureLtvBps;

    uint256 public totalBorrowedAssets;
    uint256 public totalBorrowedShares;
    uint256 public pendingFees;
    uint256 public lastAccrualTimestamp;

    uint256 public revokeAt;
    bool public revoked;

    mapping(address => uint256) public borrowSharesOf;
    mapping(address => uint256) public carryoverFeeOf;
    mapping(address => uint256) public lastFeeRefreshOf;

    event InterestAccrued(uint256 interestAdded, uint256 totalBorrowedAssets, uint256 pendingFees);
    event Borrowed(address indexed account, address indexed receiver, uint256 assets, uint256 shares);
    event Repaid(address indexed payer, address indexed account, uint256 burnedAssets, uint256 repaidShares);
    event PendingFeesClaimed(address indexed recipient, uint256 amount);
    event RevocationScheduled(uint256 revokeAt);
    event RevocationFinalized(uint256 timestamp);
    event CreditAccountRotated(address indexed previousAccount, address indexed nextAccount);
    event BadDebtWrittenOff(address indexed account, uint256 debtAssetsCleared, uint256 sharesCleared);

    modifier onlyAdmin() {
        require(msg.sender == access.admin(), "ONLY_ADMIN");
        _;
    }

    modifier onlyLiquidationEngine() {
        require(msg.sender == liquidationEngine, "ONLY_LIQUIDATION_ENGINE");
        _;
    }

    constructor(
        address _access,
        address _debtToken,
        address _interestModel,
        address _collateralController,
        address _feeRecipient,
        address _creditAccount,
        uint256 _creditLimit,
        uint256 _maxLtvBps,
        uint256 _foreclosureLtvBps
    ) {
        require(
            _access != address(0) && _debtToken != address(0) && _interestModel != address(0)
                && _collateralController != address(0) && _feeRecipient != address(0)
                && _creditAccount != address(0),
            "ZERO_ADDR"
        );
        require(_creditLimit > 0, "ZERO_LIMIT");
        require(_maxLtvBps > 0 && _maxLtvBps < _foreclosureLtvBps && _foreclosureLtvBps < BPS, "INVALID_LTV");

        access = CreditAccessControl(_access);
        debtToken = CreditDebtToken(_debtToken);
        interestModel = CreditInterestModel(_interestModel);
        collateralController = CreditCollateralController(_collateralController);
        feeRecipient = _feeRecipient;
        creditAccount = _creditAccount;
        creditLimit = _creditLimit;
        maxLtvBps = _maxLtvBps;
        foreclosureLtvBps = _foreclosureLtvBps;
        lastAccrualTimestamp = block.timestamp;
    }

    function setLiquidationEngine(address _liquidationEngine) external onlyAdmin {
        require(_liquidationEngine != address(0), "ZERO_LIQUIDATOR");
        liquidationEngine = _liquidationEngine;
    }

    function setRiskParams(uint256 _creditLimit, uint256 _maxLtvBps, uint256 _foreclosureLtvBps) external onlyAdmin {
        require(_creditLimit > 0, "ZERO_LIMIT");
        require(_maxLtvBps > 0 && _maxLtvBps < _foreclosureLtvBps && _foreclosureLtvBps < BPS, "INVALID_LTV");
        creditLimit = _creditLimit;
        maxLtvBps = _maxLtvBps;
        foreclosureLtvBps = _foreclosureLtvBps;
    }

    function accrueInterest() public returns (uint256 interest) {
        uint256 elapsed = block.timestamp - lastAccrualTimestamp;
        if (elapsed == 0) {
            return 0;
        }
        lastAccrualTimestamp = block.timestamp;
        if (totalBorrowedAssets == 0) {
            return 0;
        }
        uint256 utilBps = CreditMathLib.utilizationBps(totalBorrowedAssets, creditLimit);
        interest = interestModel.computeAccruedInterest(totalBorrowedAssets, elapsed, utilBps);
        if (interest > 0) {
            totalBorrowedAssets += interest;
            pendingFees += interest;
            emit InterestAccrued(interest, totalBorrowedAssets, pendingFees);
        }
    }

    function scheduleRevocation(uint256 _revokeAt) external onlyAdmin {
        require(!revoked, "ALREADY_REVOKED");
        require(_revokeAt > block.timestamp, "INVALID_REVOKE_TIME");
        revokeAt = _revokeAt;
        emit RevocationScheduled(_revokeAt);
    }

    function finalizeRevocation() external {
        require(!revoked, "ALREADY_REVOKED");
        require(revokeAt != 0 && block.timestamp >= revokeAt, "REVOKE_NOT_REACHED");
        revoked = true;
        emit RevocationFinalized(block.timestamp);
    }

    function rotateCreditAccount(address nextAccount) external onlyAdmin {
        require(nextAccount != address(0) && nextAccount != creditAccount, "INVALID_NEXT_ACCOUNT");
        address prev = creditAccount;
        require(borrowSharesOf[prev] == 0, "POSITION_HAS_DEBT");
        require(!collateralController.hasAnyLockedCollateral(prev), "POSITION_HAS_COLLATERAL");

        creditAccount = nextAccount;
        revoked = false;
        revokeAt = 0;
        emit CreditAccountRotated(prev, nextAccount);
    }

    function borrow(uint256 amount, address receiver) external returns (uint256 sharesMinted) {
        require(!access.globalPaused(), "PAUSED");
        require(!revoked, "CREDIT_LINE_REVOKED");
        require(revokeAt == 0 || block.timestamp < revokeAt, "REVOKE_WINDOW_PASSED");
        require(msg.sender == creditAccount, "ONLY_CREDIT_ACCOUNT");
        require(amount > 0 && receiver != address(0), "INVALID_BORROW");

        accrueInterest();
        require(totalBorrowedAssets + amount <= creditLimit, "CREDIT_LIMIT_EXCEEDED");

        sharesMinted = CreditMathLib.convertToDebtSharesUp(amount, totalBorrowedAssets, totalBorrowedShares);
        require(sharesMinted > 0, "ZERO_SHARES");

        totalBorrowedAssets += amount;
        totalBorrowedShares += sharesMinted;
        borrowSharesOf[msg.sender] += sharesMinted;
        if (lastFeeRefreshOf[msg.sender] == 0) {
            lastFeeRefreshOf[msg.sender] = block.timestamp;
        }

        require(_isHealthyAtLtv(msg.sender, maxLtvBps), "INSUFFICIENT_COLLATERAL");
        debtToken.mint(receiver, amount);
        emit Borrowed(msg.sender, receiver, amount, sharesMinted);
    }

    function repay(uint256 assetsIn, uint256 sharesIn, address account)
        external
        returns (uint256 burnedAssets, uint256 repaidShares)
    {
        require(!access.globalPaused(), "PAUSED");
        require(account != address(0), "ZERO_ACCOUNT");
        require((assetsIn > 0) != (sharesIn > 0), "INVALID_REPAY_ARGS");

        accrueInterest();

        uint256 acctShares = borrowSharesOf[account];
        require(acctShares > 0, "NO_DEBT");

        if (sharesIn > 0) {
            repaidShares = sharesIn > acctShares ? acctShares : sharesIn;
            burnedAssets = CreditMathLib.convertToDebtAssetsUp(
                repaidShares,
                totalBorrowedAssets,
                totalBorrowedShares
            );
            if (burnedAssets >= totalBorrowedAssets) {
                burnedAssets = totalBorrowedAssets;
                if (acctShares == totalBorrowedShares) {
                    repaidShares = acctShares;
                }
            }
        } else {
            burnedAssets = assetsIn;
            uint256 maxAccountAssets = accountDebtAssets(account);
            if (burnedAssets >= maxAccountAssets) {
                burnedAssets = maxAccountAssets;
                repaidShares = acctShares;
            } else {
                repaidShares = CreditMathLib.convertToDebtSharesDown(
                    burnedAssets,
                    totalBorrowedAssets,
                    totalBorrowedShares
                );
                require(repaidShares > 0, "REPAY_TOO_SMALL");
            }
            if (burnedAssets >= totalBorrowedAssets) {
                burnedAssets = totalBorrowedAssets;
                if (acctShares == totalBorrowedShares) {
                    repaidShares = acctShares;
                }
            }
        }

        require(burnedAssets > 0 && repaidShares > 0, "ZERO_REPAY");
        if (burnedAssets == totalBorrowedAssets) {
            require(repaidShares == totalBorrowedShares, "TERMINAL_SHARES_REMAIN");
        }

        totalBorrowedAssets -= burnedAssets;
        totalBorrowedShares -= repaidShares;
        borrowSharesOf[account] = acctShares - repaidShares;

        if (borrowSharesOf[account] == 0) {
            carryoverFeeOf[account] = 0;
            lastFeeRefreshOf[account] = 0;
        } else {
            _refreshCarryoverFee(account);
        }

        _burnWithFeeStaging(msg.sender, burnedAssets);
        _mintAvailablePendingFees();
        emit Repaid(msg.sender, account, burnedAssets, repaidShares);
    }

    function claimPendingFees() external returns (uint256 minted) {
        accrueInterest();
        minted = CreditMathLib.min(pendingFees, debtToken.availableMintHeadroom(address(this)));
        require(minted > 0, "NO_CLAIMABLE_FEES");
        pendingFees -= minted;
        debtToken.mint(feeRecipient, minted);
        emit PendingFeesClaimed(feeRecipient, minted);
    }

    function applyLiquidationRepayment(address borrower, address payer, uint256 repayAssets)
        external
        onlyLiquidationEngine
        returns (uint256 actualRepaid, uint256 sharesBurned)
    {
        accrueInterest();
        uint256 acctShares = borrowSharesOf[borrower];
        require(acctShares > 0 && repayAssets > 0, "INVALID_LIQ_REPAY");

        uint256 acctDebt = accountDebtAssets(borrower);
        if (repayAssets >= acctDebt) {
            actualRepaid = acctDebt;
            sharesBurned = acctShares;
        } else {
            actualRepaid = repayAssets;
            sharesBurned = CreditMathLib.convertToDebtSharesDown(
                actualRepaid,
                totalBorrowedAssets,
                totalBorrowedShares
            );
            require(sharesBurned > 0, "REPAY_TOO_SMALL");
        }

        if (actualRepaid >= totalBorrowedAssets) {
            actualRepaid = totalBorrowedAssets;
            if (acctShares == totalBorrowedShares) {
                sharesBurned = acctShares;
            }
        }

        totalBorrowedAssets -= actualRepaid;
        totalBorrowedShares -= sharesBurned;
        borrowSharesOf[borrower] = acctShares - sharesBurned;

        if (borrowSharesOf[borrower] == 0) {
            carryoverFeeOf[borrower] = 0;
            lastFeeRefreshOf[borrower] = 0;
        }

        _burnWithFeeStaging(payer, actualRepaid);
        _mintAvailablePendingFees();
        emit Repaid(payer, borrower, actualRepaid, sharesBurned);
    }

    function writeOffBadDebt(address borrower) external onlyLiquidationEngine {
        uint256 remainingShares = borrowSharesOf[borrower];
        if (remainingShares == 0) {
            return;
        }
        uint256 remainingAssets = accountDebtAssets(borrower);
        uint256 clearAssets = remainingAssets > totalBorrowedAssets ? totalBorrowedAssets : remainingAssets;
        totalBorrowedAssets -= clearAssets;
        totalBorrowedShares -= remainingShares;
        borrowSharesOf[borrower] = 0;
        carryoverFeeOf[borrower] = 0;
        lastFeeRefreshOf[borrower] = 0;
        emit BadDebtWrittenOff(borrower, clearAssets, remainingShares);
    }

    function accountDebtAssets(address account) public view returns (uint256) {
        uint256 shares = borrowSharesOf[account];
        if (shares == 0) {
            return 0;
        }
        return CreditMathLib.convertToDebtAssetsUp(shares, totalBorrowedAssets, totalBorrowedShares);
    }

    function healthFactorWad(address account) public view returns (uint256) {
        uint256 debt = accountDebtAssets(account);
        if (debt == 0) {
            return type(uint256).max;
        }
        uint256 colVal = collateralController.totalCollateralValue18(account);
        return CreditMathLib.healthFactorWad(colVal, foreclosureLtvBps, debt);
    }

    function isAccountHealthyForWithdrawal(address account) external view returns (bool) {
        return _isHealthyAtLtv(account, maxLtvBps);
    }

    function isForeclosable(address account) external view returns (bool) {
        uint256 debt = accountDebtAssets(account);
        if (debt == 0) {
            return false;
        }
        uint256 colVal = collateralController.totalCollateralValue18(account);
        uint256 threshold = CreditMathLib.mulDivDown(colVal, foreclosureLtvBps, BPS);
        return debt > threshold || carryoverFeeOf[account] > 0;
    }

    function _isHealthyAtLtv(address account, uint256 ltvBps) internal view returns (bool) {
        uint256 debt = accountDebtAssets(account);
        if (debt == 0) {
            return true;
        }
        uint256 colVal = collateralController.totalCollateralValue18(account);
        uint256 maxDebt = CreditMathLib.mulDivDown(colVal, ltvBps, BPS);
        return debt <= maxDebt;
    }

    function _refreshCarryoverFee(address account) internal {
        uint256 acctShares = borrowSharesOf[account];
        if (acctShares == 0) {
            return;
        }
        uint256 prevTs = lastFeeRefreshOf[account];
        if (prevTs == 0 || block.timestamp <= prevTs) {
            lastFeeRefreshOf[account] = block.timestamp;
            return;
        }
        uint256 elapsed = block.timestamp - prevTs;
        uint256 debt = accountDebtAssets(account);
        uint256 fee = interestModel.computeCarryoverFeeUp(debt, elapsed);
        if (fee > 0) {
            carryoverFeeOf[account] += fee;
        }
        lastFeeRefreshOf[account] = block.timestamp;
    }

    function _burnWithFeeStaging(address payer, uint256 amount) internal {
        uint256 remaining = amount;
        while (remaining > 0) {
            uint256 mintedNow = debtToken.marketMinted(address(this));
            if (mintedNow > 0) {
                uint256 burnStep = CreditMathLib.min(remaining, mintedNow);
                debtToken.burnFrom(payer, burnStep);
                remaining -= burnStep;
            }
            if (remaining > 0) {
                uint256 headroom = debtToken.availableMintHeadroom(address(this));
                uint256 mintStep = CreditMathLib.min(pendingFees, headroom);
                require(mintStep > 0, "NO_FEE_MINT_CAPACITY");
                pendingFees -= mintStep;
                debtToken.mint(feeRecipient, mintStep);
            }
        }
    }

    function _mintAvailablePendingFees() internal {
        uint256 headroom = debtToken.availableMintHeadroom(address(this));
        uint256 toMint = CreditMathLib.min(pendingFees, headroom);
        if (toMint > 0) {
            pendingFees -= toMint;
            debtToken.mint(feeRecipient, toMint);
        }
    }
}
