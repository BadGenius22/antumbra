// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {CreditDebtToken} from "./CreditDebtToken.sol";
import {CreditLineMarket} from "./CreditLineMarket.sol";
import {CreditAccessControl} from "./CreditAccessControl.sol";
import {CreditMathLib} from "./CreditMathLib.sol";

interface ICloseSwapExecutor {
    function executeSwap(
        address tokenIn,
        address tokenOut,
        uint256 amountIn,
        bytes calldata swapData
    ) external;
}

/// @title CreditPositionSettlement
/// @notice Atomic swap-and-close settlement wrapper with pre-approved intent hashes for credit accounts.
contract CreditPositionSettlement {
    struct CloseIntent {
        address account;
        address sourceToken;
        uint256 sourceAmount;
        uint256 minRepaid;
        uint256 deadline;
        uint256 salt;
    }

    uint8 public constant HASH_UNSET = 0;
    uint8 public constant HASH_APPROVED = 1;
    uint8 public constant HASH_CONSUMED = 2;

    CreditAccessControl public immutable access;
    CreditDebtToken public immutable debtToken;
    CreditLineMarket public immutable market;

    mapping(address => mapping(bytes32 => uint8)) public preApprovedHashes;
    uint256 public totalSettlements;

    event PreApprovedHashUpdated(address indexed account, bytes32 indexed intentHash, uint8 newState);
    event PositionCloseSettled(
        address indexed account,
        bytes32 indexed intentHash,
        uint256 debtRepaid,
        uint256 residualDebt,
        bool fullyClosed
    );

    constructor(address _access, address _debtToken, address _market) {
        require(_access != address(0) && _debtToken != address(0) && _market != address(0), "ZERO_ADDR");
        access = CreditAccessControl(_access);
        debtToken = CreditDebtToken(_debtToken);
        market = CreditLineMarket(_market);
    }

    function computeIntentHash(CloseIntent calldata intent) public view returns (bytes32) {
        return keccak256(
            abi.encode(
                address(this),
                block.chainid,
                intent.account,
                intent.sourceToken,
                intent.sourceAmount,
                intent.minRepaid,
                intent.deadline,
                intent.salt
            )
        );
    }

    function setPreApprovedHash(bytes32 intentHash, bool approved) external {
        require(intentHash != bytes32(0), "ZERO_HASH");
        uint8 current = preApprovedHashes[msg.sender][intentHash];
        require(current != HASH_CONSUMED, "HASH_CONSUMED");

        uint8 nextState = approved ? HASH_APPROVED : HASH_UNSET;
        preApprovedHashes[msg.sender][intentHash] = nextState;
        emit PreApprovedHashUpdated(msg.sender, intentHash, nextState);
    }

    function settleClosePosition(
        CloseIntent calldata intent,
        address swapExecutor,
        bytes calldata swapData
    ) external returns (uint256 repaidAssets, uint256 refundedSource) {
        require(!access.globalPaused(), "PAUSED");
        require(intent.account != address(0) && intent.sourceToken != address(0), "ZERO_ADDR");
        require(intent.sourceAmount > 0 && swapExecutor != address(0), "INVALID_INTENT");
        require(block.timestamp <= intent.deadline, "INTENT_EXPIRED");

        bytes32 intentHash = computeIntentHash(intent);
        require(preApprovedHashes[intent.account][intentHash] == HASH_APPROVED, "HASH_NOT_APPROVED");
        preApprovedHashes[intent.account][intentHash] = HASH_CONSUMED;

        uint256 sourceBalBefore = MockERC20(intent.sourceToken).balanceOf(address(this));
        uint256 debtReceived = _executeSwapWithDelta(intent, swapExecutor, swapData);

        market.accrueInterest();
        uint256 repayTarget = CreditMathLib.min(debtReceived, market.accountDebtAssets(intent.account));
        require(repayTarget >= intent.minRepaid && repayTarget > 0, "INSUFFICIENT_REPAY_OUTPUT");

        require(debtToken.approve(address(market), repayTarget), "APPROVE_MARKET_FAILED");
        (repaidAssets,) = market.repay(repayTarget, 0, intent.account);

        refundedSource = _refundExcess(intent.account, intent.sourceToken, sourceBalBefore, debtReceived - repaidAssets);

        uint256 residualDebt = market.accountDebtAssets(intent.account);
        totalSettlements += 1;
        emit PositionCloseSettled(intent.account, intentHash, repaidAssets, residualDebt, residualDebt == 0);
    }

    function _executeSwapWithDelta(
        CloseIntent calldata intent,
        address swapExecutor,
        bytes calldata swapData
    ) internal returns (uint256 debtReceived) {
        uint256 debtBalBefore = debtToken.balanceOf(address(this));

        require(
            MockERC20(intent.sourceToken).transferFrom(intent.account, address(this), intent.sourceAmount),
            "SOURCE_PULL_FAILED"
        );
        require(MockERC20(intent.sourceToken).approve(swapExecutor, intent.sourceAmount), "APPROVE_SWAP_FAILED");

        ICloseSwapExecutor(swapExecutor).executeSwap(
            intent.sourceToken,
            address(debtToken),
            intent.sourceAmount,
            swapData
        );
        MockERC20(intent.sourceToken).approve(swapExecutor, 0);

        uint256 debtBalAfter = debtToken.balanceOf(address(this));
        require(debtBalAfter > debtBalBefore, "NO_SWAP_OUTPUT");
        debtReceived = debtBalAfter - debtBalBefore;
    }

    function _refundExcess(
        address account,
        address sourceToken,
        uint256 sourceBalBefore,
        uint256 excessDebtToken
    ) internal returns (uint256 refundedSource) {
        if (excessDebtToken > 0) {
            require(debtToken.transfer(account, excessDebtToken), "EXCESS_DEBT_SEND_FAILED");
        }
        if (sourceToken == address(debtToken)) {
            return excessDebtToken;
        }
        uint256 sourceBalAfter = MockERC20(sourceToken).balanceOf(address(this));
        if (sourceBalAfter > sourceBalBefore) {
            refundedSource = sourceBalAfter - sourceBalBefore;
            require(MockERC20(sourceToken).transfer(account, refundedSource), "SOURCE_REFUND_FAILED");
        }
    }

    function isHashApproved(address account, bytes32 intentHash) external view returns (bool) {
        return preApprovedHashes[account][intentHash] == HASH_APPROVED;
    }
}
