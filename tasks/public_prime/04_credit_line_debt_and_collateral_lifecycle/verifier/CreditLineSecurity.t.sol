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
import {CreditMathLib} from "../src/CreditMathLib.sol";

contract ZeroOutputSwapExecutor is ICloseSwapExecutor {
    function executeSwap(address tokenIn, address, uint256 amountIn, bytes calldata) external override {
        require(MockERC20(tokenIn).transferFrom(msg.sender, address(this), amountIn), "PULL_FAILED");
        // Intentionally delivers 0 debtToken back to settlement contract.
    }
}

contract PassThroughSameTokenExecutor is ICloseSwapExecutor {
    function executeSwap(address, address, uint256, bytes calldata) external pure override {
        // Leaves the pulled debtToken inside CreditPositionSettlement for direct same-token repayment.
    }
}

contract CreditLineSecurityTest is TestBase {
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

    address internal feeRecipient = address(0xB101);
    address internal creditAcct = address(0xB102);
    address internal attacker = address(0xB103);
    address internal nextCreditAcct = address(0xB104);
    address internal liqBot = address(0xB105);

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

        controller.setMarketAndLiquidator(address(market), address(liquidator));
        market.setLiquidationEngine(address(liquidator));
        debtToken.configureMarket(address(market), true, true, 1_312_500e18);

        colToken.mint(creditAcct, 5_000_000e18);
        vm.prank(creditAcct);
        colToken.approve(address(controller), type(uint256).max);
    }

    function test_terminalPartialShareRepaymentDoesNotStrandBorrowShares() public {
        // Two LP base units provide 1 cUSD base unit of borrow capacity at 60% max LTV.
        vm.startPrank(creditAcct);
        controller.depositCollateral(address(colToken), 2, creditAcct);
        market.borrow(1, creditAcct);
        debtToken.transfer(attacker, 1);
        vm.stopPrank();

        assertEq(market.totalBorrowedAssets(), 1, "initial debt assets mismatch");
        assertEq(market.totalBorrowedShares(), 1_000_000, "initial debt shares mismatch");

        // Attacker repays 1 share, which rounds up to 1 full debt asset (consuming all totalBorrowedAssets).
        vm.startPrank(attacker);
        debtToken.approve(address(market), 1);
        (uint256 burnedAssets, uint256 repaidShares) = market.repay(0, 1, creditAcct);
        vm.stopPrank();

        assertEq(burnedAssets, 1, "burned assets must equal full 1 wei debt");
        assertEq(market.totalBorrowedAssets(), 0, "totalBorrowedAssets must be zero");
        assertEq(market.totalBorrowedShares(), 0, "terminal shares must not be stranded when assets reach zero");
        assertEq(market.borrowSharesOf(creditAcct), 0, "account borrow shares must be cleared");
        assertEq(repaidShares, 1_000_000, "all remaining shares must be consumed");
        assertTrue(lens.debtShareInvariantOk(), "debt share invariant must hold");

        // Credit account can withdraw all collateral and governance can rotate creditAccount cleanly.
        vm.prank(creditAcct);
        controller.withdrawCollateral(address(colToken), 2, creditAcct);
        market.rotateCreditAccount(nextCreditAcct);
        assertEq(market.creditAccount(), nextCreditAcct, "rotation must succeed");
    }

    function test_repaySucceedsWhenPendingFeesExceedMinterCeiling() public {
        // Mirror 1M credit limit, 1.3125M minter ceiling, 60% max LTV, 80% foreclosure LTV.
        vm.startPrank(creditAcct);
        controller.depositCollateral(address(colToken), 1_700_000e18, creditAcct);
        market.borrow(1_000_000e18, creditAcct);
        vm.stopPrank();

        // Warp 8 years at 4% APR -> 320,000 cUSD interest; debt = 1,320,000 < 1,360,000 foreclosure threshold,
        // while marketMinted (1,000,000) + pendingFees (320,000) = 1,320,000 > ceiling (1,312,500).
        vm.warp(block.timestamp + 8 * 365 days);
        colFeed.setPrice(1e8, block.timestamp);
        market.accrueInterest();

        assertEq(market.totalBorrowedAssets(), 1_320_000e18, "accrued debt mismatch");
        assertEq(market.pendingFees(), 320_000e18, "pendingFees mismatch");
        assertFalse(market.isForeclosable(creditAcct), "position must remain below foreclosure LTV");

        // Give creditAcct extra cUSD from an external minter so it can service all debt.
        debtToken.configureMarket(address(this), true, false, 1_000_000e18);
        debtToken.mint(creditAcct, 400_000e18);

        vm.startPrank(creditAcct);
        debtToken.approve(address(market), type(uint256).max);

        // Step A: Small repayment (5,000) where marketMinted - 5,000 + pendingFees STILL exceeds ceiling (1,315,000 > 1,312,500).
        // Naive swap of burn-before-mintAll still fails here!
        (uint256 b1,) = market.repay(5_000e18, 0, creditAcct);
        assertEq(b1, 5_000e18, "small repayment under ceiling pressure must succeed");
        assertLe(debtToken.marketMinted(address(market)), 1_312_500e18, "ceiling must never be exceeded");

        // Step B: Repaying entire remaining debt (1,315,000 > current marketMinted) must also succeed via staged burn+mint!
        uint256 remDebt = market.accountDebtAssets(creditAcct);
        (uint256 b2,) = market.repay(remDebt, 0, creditAcct);
        vm.stopPrank();

        assertEq(b2, remDebt, "full repayment must succeed");
        assertEq(market.totalBorrowedAssets(), 0, "all debt cleared");
        assertEq(market.borrowSharesOf(creditAcct), 0, "all borrow shares cleared");
        assertEq(debtToken.balanceOf(feeRecipient) + market.pendingFees(), 320_000e18, "protocol fees conserved");
    }

    function test_zeroAmountRepayCannotInflateCarryoverFees() public {
        vm.startPrank(creditAcct);
        controller.depositCollateral(address(colToken), 1_000e18, creditAcct);
        market.borrow(100e18, creditAcct);
        vm.stopPrank();

        // Repeatedly calling repay(0, 0, creditAcct) across timestamps must revert and never inflate carryover fees.
        for (uint256 i = 1; i <= 5; i++) {
            vm.warp(block.timestamp + 1);
            colFeed.setPrice(1e8, block.timestamp);
            vm.prank(attacker);
            vm.expectRevert();
            market.repay(0, 0, creditAcct);
        }

        assertEq(market.carryoverFeeOf(creditAcct), 0, "zero-amount repay must not accrue carryover fees");
        assertFalse(market.isForeclosable(creditAcct), "healthy account must not become foreclosable via zero-repay");
    }

    function test_revocationBoundaryIsStrictlyAsymmetricAtCutoff() public {
        vm.prank(creditAcct);
        controller.depositCollateral(address(colToken), 1_000e18, creditAcct);

        uint256 cutoff = block.timestamp + 1 days;
        market.scheduleRevocation(cutoff);

        // One second before cutoff: borrowing is allowed, finalization reverts.
        vm.warp(cutoff - 1);
        colFeed.setPrice(1e8, block.timestamp);
        vm.expectRevert();
        market.finalizeRevocation();

        vm.prank(creditAcct);
        market.borrow(100e18, creditAcct);

        // At exact cutoff timestamp: borrowing MUST revert while finalization succeeds.
        vm.warp(cutoff);
        colFeed.setPrice(1e8, block.timestamp);
        vm.prank(creditAcct);
        vm.expectRevert();
        market.borrow(50e18, creditAcct);

        market.finalizeRevocation();
        assertTrue(market.revoked(), "revocation must finalize at exact cutoff");
    }

    function test_escrowWithdrawalDecrementsExactSharesBurnedAcrossRateChanges() public {
        // Case 1: Vault exchange rate doubles (yield accrual) -> withdrawing 100 assets burns 50 shares, leaving 50 shares withdrawable.
        vm.prank(creditAcct);
        uint256 initialShares = controller.depositCollateral(address(colToken), 100e18, creditAcct);
        assertEq(initialShares, 100e18, "initial shares 1:1");

        colToken.mint(address(this), 100e18);
        colToken.approve(address(escrow), 100e18);
        escrow.donateYield(100e18);

        vm.prank(creditAcct);
        uint256 burned1 = controller.withdrawCollateral(address(colToken), 100e18, creditAcct);
        assertEq(burned1, 50e18, "50 shares should be burned at 2x rate");
        assertEq(controller.lockedShares(creditAcct, address(colToken)), 50e18, "50 shares must remain unlocked/credited");
        assertTrue(lens.escrowShareParityOk(address(colToken)), "controller shares must match escrow balance");

        // User must be able to withdraw the remaining 100e18 assets cleanly (no stranded value).
        vm.prank(creditAcct);
        uint256 burned2 = controller.withdrawCollateral(address(colToken), 100e18, creditAcct);
        assertEq(burned2, 50e18, "remaining 50 shares burned");
        assertEq(controller.lockedShares(creditAcct, address(colToken)), 0, "all shares cleanly exited");
        assertEq(escrow.balanceOf(address(controller)), 0, "no stranded shares left in escrow");

        // Case 2: Vault exchange rate halves (strategy drawdown) -> withdrawing 25 assets burns 50 shares, no phantom shares left.
        vm.prank(creditAcct);
        controller.depositCollateral(address(colToken), 100e18, creditAcct);
        escrow.realizeStrategyLoss(address(0xDEAD), 50e18);

        vm.prank(creditAcct);
        uint256 burned3 = controller.withdrawCollateral(address(colToken), 25e18, creditAcct);
        assertEq(burned3, 50e18, "50 shares should be burned at 0.5x rate");
        assertEq(controller.lockedShares(creditAcct, address(colToken)), 50e18, "no phantom collateral shares allowed");
        assertTrue(lens.escrowShareParityOk(address(colToken)), "parity must hold after drawdown withdrawal");
    }

    function test_oracleStaticConfigValidationClearSymmetryAndUnpricedOnboardingGuard() public {
        MockERC20 rwa = new MockERC20("RWA Note", "RWA", 6);
        CollateralEscrowVault rwaEscrow = new CollateralEscrowVault(address(rwa), "Escrow RWA", "eRWA");

        // Onboarding an unpriced collateral MUST revert so accounts cannot get bricked during HF iteration.
        vm.expectRevert();
        controller.registerCollateral(address(rwa), address(rwaEscrow), 500);

        // Static price with zero price or decimals > 18 MUST revert at configuration time.
        vm.expectRevert();
        oracle.setStaticPrice(address(rwa), 0, 8);

        vm.expectRevert();
        oracle.setStaticPrice(address(rwa), 1e19, 19);

        // Valid static price succeeds, then clearPriceConfig MUST symmetrically clear static pricing too.
        oracle.setStaticPrice(address(rwa), 100e8, 8);
        assertEq(oracle.getPrice18(address(rwa)), 100e18, "static price normalization mismatch");
        assertTrue(oracle.isPriceable(address(rwa)), "rwa should be priceable");

        oracle.clearPriceConfig(address(rwa));
        assertFalse(oracle.isPriceable(address(rwa)), "clearPriceConfig must clear static price mode too");
        vm.expectRevert();
        oracle.getPrice18(address(rwa));
    }

    function test_liquidationRoundsSeizureDownToNeverExceedBonusCap() public {
        // Coarse 2-decimal high-value collateral priced at $10,000 per token (1 base unit = $100).
        MockERC20 coarseCol = new MockERC20("Coarse Asset", "CRS", 2);
        CollateralEscrowVault coarseEscrow = new CollateralEscrowVault(address(coarseCol), "Escrow CRS", "eCRS");
        oracle.setStaticPrice(address(coarseCol), 10_000e8, 8);
        controller.registerCollateral(address(coarseCol), address(coarseEscrow), 500); // 5% liquidation bonus

        // Deposit 10.00 CRS ($100,000 value), borrow 55,000 cUSD, then drop price to $6,500 ($65,000 -> 80% = $52,000 < $55,000).
        coarseCol.mint(creditAcct, 1_000); // 10.00 CRS
        vm.startPrank(creditAcct);
        coarseCol.approve(address(controller), type(uint256).max);
        controller.depositCollateral(address(coarseCol), 1_000, creditAcct);
        market.borrow(55_000e18, creditAcct);
        vm.stopPrank();

        oracle.setStaticPrice(address(coarseCol), 6_500e8, 8);
        assertTrue(market.isForeclosable(creditAcct), "position must be foreclosable");

        // Repay 200 cUSD: max allowed reward = 200 * 1.05 = 210 cUSD -> at $6,500/CRS (1 unit = $65),
        // floor(210 / 65) = 3 base units ($195 <= $210), whereas double ceil seizes 4 base units ($260 > $210!).
        uint256 repayAmt = 200e18;
        uint256 maxAllowedVal18 = CreditMathLib.mulDivDown(repayAmt, 10_500, 10_000);

        debtToken.configureMarket(address(this), true, false, 1_000_000e18);
        debtToken.mint(liqBot, 10_000e18);

        vm.startPrank(liqBot);
        debtToken.approve(address(market), type(uint256).max);
        (, uint256 seized) = liquidator.liquidate(creditAcct, address(coarseCol), repayAmt);
        vm.stopPrank();

        uint256 seizedVal18 = CreditMathLib.toValue18Down(seized, 6_500e18, 2);
        assertEq(seized, 3, "seizure must round down to 3 units, not over-seize 4");
        assertLe(seizedVal18, maxAllowedVal18, "seized value must never exceed repaid * (1 + bonus)");
    }

    function test_settlementProtectsPreApprovedHashDeltaAndSameTokenClose() public {
        // 1. Revoking an UNSET pre-approved hash must NOT transition it to CONSUMED (permanent blacklist).
        bytes32 testHash = keccak256("close-intent-1");
        vm.prank(creditAcct);
        settlement.setPreApprovedHash(testHash, false);
        assertEq(settlement.preApprovedHashes(creditAcct, testHash), settlement.HASH_UNSET(), "must remain UNSET");

        vm.prank(creditAcct);
        settlement.setPreApprovedHash(testHash, true);
        assertTrue(settlement.isHashApproved(creditAcct, testHash), "re-approving must succeed");

        // Setup open debt of 200 cUSD.
        vm.startPrank(creditAcct);
        controller.depositCollateral(address(colToken), 1_000e18, creditAcct);
        market.borrow(200e18, creditAcct);
        vm.stopPrank();

        // 2. Pre-existing dust in settlement contract must NOT allow a 0-output swap executor to pass.
        debtToken.configureMarket(address(this), true, false, 1_000_000e18);
        debtToken.mint(address(settlement), 50e18);
        ZeroOutputSwapExecutor zeroExec = new ZeroOutputSwapExecutor();

        CreditPositionSettlement.CloseIntent memory badIntent = CreditPositionSettlement.CloseIntent({
            account: creditAcct,
            sourceToken: address(colToken),
            sourceAmount: 100e18,
            minRepaid: 10e18,
            deadline: block.timestamp + 1 hours,
            salt: 77
        });
        bytes32 badHash = settlement.computeIntentHash(badIntent);
        vm.startPrank(creditAcct);
        colToken.approve(address(settlement), 100e18);
        settlement.setPreApprovedHash(badHash, true);
        vm.stopPrank();

        vm.expectRevert();
        settlement.settleClosePosition(badIntent, address(zeroExec), "");

        // 3. Same-token close (sourceToken == address(debtToken)) with excess 50 cUSD must repay 200 cUSD
        // BEFORE refunding 50 cUSD excess, leaving stray 50 cUSD dust untouched.
        PassThroughSameTokenExecutor sameExec = new PassThroughSameTokenExecutor();
        debtToken.mint(creditAcct, 50e18); // creditAcct now has 250 cUSD

        CreditPositionSettlement.CloseIntent memory sameIntent = CreditPositionSettlement.CloseIntent({
            account: creditAcct,
            sourceToken: address(debtToken),
            sourceAmount: 250e18,
            minRepaid: 200e18,
            deadline: block.timestamp + 1 hours,
            salt: 88
        });
        bytes32 sameHash = settlement.computeIntentHash(sameIntent);

        vm.startPrank(creditAcct);
        debtToken.approve(address(settlement), 250e18);
        settlement.setPreApprovedHash(sameHash, true);
        vm.stopPrank();

        (uint256 repaid, uint256 refunded) = settlement.settleClosePosition(sameIntent, address(sameExec), "");
        assertEq(repaid, 200e18, "same-token close must repay full 200 cUSD debt");
        assertEq(refunded, 50e18, "same-token close must refund exact 50 cUSD excess");
        assertEq(debtToken.balanceOf(creditAcct), 50e18, "user excess balance mismatch");
        assertEq(debtToken.balanceOf(address(settlement)), 50e18, "pre-existing contract balance must stay intact");
        assertEq(market.borrowSharesOf(creditAcct), 0, "debt must be fully closed");
    }
}
