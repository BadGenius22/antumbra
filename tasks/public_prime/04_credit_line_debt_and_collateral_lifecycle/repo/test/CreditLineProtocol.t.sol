// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {CreditAccessControl} from "../src/CreditAccessControl.sol";
import {CreditDebtToken} from "../src/CreditDebtToken.sol";
import {CreditInterestModel} from "../src/CreditInterestModel.sol";
import {CreditOracleRegistry, MockPriceFeed} from "../src/CreditOracleRegistry.sol";
import {CollateralEscrowVault} from "../src/CollateralEscrowVault.sol";
import {CreditCollateralController} from "../src/CreditCollateralController.sol";
import {CreditLineMarket} from "../src/CreditLineMarket.sol";
import {CreditLiquidationEngine} from "../src/CreditLiquidationEngine.sol";
import {CreditPositionSettlement, ICloseSwapExecutor} from "../src/CreditPositionSettlement.sol";
import {CreditLens} from "../src/CreditLens.sol";
import {CreditRiskReporter} from "../src/CreditRiskReporter.sol";

contract SmokeSwapExecutor is ICloseSwapExecutor {
    CreditDebtToken public immutable debtToken;

    constructor(address _debtToken) {
        debtToken = CreditDebtToken(_debtToken);
    }

    function executeSwap(address tokenIn, address, uint256 amountIn, bytes calldata) external override {
        require(MockERC20(tokenIn).transferFrom(msg.sender, address(this), amountIn), "PULL_IN_FAILED");
        require(debtToken.transfer(msg.sender, amountIn), "SEND_OUT_FAILED");
    }
}

