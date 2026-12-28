// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./SettlementAccessControl.sol";
import "./SettlementMathLib.sol";

contract FeeSplitterGateway {
    using SettlementMathLib for uint256;

    struct AuthSplitParams {
        address token;
        address buyer;
        address seller;
        address integrator;
        uint256 amount;
        uint256 validAfter;
        uint256 validBefore;
        bytes32 nonce;
        uint8 v;
        bytes32 r;
        bytes32 s;
    }

    SettlementAccessControl public immutable accessControl;

    address public treasury;
    uint256 public protocolFeeBps;
    uint256 public integratorRebateBps;
    uint256 public totalSettledVolume;
    uint256 public totalProtocolFees;
    uint256 public totalRebatesPaid;

    event PaymentSplitSettled(
        address indexed buyer,
        address indexed seller,
        address indexed integrator,
        uint256 grossAmount,
        uint256 protocolFee,
        uint256 rebate
    );
    event FeeParamsUpdated(uint256 protocolFeeBps, uint256 integratorRebateBps, address treasury);

    modifier onlyAdmin() {
        require(
            accessControl.hasRole(accessControl.FEE_ADMIN_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_FEE_ADMIN"
        );
        _;
    }

    constructor(address accessControl_, address treasury_) {
        require(accessControl_ != address(0) && treasury_ != address(0), "ZERO_ADDR");
        accessControl = SettlementAccessControl(accessControl_);
        treasury = treasury_;
        protocolFeeBps = 50;
        integratorRebateBps = 2500;
    }

    function configureFees(uint256 nextFeeBps, uint256 nextRebateBps, address nextTreasury) external onlyAdmin {
        require(nextFeeBps <= 1_000, "FEE_TOO_HIGH");
        require(nextRebateBps <= 5_000, "REBATE_TOO_HIGH");
        require(nextTreasury != address(0), "ZERO_TREASURY");
        protocolFeeBps = nextFeeBps;
        integratorRebateBps = nextRebateBps;
        treasury = nextTreasury;
        emit FeeParamsUpdated(nextFeeBps, nextRebateBps, nextTreasury);
    }

    function settleWithAuth(AuthSplitParams calldata p)
        external
        returns (uint256 sellerAmount, uint256 treasuryFee, uint256 rebate)
    {
        require(p.seller != address(0) && p.amount > 0, "INVALID_SETTLE");
        MockERC20(p.token).transferWithAuthorization(
            p.buyer,
            address(this),
            p.amount,
            p.validAfter,
            p.validBefore,
            p.nonce,
            p.v,
            p.r,
            p.s
        );
        uint256 grossFee = SettlementMathLib.bpsMulUp(p.amount, protocolFeeBps);
        rebate = p.integrator != address(0) ? SettlementMathLib.bpsMulDown(grossFee, integratorRebateBps) : 0;
        treasuryFee = grossFee - rebate;
        sellerAmount = p.amount - grossFee;

        totalSettledVolume += p.amount;
        totalProtocolFees += treasuryFee;
        totalRebatesPaid += rebate;

        if (treasuryFee > 0) {
            require(MockERC20(p.token).transfer(treasury, treasuryFee), "TREASURY_FAIL");
        }
        if (rebate > 0) {
            require(MockERC20(p.token).transfer(p.integrator, rebate), "REBATE_FAIL");
        }
        require(MockERC20(p.token).transfer(p.seller, sellerAmount), "SELLER_FAIL");
        emit PaymentSplitSettled(p.buyer, p.seller, p.integrator, p.amount, treasuryFee, rebate);
    }
}
