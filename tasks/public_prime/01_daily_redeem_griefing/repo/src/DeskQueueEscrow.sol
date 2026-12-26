// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {DeskAccountingLib} from "./DeskAccountingLib.sol";

/// @title DeskQueueEscrow
/// @notice Escrows settled collateral claims for queued redeemers, charges settlement fees, and supports operator cancellation of expired allocations.
contract DeskQueueEscrow {
    struct ClaimAllocation {
        address beneficiary;
        uint256 netAmount;
        uint256 feeAmount;
        uint256 createdAt;
        bool claimed;
        bool cancelled;
    }

    uint256 public constant MAX_FEE_BPS = 500;

    MockERC20 public immutable collateral;
    address public immutable admin;
    uint256 public settlementFeeBps;
    uint256 public expiryWindow;
    uint256 public nextAllocationId;
    uint256 public totalEscrowed;
    uint256 public accruedFees;

    mapping(address => bool) public isOperator;
    mapping(uint256 => ClaimAllocation) public allocations;

    event OperatorUpdated(address indexed operator, bool allowed);
    event FeeUpdated(uint256 previousFeeBps, uint256 nextFeeBps);
    event ExpiryWindowUpdated(uint256 previousWindow, uint256 nextWindow);
    event AllocationFunded(
        uint256 indexed allocId,
        address indexed beneficiary,
        uint256 grossAmount,
        uint256 netAmount,
        uint256 feeAmount
    );
    event AllocationClaimed(uint256 indexed allocId, address indexed beneficiary, uint256 netAmount);
    event AllocationCancelled(uint256 indexed allocId, address indexed refundTo, uint256 returnedAmount);
    event FeesSwept(address indexed to, uint256 amount);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    modifier onlyOperator() {
        require(msg.sender == admin || isOperator[msg.sender], "ONLY_OPERATOR");
        _;
    }

    constructor(address _collateral, uint256 _settlementFeeBps, uint256 _expiryWindow) {
        require(_collateral != address(0), "ZERO_COL");
        require(_settlementFeeBps <= MAX_FEE_BPS, "FEE_TOO_HIGH");
        require(_expiryWindow >= 1 days && _expiryWindow <= 90 days, "INVALID_EXPIRY");
        collateral = MockERC20(_collateral);
        admin = msg.sender;
        settlementFeeBps = _settlementFeeBps;
        expiryWindow = _expiryWindow;
        isOperator[msg.sender] = true;
    }

    function setOperator(address operator, bool allowed) external onlyAdmin {
        require(operator != address(0), "ZERO_OPERATOR");
        isOperator[operator] = allowed;
        emit OperatorUpdated(operator, allowed);
    }

    function setSettlementFeeBps(uint256 nextFeeBps) external onlyAdmin {
        require(nextFeeBps <= MAX_FEE_BPS, "FEE_TOO_HIGH");
        uint256 prev = settlementFeeBps;
        settlementFeeBps = nextFeeBps;
        emit FeeUpdated(prev, nextFeeBps);
    }

    function setExpiryWindow(uint256 nextWindow) external onlyAdmin {
        require(nextWindow >= 1 days && nextWindow <= 90 days, "INVALID_EXPIRY");
        uint256 prev = expiryWindow;
        expiryWindow = nextWindow;
        emit ExpiryWindowUpdated(prev, nextWindow);
    }

    function fundAllocation(address beneficiary, uint256 grossAmount)
        external
        onlyOperator
        returns (uint256 allocId, uint256 netAmount)
    {
        require(beneficiary != address(0) && grossAmount > 0, "INVALID_ALLOC");
        uint256 fee = DeskAccountingLib.feeAmountUp(grossAmount, settlementFeeBps);
        netAmount = grossAmount - fee;
        require(netAmount > 0, "ZERO_NET");

        require(collateral.transferFrom(msg.sender, address(this), grossAmount), "FUND_PULL_FAILED");

        allocId = ++nextAllocationId;
        allocations[allocId] = ClaimAllocation({
            beneficiary: beneficiary,
            netAmount: netAmount,
            feeAmount: fee,
            createdAt: block.timestamp,
            claimed: false,
            cancelled: false
        });
        totalEscrowed += netAmount;
        accruedFees += fee;
        emit AllocationFunded(allocId, beneficiary, grossAmount, netAmount, fee);
    }

    function claimEscrowed(uint256 allocId) external returns (uint256 paid) {
        ClaimAllocation storage alloc = allocations[allocId];
        require(alloc.beneficiary == msg.sender, "ONLY_BENEFICIARY");
        require(!alloc.claimed, "ALREADY_CLAIMED");

        alloc.claimed = true;
        paid = alloc.netAmount;
        totalEscrowed = DeskAccountingLib.safeSub(totalEscrowed, paid);
        require(collateral.transfer(msg.sender, paid), "CLAIM_TRANSFER_FAILED");
        emit AllocationClaimed(allocId, msg.sender, paid);
    }

    function cancelExpiredAllocation(uint256 allocId, address refundTo) external onlyOperator {
        require(refundTo != address(0), "ZERO_REFUND_TO");
        ClaimAllocation storage alloc = allocations[allocId];
        require(alloc.beneficiary != address(0), "UNKNOWN_ALLOC");
        require(!alloc.claimed && !alloc.cancelled, "ALLOC_FINALIZED");
        require(block.timestamp >= alloc.createdAt + expiryWindow, "NOT_EXPIRED");

        alloc.cancelled = true;
        uint256 amt = alloc.netAmount;
        totalEscrowed -= amt;
        require(collateral.transfer(refundTo, amt), "CANCEL_REFUND_FAILED");
        emit AllocationCancelled(allocId, refundTo, amt);
    }

    function sweepFees(address to) external onlyAdmin returns (uint256 swept) {
        require(to != address(0), "ZERO_TO");
        swept = collateral.balanceOf(address(this));
        require(swept > 0, "NO_FEES");
        accruedFees = 0;
        require(collateral.transfer(to, swept), "SWEEP_FAILED");
        emit FeesSwept(to, swept);
    }

    function isClaimable(uint256 allocId) external view returns (bool) {
        ClaimAllocation memory alloc = allocations[allocId];
        return alloc.beneficiary != address(0) && !alloc.claimed && !alloc.cancelled;
    }

    function unencumberedBalance() external view returns (uint256) {
        return DeskAccountingLib.liquidSurplus(collateral.balanceOf(address(this)), totalEscrowed + accruedFees);
    }
}