contract CreditLineProtocolTest is TestBase {
    MockERC20 internal colToken;
    MockPriceFeed internal colFeed;
    CreditAccessControl internal access;
    CreditDebtToken internal debtToken;
    CreditInterestModel internal interestModel;
    CreditOracleRegistry internal oracle;
    CollateralEscrowVault internal escrow;
    CreditCollateralController internal controller;
    CreditLineMarket internal market;
    CreditLiquidationEngine internal liquidator;
    CreditPositionSettlement internal settlement;
    CreditLens internal lens;
    CreditRiskReporter internal reporter;

    address internal feeRecipient = address(0xA101);
    address internal creditAcct = address(0xA102);
    address internal liqBot = address(0xA103);

    function setUp() public {
        vm.warp(10_000);
        colToken = new MockERC20("Collateral LP", "CLP", 18);
        colFeed = new MockPriceFeed(8, 1e8, block.timestamp);
        access = new CreditAccessControl(address(this));
        debtToken = new CreditDebtToken("Credit USD", "cUSD");
        interestModel = new CreditInterestModel(400, 0, 0, 8_000, 100);
        oracle = new CreditOracleRegistry();
        oracle.setFeed(address(colToken), address(colFeed), 1 hours);

        escrow = new CollateralEscrowVault(address(colToken), "Escrow CLP", "eCLP");
        controller = new CreditCollateralController(address(access), address(oracle));
        controller.registerCollateral(address(colToken), address(escrow), 500);

        market = new CreditLineMarket(
            address(access),
            address(debtToken),
            address(interestModel),
            address(controller),
            feeRecipient,
            creditAcct,
            1_000_000e18,
            6_000,
            8_000
        );
        liquidator = new CreditLiquidationEngine(
            address(access),
            address(oracle),
            address(controller),
            address(market)
        );
        settlement = new CreditPositionSettlement(address(access), address(debtToken), address(market));
        lens = new CreditLens(address(debtToken), address(controller), address(market));
        reporter = new CreditRiskReporter(
            address(debtToken),
            address(controller),
            address(market),
            address(liquidator),
            address(settlement)
        );

        controller.setMarketAndLiquidator(address(market), address(liquidator));
        market.setLiquidationEngine(address(liquidator));
        debtToken.configureMarket(address(market), true, true, 1_312_500e18);

        colToken.mint(creditAcct, 2_000_000e18);
        vm.prank(creditAcct);
        colToken.approve(address(controller), type(uint256).max);
    }

    function test_depositBorrowAccrueAndFullRepayLifecycle() public {
        vm.prank(creditAcct);
        controller.depositCollateral(address(colToken), 1_000e18, creditAcct);

        vm.prank(creditAcct);
        market.borrow(500e18, creditAcct);
        assertEq(debtToken.balanceOf(creditAcct), 500e18, "borrowed balance mismatch");
        assertEq(market.totalBorrowedAssets(), 500e18, "totalBorrowedAssets mismatch");

        vm.warp(block.timestamp + 30 days);
        colFeed.setPrice(1e8, block.timestamp);
        market.accrueInterest();
        uint256 debtNow = market.accountDebtAssets(creditAcct);
        assertGt(debtNow, 500e18, "interest must accrue");

        // Fund interest delta so creditAcct can repay full debt.
        uint256 extra = debtNow - 500e18;
        debtToken.configureMarket(address(this), true, false, 1_000_000e18);
        debtToken.mint(creditAcct, extra + 10e18);

        vm.startPrank(creditAcct);
        debtToken.approve(address(market), type(uint256).max);
        market.repay(debtNow, 0, creditAcct);
        controller.withdrawCollateral(address(colToken), 1_000e18, creditAcct);
        vm.stopPrank();

        assertEq(market.borrowSharesOf(creditAcct), 0, "debt shares must be zero");
        assertTrue(reporter.canRotateActiveAccount(), "account should be rotatable after full exit");
    }

    function test_liquidationWorksWhenCollateralPriceDrops() public {
        vm.prank(creditAcct);
        controller.depositCollateral(address(colToken), 1_000e18, creditAcct);
        vm.prank(creditAcct);
        market.borrow(600e18, creditAcct);

        // Price drops from $1.00 to $0.70 -> threshold = 700 * 0.8 = 560 < 600 (foreclosable).
        colFeed.setPrice(0.7e8, block.timestamp);
        assertTrue(market.isForeclosable(creditAcct), "position must be foreclosable");

        debtToken.configureMarket(address(this), true, false, 1_000_000e18);
        debtToken.mint(liqBot, 500e18);
        vm.startPrank(liqBot);
        debtToken.approve(address(market), type(uint256).max);
        (uint256 repaid, uint256 seized) = liquidator.liquidate(creditAcct, address(colToken), 200e18);
        vm.stopPrank();

        assertEq(repaid, 200e18, "repaid mismatch");
        assertGt(seized, 0, "seized must be positive");
        assertEq(colToken.balanceOf(liqBot), seized, "liquidator collateral balance mismatch");
    }

    function test_distinctTokenClosePositionSettlement() public {
        vm.prank(creditAcct);
        controller.depositCollateral(address(colToken), 1_000e18, creditAcct);
        vm.prank(creditAcct);
        market.borrow(200e18, creditAcct);

        SmokeSwapExecutor exec = new SmokeSwapExecutor(address(debtToken));
        debtToken.configureMarket(address(this), true, false, 1_000_000e18);
        debtToken.mint(address(exec), 500e18);

        CreditPositionSettlement.CloseIntent memory intent = CreditPositionSettlement.CloseIntent({
            account: creditAcct,
            sourceToken: address(colToken),
            sourceAmount: 200e18,
            minRepaid: 200e18,
            deadline: block.timestamp + 1 hours,
            salt: 1
        });
        bytes32 h = settlement.computeIntentHash(intent);

        vm.startPrank(creditAcct);
        colToken.approve(address(settlement), 200e18);
        settlement.setPreApprovedHash(h, true);
        vm.stopPrank();

        (uint256 repaid,) = settlement.settleClosePosition(intent, address(exec), "");
        assertEq(repaid, 200e18, "close repaid mismatch");
        assertEq(market.borrowSharesOf(creditAcct), 0, "debt should be cleared");
    }
}
