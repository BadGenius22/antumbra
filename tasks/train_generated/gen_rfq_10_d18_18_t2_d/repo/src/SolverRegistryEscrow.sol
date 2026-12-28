// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./SettlementAccessControl.sol";

contract SolverRegistryEscrow {
    MockERC20 public immutable bondToken;
    SettlementAccessControl public immutable accessControl;

    uint256 public minSolverBond;
    uint256 public totalBonded;
    uint256 public totalSlashed;

    struct SolverInfo {
        bool registered;
        uint256 bondAmount;
        uint256 fillsCompleted;
        uint256 lastFillAt;
    }

    mapping(address => SolverInfo) public solvers;

    event SolverRegistered(address indexed solver, uint256 bondAmount);
    event SolverBondAdded(address indexed solver, uint256 amount, uint256 newBond);
    event SolverBondWithdrawn(address indexed solver, uint256 amount, uint256 remainingBond);
    event SolverSlashed(address indexed solver, uint256 amount, address indexed treasury);

    modifier onlyAdmin() {
        require(
            accessControl.hasRole(accessControl.SOLVER_ADMIN_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_SOLVER_ADMIN"
        );
        _;
    }

    constructor(address bondToken_, address accessControl_) {
        require(bondToken_ != address(0) && accessControl_ != address(0), "ZERO_ADDR");
        bondToken = MockERC20(bondToken_);
        accessControl = SettlementAccessControl(accessControl_);
        minSolverBond = 1500;
    }

    function registerSolver(uint256 bondAmount) external {
        require(bondAmount >= minSolverBond, "BOND_TOO_LOW");
        require(bondToken.transferFrom(msg.sender, address(this), bondAmount), "BOND_PULL_FAIL");
        SolverInfo storage info = solvers[msg.sender];
        info.registered = true;
        info.bondAmount += bondAmount;
        totalBonded += bondAmount;
        emit SolverRegistered(msg.sender, info.bondAmount);
    }

    function addBond(uint256 amount) external {
        require(amount > 0 && solvers[msg.sender].registered, "NOT_REGISTERED");
        require(bondToken.transferFrom(msg.sender, address(this), amount), "BOND_PULL_FAIL");
        solvers[msg.sender].bondAmount += amount;
        totalBonded += amount;
        emit SolverBondAdded(msg.sender, amount, solvers[msg.sender].bondAmount);
    }

    function withdrawBond(uint256 amount) external {
        SolverInfo storage info = solvers[msg.sender];
        require(info.bondAmount >= amount && amount > 0, "INSUFFICIENT_BOND");
        info.bondAmount -= amount;
        totalBonded -= amount;
        if (info.bondAmount < minSolverBond) {
            info.registered = false;
        }
        require(bondToken.transfer(msg.sender, amount), "BOND_TRANSFER_FAIL");
        emit SolverBondWithdrawn(msg.sender, amount, info.bondAmount);
    }

    function slashSolver(address solver, uint256 amount, address treasury) external onlyAdmin {
        require(treasury != address(0), "ZERO_TREASURY");
        SolverInfo storage info = solvers[solver];
        uint256 seize = amount > info.bondAmount ? info.bondAmount : amount;
        info.bondAmount -= seize;
        totalBonded -= seize;
        totalSlashed += seize;
        if (info.bondAmount < minSolverBond) {
            info.registered = false;
        }
        require(bondToken.transfer(treasury, seize), "SLASH_TRANSFER_FAIL");
        emit SolverSlashed(solver, seize, treasury);
    }

    function isActiveSolver(address solver) external view returns (bool) {
        SolverInfo storage info = solvers[solver];
        return info.registered && info.bondAmount >= minSolverBond;
    }
}
