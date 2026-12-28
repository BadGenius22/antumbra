// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./PerpAccessControl.sol";

contract InsuranceFundBackstop {
    MockERC20 public immutable collateralToken;
    PerpAccessControl public immutable accessControl;

    address public clearingHouse;
    uint256 public insuranceReserve;
    uint256 public totalDeficitsCovered;
    uint256 public uncoveredAdlDeficit;

    event ClearingHouseBound(address indexed ch);
    event InsuranceFunded(address indexed funder, uint256 amount, uint256 newReserve);
    event BadDebtCovered(uint256 requested, uint256 paidFromInsurance, uint256 remainingAdlDeficit);

    modifier onlyAdmin() {
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }

    modifier onlyClearingHouse() {
        require(msg.sender == clearingHouse, "ONLY_CH");
        _;
    }

    constructor(address collateralToken_, address accessControl_) {
        require(collateralToken_ != address(0) && accessControl_ != address(0), "ZERO_ADDR");
        collateralToken = MockERC20(collateralToken_);
        accessControl = PerpAccessControl(accessControl_);
    }

    function setClearingHouse(address ch_) external onlyAdmin {
        require(ch_ != address(0), "ZERO_CH");
        clearingHouse = ch_;
        emit ClearingHouseBound(ch_);
    }

    function fundInsurance(uint256 amount) external {
        require(amount > 0, "ZERO_AMOUNT");
        require(collateralToken.transferFrom(msg.sender, address(this), amount), "PULL_FAIL");
        insuranceReserve += amount;
        emit InsuranceFunded(msg.sender, amount, insuranceReserve);
    }

    function receivePenalty(uint256 amount) external onlyClearingHouse {
        if (amount == 0) return;
        insuranceReserve += amount;
    }

    function coverBadDebt(uint256 deficit) external onlyClearingHouse returns (uint256 covered, uint256 adlResidual) {
        if (deficit == 0) return (0, 0);
        covered = deficit > insuranceReserve ? insuranceReserve : deficit;
        adlResidual = deficit - covered;
        if (covered > 0) {
            insuranceReserve -= covered;
            totalDeficitsCovered += covered;
            require(collateralToken.transfer(clearingHouse, covered), "INSURANCE_PAY_FAIL");
        }
        if (adlResidual > 0) {
            uncoveredAdlDeficit += adlResidual;
        }
        emit BadDebtCovered(deficit, covered, adlResidual);
    }
}
