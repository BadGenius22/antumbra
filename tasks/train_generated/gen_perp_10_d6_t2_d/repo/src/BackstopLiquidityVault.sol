// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./PerpAccessControl.sol";
import "./PerpMathLib.sol";

contract BackstopLiquidityVault {
    using PerpMathLib for uint256;

    uint256 public constant HOURS_PER_YEAR = 8_760;
    uint256 public constant MAX_CHARGE_HOURS = HOURS_PER_YEAR;
    uint256 public constant VIRTUAL_OFFSET = 1e6;

    MockERC20 public immutable collateralToken;
    PerpAccessControl public immutable accessControl;

    address public clearingHouse;
    address public feeRecipient;
    uint256 public maintenanceAprBps;
    uint256 public lastFeeCrystallizedAt;
    uint256 public totalLpShares;
    uint256 public reservedTraderPnl;

    mapping(address => uint256) public lpSharesOf;

    event ClearingHouseBound(address indexed ch);
    event LpDeposited(address indexed lp, uint256 assets, uint256 shares);
    event LpWithdrawn(address indexed lp, uint256 shares, uint256 assetsOut);
    event MaintenanceFeeCrystallized(uint256 chargeableHours, uint256 feeSharesMinted);
    event ReservedTraderPnlUpdated(uint256 newReservedPnl);

    modifier onlyAdmin() {
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }

    constructor(address collateralToken_, address accessControl_, address feeRecipient_) {
        require(collateralToken_ != address(0) && accessControl_ != address(0) && feeRecipient_ != address(0), "ZERO_ADDR");
        collateralToken = MockERC20(collateralToken_);
        accessControl = PerpAccessControl(accessControl_);
        feeRecipient = feeRecipient_;
        maintenanceAprBps = 500;
        lastFeeCrystallizedAt = block.timestamp;
    }

    function setClearingHouse(address ch_) external onlyAdmin {
        require(ch_ != address(0), "ZERO_CH");
        clearingHouse = ch_;
        emit ClearingHouseBound(ch_);
    }

    function setReservedTraderPnl(uint256 amount) external {
        require(
            msg.sender == clearingHouse || accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_CH_OR_ADMIN"
        );
        reservedTraderPnl = amount;
        emit ReservedTraderPnlUpdated(amount);
    }

    function lpNetAssets() public view returns (uint256) {
        uint256 rawBal = collateralToken.balanceOf(address(this));
        return rawBal > reservedTraderPnl ? rawBal - reservedTraderPnl : 0;
    }

    function depositLp(uint256 assets) external returns (uint256 shares) {
        require(assets > 0, "ZERO_ASSETS");
        uint256 nav = lpNetAssets();
        shares = PerpMathLib.mulDivDown(assets, totalLpShares + VIRTUAL_OFFSET, nav + VIRTUAL_OFFSET);
        require(shares > 0, "ZERO_SHARES");
        require(collateralToken.transferFrom(msg.sender, address(this), assets), "PULL_FAIL");
        lpSharesOf[msg.sender] += shares;
        totalLpShares += shares;
        emit LpDeposited(msg.sender, assets, shares);
    }

    function withdrawLp(uint256 shares, address receiver) external returns (uint256 assetsOut) {
        require(receiver != address(0) && shares > 0 && lpSharesOf[msg.sender] >= shares, "INVALID_WITHDRAW");
        uint256 nav = lpNetAssets();
        assetsOut = PerpMathLib.mulDivDown(shares, nav, totalLpShares);
        require(assetsOut <= nav, "EXCEEDS_FREE_LP_NAV");
        lpSharesOf[msg.sender] -= shares;
        totalLpShares -= shares;
        require(collateralToken.transfer(receiver, assetsOut), "TRANSFER_FAIL");
        emit LpWithdrawn(msg.sender, shares, assetsOut);
    }

    function crystallizeMaintenanceFee() external returns (uint256 feeShares) {
        uint256 elapsed = block.timestamp > lastFeeCrystallizedAt ? block.timestamp - lastFeeCrystallizedAt : 0;
        uint256 chargeableHours = elapsed / 1 hours;
        if (chargeableHours > MAX_CHARGE_HOURS) {
            chargeableHours = MAX_CHARGE_HOURS;
        }
        if (chargeableHours == 0 || totalLpShares == 0) return 0;
        lastFeeCrystallizedAt = block.timestamp;

        uint256 feeBpsTotal = (maintenanceAprBps * chargeableHours) / HOURS_PER_YEAR;
        if (feeBpsTotal == 0) return 0;
        if (feeBpsTotal >= PerpMathLib.BPS) {
            feeBpsTotal = PerpMathLib.BPS - 1;
        }
        feeShares = PerpMathLib.mulDivDown(totalLpShares, feeBpsTotal, PerpMathLib.BPS - feeBpsTotal);
        if (feeShares > 0) {
            lpSharesOf[feeRecipient] += feeShares;
            totalLpShares += feeShares;
            emit MaintenanceFeeCrystallized(chargeableHours, feeShares);
        }
    }
}
