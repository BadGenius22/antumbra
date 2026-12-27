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
import {CreditLens} from "../src/CreditLens.sol";

contract CreditLineInvariantHandler is TestBase {
    MockERC20 public immutable colToken;
    MockPriceFeed public immutable colFeed;
    CreditDebtToken public immutable debtToken;
    CollateralEscrowVault public immutable escrow;
    CreditCollateralController public immutable controller;
    CreditLineMarket public immutable market;
    CreditLiquidationEngine public immutable liquidator;

    address public immutable creditAcct;
    address public immutable attacker;

    constructor(
        MockERC20 _colToken,
        MockPriceFeed _colFeed,
        CreditDebtToken _debtToken,
        CollateralEscrowVault _escrow,
        CreditCollateralController _controller,
        CreditLineMarket _market,
        CreditLiquidationEngine _liquidator,
        address _creditAcct,
        address _attacker
    ) {
        colToken = _colToken;
        colFeed = _colFeed;
        debtToken = _debtToken;
        escrow = _escrow;
        controller = _controller;
        market = _market;
        liquidator = _liquidator;
        creditAcct = _creditAcct;
        attacker = _attacker;
    }

    function act_deposit(uint256 raw) external {
        uint256 amt = (raw % 50_000e18) + 10e18;
        colToken.mint(creditAcct, amt);
        vm.startPrank(creditAcct);
        colToken.approve(address(controller), amt);
        controller.depositCollateral(address(colToken), amt, creditAcct);
        vm.stopPrank();
    }

    function act_donateYield(uint256 raw) external {
        if (escrow.totalSupply() == 0) return;
        uint256 amt = (raw % 5_000e18) + 1e18;
        colToken.mint(address(this), amt);
        colToken.approve(address(escrow), amt);
        escrow.donateYield(amt);
    }

    function act_withdraw(uint256 raw) external {
        uint256 maxAssets = controller.accountCollateralAssets(creditAcct, address(colToken));
        if (maxAssets < 2e18) return;
        uint256 amt = (raw % (maxAssets / 2)) + 1e18;
        vm.prank(creditAcct);
        try controller.withdrawCollateral(address(colToken), amt, creditAcct) {} catch {}
    }

    function act_borrow(uint256 raw) external {
        uint256 amt = (raw % 10_000e18) + 1;
        vm.prank(creditAcct);
        try market.borrow(amt, creditAcct) {} catch {}
    }

    function act_warpAndAccrue(uint256 raw) external {
        uint256 dt = (raw % (60 days)) + 1;
        vm.warp(block.timestamp + dt);
        colFeed.setPrice(1e8, block.timestamp);
        market.accrueInterest();
    }

    function act_repayByAssets(uint256 raw) external {
        uint256 debt = market.accountDebtAssets(creditAcct);
        if (debt == 0) return;
        uint256 amt = (raw % debt) + 1;
        uint256 bal = debtToken.balanceOf(creditAcct);
        if (bal < amt) {
            debtToken.mint(creditAcct, amt - bal);
        }
        vm.startPrank(creditAcct);
        debtToken.approve(address(market), amt);
        try market.repay(amt, 0, creditAcct) {} catch {}
        vm.stopPrank();
    }

    function act_repayByShares(uint256 raw) external {
        uint256 shares = market.borrowSharesOf(creditAcct);
        if (shares == 0) return;
        uint256 s = (raw % shares) + 1;
        uint256 debt = market.accountDebtAssets(creditAcct);
        uint256 bal = debtToken.balanceOf(creditAcct);
        if (bal < debt + 10) {
            debtToken.mint(creditAcct, (debt + 10) - bal);
        }
        vm.startPrank(creditAcct);
        debtToken.approve(address(market), debt + 10);
        try market.repay(0, s, creditAcct) {} catch {}
        vm.stopPrank();
    }

    function act_zeroRepayProbe() external {
        vm.prank(attacker);
        try market.repay(0, 0, creditAcct) {} catch {}
    }
}

contract CreditLineInvariantTest is TestBase {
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
    CreditLens internal lens;
    CreditLineInvariantHandler internal handler;

    address internal feeRecipient = address(0xC101);
    address internal creditAcct = address(0xC102);
    address internal attacker = address(0xC103);

    address[] internal _targets;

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
        lens = new CreditLens(address(debtToken), address(controller), address(market));

        controller.setMarketAndLiquidator(address(market), address(liquidator));
        market.setLiquidationEngine(address(liquidator));
        debtToken.configureMarket(address(market), true, true, 1_312_500e18);

        handler = new CreditLineInvariantHandler(
            colToken,
            colFeed,
            debtToken,
            escrow,
            controller,
            market,
            liquidator,
            creditAcct,
            attacker
        );
        debtToken.configureMarket(address(handler), true, false, type(uint256).max);
        _targets.push(address(handler));
    }

    function targetContracts() public view returns (address[] memory) {
        return _targets;
    }

    function invariant_creditLineAccountingAndEscrowParity() public view {
        // 1. Controller locked shares must strictly equal actual escrow vault share balance.
        assertEq(
            escrow.balanceOf(address(controller)),
            controller.totalLockedShares(address(colToken)),
            "escrow share parity broken"
        );
        assertEq(
            controller.lockedShares(creditAcct, address(colToken)),
            controller.totalLockedShares(address(colToken)),
            "account vs total locked shares mismatch"
        );

        // 2. Debt assets and shares must stay strictly coupled (never 0 assets with stranded nonzero shares).
        assertTrue(lens.debtShareInvariantOk(), "terminal borrow share invariant violated");
        assertEq(market.borrowSharesOf(creditAcct), market.totalBorrowedShares(), "borrow shares conservation mismatch");

        // 3. Minter ceiling must never be exceeded.
        assertLe(
            debtToken.marketMinted(address(market)),
            debtToken.minterCeiling(address(market)),
            "minter ceiling exceeded"
        );
    }
}
