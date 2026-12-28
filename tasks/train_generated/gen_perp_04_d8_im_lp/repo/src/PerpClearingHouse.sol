// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./BackstopLiquidityVault.sol";
import "./FundingRateTracker.sol";
import "./InsuranceFundBackstop.sol";
import "./MarginRiskValidator.sol";
import "./MarkPriceOracleGuard.sol";
import "./MockERC20.sol";
import "./PerpAccessControl.sol";
import "./PerpComplianceRegistry.sol";
import "./PerpMathLib.sol";

contract PerpClearingHouse {
    using PerpMathLib for uint256;

    struct Position {
        int256 size18;
        uint256 entryPrice18;
        uint256 margin;
        int256 entryFundingIndex;
    }

    struct DelayedOrder {
        address trader;
        int256 sizeDelta18;
        uint256 committedAt;
        uint256 commitRoundId;
        bool executed;
    }

    MockERC20 public immutable collateralToken;
    uint8 public immutable colDec;
    PerpAccessControl public immutable accessControl;
    PerpComplianceRegistry public immutable compliance;
    MarkPriceOracleGuard public immutable oracleGuard;
    FundingRateTracker public immutable fundingTracker;
    InsuranceFundBackstop public immutable insuranceFund;
    BackstopLiquidityVault public immutable lpVault;
    MarginRiskValidator public immutable marginValidator;

    uint256 public tradingFeeBps;
    uint256 public liquidationBountyBps;
    uint256 public totalTraderMargin;
    uint256 public totalProtocolFees;
    uint256 public longOpenInterest18;
    uint256 public shortOpenInterest18;
    uint256 public nextOrderId;

    mapping(address => Position) public positions;
    mapping(uint256 => DelayedOrder) public delayedOrders;

    event MarginDeposited(address indexed trader, uint256 amount);
    event MarginWithdrawn(address indexed trader, address indexed receiver, uint256 amount);
    event PositionOpened(address indexed trader, int256 sizeDelta18, int256 newSize18, uint256 execPrice18, uint256 feeCol);
    event PositionReduced(address indexed trader, uint256 closedAbs18, int256 realizedPnl18, uint256 feeCol);
    event DelayedOrderCommitted(uint256 indexed orderId, address indexed trader, int256 sizeDelta18, uint256 commitRoundId);
    event PositionLiquidated(address indexed trader, address indexed keeper, uint256 closedAbs18, uint256 keeperBounty, uint256 badDebt);

    constructor(
        address collateralToken_,
        address accessControl_,
        address compliance_,
        address oracleGuard_,
        address fundingTracker_,
        address insuranceFund_,
        address lpVault_,
        address marginValidator_
    ) {
        collateralToken = MockERC20(collateralToken_);
        colDec = collateralToken.decimals();
        accessControl = PerpAccessControl(accessControl_);
        compliance = PerpComplianceRegistry(compliance_);
        oracleGuard = MarkPriceOracleGuard(oracleGuard_);
        fundingTracker = FundingRateTracker(fundingTracker_);
        insuranceFund = InsuranceFundBackstop(insuranceFund_);
        lpVault = BackstopLiquidityVault(lpVault_);
        marginValidator = MarginRiskValidator(marginValidator_);
        tradingFeeBps = 60;
        liquidationBountyBps = 100;
    }

    function depositMargin(uint256 amount) external {
        require(!accessControl.paused(), "CH_PAUSED");
        require(amount > 0 && compliance.checkAccount(msg.sender), "INVALID_DEPOSIT");
        require(collateralToken.transferFrom(msg.sender, address(this), amount), "PULL_FAIL");
        positions[msg.sender].margin += amount;
        totalTraderMargin += amount;
        emit MarginDeposited(msg.sender, amount);
    }

    function withdrawMargin(uint256 amount, address receiver) external {
        require(receiver != address(0) && amount > 0, "INVALID_WITHDRAW");
        Position storage pos = positions[msg.sender];
        require(pos.margin >= amount, "INSUFFICIENT_MARGIN");

        int256 cumFunding = fundingTracker.accrueFunding();
        if (pos.size18 != 0) {
            _applyFunding(msg.sender, pos, cumFunding);
            require(pos.margin >= amount, "INSUFFICIENT_MARGIN_AFTER_FUNDING");
        }

        pos.margin -= amount;
        totalTraderMargin -= amount;

        if (pos.size18 != 0) {
            (uint256 markPrice18, , ) = oracleGuard.currentMarkPrice();
            int256 eq18 = _positionEquity18(pos, markPrice18);
            require(marginValidator.checkInitialMargin(pos.size18, pos.size18, markPrice18, eq18), "MARGIN_BELOW_IM");
        }

        require(collateralToken.transfer(receiver, amount), "TRANSFER_FAIL");
        emit MarginWithdrawn(msg.sender, receiver, amount);
    }

    function openOrIncreasePosition(int256 sizeDelta18) external {
        require(!accessControl.paused(), "CH_PAUSED");
        (uint256 markPrice18, , ) = oracleGuard.currentMarkPrice();
        _executeOpenOrIncrease(msg.sender, sizeDelta18, markPrice18);
    }

    function commitDelayedOrder(int256 sizeDelta18) external returns (uint256 orderId) {
        require(!accessControl.paused(), "CH_PAUSED");
        require(sizeDelta18 != 0, "ZERO_DELTA");
        (, , uint256 currentRound) = oracleGuard.currentMarkPrice();
        orderId = ++nextOrderId;
        delayedOrders[orderId] = DelayedOrder({
            trader: msg.sender,
            sizeDelta18: sizeDelta18,
            committedAt: block.timestamp,
            commitRoundId: currentRound,
            executed: false
        });
        emit DelayedOrderCommitted(orderId, msg.sender, sizeDelta18, currentRound);
    }

    function executeDelayedOrder(uint256 orderId, uint256 oracleRoundId) external {
        DelayedOrder storage ord = delayedOrders[orderId];
        require(!ord.executed && ord.trader != address(0), "INVALID_ORDER");
        (uint256 execPrice18, uint256 roundTs) = oracleGuard.readHistoricalRound(oracleRoundId);
        require(oracleRoundId > ord.commitRoundId && roundTs >= ord.committedAt, "STALE_EXECUTION_ROUND");
        ord.executed = true;
        _executeOpenOrIncrease(ord.trader, ord.sizeDelta18, execPrice18);
    }

    function reduceOrClosePosition(uint256 requestedCloseAbs) external {
        require(requestedCloseAbs > 0, "ZERO_CLOSE");
        Position storage pos = positions[msg.sender];
        require(pos.size18 != 0, "NO_POSITION");

        int256 cumFunding = fundingTracker.accrueFunding();
        _applyFunding(msg.sender, pos, cumFunding);

        (uint256 markPrice18, , ) = oracleGuard.currentMarkPrice();
        uint256 absPos = PerpMathLib.absInt256(pos.size18);
        uint256 rawFee18 = PerpMathLib.bpsMulUp(PerpMathLib.wmulUp(requestedCloseAbs, markPrice18), tradingFeeBps);
        uint256 closeAbs = requestedCloseAbs > absPos ? absPos : requestedCloseAbs;
        uint256 feeCol = PerpMathLib.scaleFrom18Up(rawFee18, colDec);
        int256 closeSigned = pos.size18 > 0 ? int256(closeAbs) : -int256(closeAbs);
        int256 realizedPnl18 = marginValidator.unrealizedPnl18(closeSigned, pos.entryPrice18, markPrice18);

        _updateOi(pos.size18, false);
        pos.size18 -= closeSigned;
        if (pos.size18 == 0) {
            pos.entryPrice18 = 0;
            pos.entryFundingIndex = 0;
        } else {
            _updateOi(pos.size18, true);
        }

        _settleRealizedPnlAndFee(pos, realizedPnl18, feeCol);
        emit PositionReduced(msg.sender, closeAbs, realizedPnl18, feeCol);
    }

    function liquidatePosition(address trader) external {
        Position storage pos = positions[trader];
        require(pos.size18 != 0, "NO_POSITION");

        int256 cumFunding = fundingTracker.accrueFunding();
        _applyFunding(trader, pos, cumFunding);

        (uint256 markPrice18, , ) = oracleGuard.currentMarkPrice();
        int256 equity18 = _positionEquity18(pos, markPrice18);
        require(marginValidator.isLiquidatable(pos.size18, markPrice18, equity18), "POSITION_HEALTHY");

        uint256 absSize = PerpMathLib.absInt256(pos.size18);
        uint256 notional18 = PerpMathLib.wmulUp(absSize, markPrice18);
        uint256 keeperBountyCol = PerpMathLib.scaleFrom18Down(PerpMathLib.bpsMulDown(notional18, liquidationBountyBps), colDec);

        _updateOi(pos.size18, false);
        pos.size18 = 0;
        pos.entryPrice18 = 0;
        pos.entryFundingIndex = 0;

        if (equity18 < 0) {
            uint256 deficitCol = PerpMathLib.scaleFrom18Up(uint256(-equity18), colDec);
            uint256 lostMargin = pos.margin;
            pos.margin = 0;
            totalTraderMargin -= lostMargin;
            uint256 totalNeed = deficitCol + keeperBountyCol;
            (uint256 covered, ) = insuranceFund.coverBadDebt(totalNeed);
            uint256 bounty = covered > deficitCol ? covered - deficitCol : 0;
            if (bounty > 0) {
                require(collateralToken.transfer(msg.sender, bounty), "BOUNTY_FAIL");
            }
            emit PositionLiquidated(trader, msg.sender, absSize, bounty, deficitCol);
        } else {
            uint256 remainingCol = PerpMathLib.scaleFrom18Down(uint256(equity18), colDec);
            uint256 oldMargin = pos.margin;
            uint256 bounty = keeperBountyCol > remainingCol ? remainingCol : keeperBountyCol;
            uint256 toInsurance = remainingCol - bounty;
            pos.margin = 0;
            totalTraderMargin -= oldMargin;
            if (bounty > 0) {
                require(collateralToken.transfer(msg.sender, bounty), "BOUNTY_FAIL");
            }
            if (toInsurance > 0) {
                require(collateralToken.transfer(address(insuranceFund), toInsurance), "INS_TRANSFER_FAIL");
                insuranceFund.receivePenalty(toInsurance);
            }
            emit PositionLiquidated(trader, msg.sender, absSize, bounty, 0);
        }
    }

    function accountEquity18(address trader) external view returns (int256) {
        Position storage pos = positions[trader];
        if (pos.size18 == 0) {
            return int256(PerpMathLib.scaleTo18(pos.margin, colDec));
        }
        (uint256 markPrice18, , ) = oracleGuard.currentMarkPrice();
        return _positionEquity18(pos, markPrice18);
    }

    function _executeOpenOrIncrease(address trader, int256 sizeDelta18, uint256 execPrice18) internal {
        require(sizeDelta18 != 0, "ZERO_DELTA");
        Position storage pos = positions[trader];
        require(pos.size18 == 0 || (pos.size18 > 0) == (sizeDelta18 > 0), "USE_REDUCE_TO_FLIP");

        int256 cumFunding = fundingTracker.accrueFunding();
        if (pos.size18 != 0) {
            _applyFunding(trader, pos, cumFunding);
        }
        pos.entryFundingIndex = cumFunding;

        int256 oldSize = pos.size18;
        int256 newSize = oldSize + sizeDelta18;
        uint256 absOld = PerpMathLib.absInt256(oldSize);
        uint256 absDelta = PerpMathLib.absInt256(sizeDelta18);
        uint256 absNew = PerpMathLib.absInt256(newSize);

        uint256 fee18 = PerpMathLib.bpsMulUp(PerpMathLib.wmulUp(absDelta, execPrice18), tradingFeeBps);
        uint256 feeCol = PerpMathLib.scaleFrom18Up(fee18, colDec);
        require(pos.margin >= feeCol, "INSUFFICIENT_FEE_MARGIN");
        pos.margin -= feeCol;
        totalTraderMargin -= feeCol;
        totalProtocolFees += feeCol;

        uint256 newEntry = absOld == 0
            ? execPrice18
            : ((absOld * pos.entryPrice18) + (absDelta * execPrice18)) / absNew;

        if (oldSize != 0) _updateOi(oldSize, false);
        pos.size18 = newSize;
        pos.entryPrice18 = newEntry;
        _updateOi(newSize, true);

        int256 eq18 = _positionEquity18(pos, execPrice18);
        require(marginValidator.checkInitialMargin(oldSize, newSize, execPrice18, eq18), "INSUFFICIENT_INITIAL_MARGIN");
        emit PositionOpened(trader, sizeDelta18, newSize, execPrice18, feeCol);
    }

    function _applyFunding(address, Position storage pos, int256 cumFunding) internal {
        int256 fundingPay18 = fundingTracker.computeFundingPayment18(pos.size18, pos.entryFundingIndex);
        pos.entryFundingIndex = cumFunding;
        if (fundingPay18 > 0) {
            uint256 payCol = PerpMathLib.scaleFrom18Up(uint256(fundingPay18), colDec);
            uint256 deducted = payCol > pos.margin ? pos.margin : payCol;
            pos.margin -= deducted;
            totalTraderMargin -= deducted;
            totalProtocolFees += deducted;
        } else if (fundingPay18 < 0) {
            uint256 recvCol = PerpMathLib.scaleFrom18Down(uint256(-fundingPay18), colDec);
            uint256 avail = collateralToken.balanceOf(address(this));
            uint256 freePool = avail > totalTraderMargin ? avail - totalTraderMargin : 0;
            uint256 credit = recvCol > freePool ? freePool : recvCol;
            pos.margin += credit;
            totalTraderMargin += credit;
        }
    }

    function _settleRealizedPnlAndFee(Position storage pos, int256 realizedPnl18, uint256 feeCol) internal {
        if (realizedPnl18 >= 0) {
            uint256 profitCol = PerpMathLib.scaleFrom18Down(uint256(realizedPnl18), colDec);
            uint256 avail = collateralToken.balanceOf(address(this));
            uint256 freePool = avail > totalTraderMargin ? avail - totalTraderMargin : 0;
            uint256 credited = profitCol > freePool ? freePool : profitCol;
            pos.margin += credited;
            totalTraderMargin += credited;
        } else {
            uint256 lossCol = PerpMathLib.scaleFrom18Up(uint256(-realizedPnl18), colDec);
            uint256 deducted = lossCol > pos.margin ? pos.margin : lossCol;
            pos.margin -= deducted;
            totalTraderMargin -= deducted;
        }
        uint256 feeDeducted = feeCol > pos.margin ? pos.margin : feeCol;
        pos.margin -= feeDeducted;
        totalTraderMargin -= feeDeducted;
        totalProtocolFees += feeDeducted;
    }

    function _positionEquity18(Position storage pos, uint256 markPrice18) internal view returns (int256) {
        int256 margin18 = int256(PerpMathLib.scaleTo18(pos.margin, colDec));
        int256 upnl18 = marginValidator.unrealizedPnl18(pos.size18, pos.entryPrice18, markPrice18);
        int256 pendingFunding18 = fundingTracker.computeFundingPayment18(pos.size18, pos.entryFundingIndex);
        return margin18 + upnl18 - pendingFunding18;
    }

    function _updateOi(int256 size18, bool add) internal {
        uint256 absSize = PerpMathLib.absInt256(size18);
        if (size18 > 0) {
            longOpenInterest18 = add ? longOpenInterest18 + absSize : (longOpenInterest18 > absSize ? longOpenInterest18 - absSize : 0);
        } else if (size18 < 0) {
            shortOpenInterest18 = add ? shortOpenInterest18 + absSize : (shortOpenInterest18 > absSize ? shortOpenInterest18 - absSize : 0);
        }
    }
}
