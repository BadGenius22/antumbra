// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {DeskAccountingLib} from "./DeskAccountingLib.sol";

/// @title DeskYieldAllocator
/// @notice Allocates reserve collateral across whitelisted yield venues under per-venue exposure caps and harvests yield with protocol fees.
contract DeskYieldAllocator {
    struct VenueConfig {
        address vault;
        uint256 maxAllocation;
        uint256 allocated;
        bool active;
    }

    uint256 public constant MAX_FEE_BPS = 2_000;

    MockERC20 public immutable collateral;
    address public immutable admin;
    uint256 public performanceFeeBps;
    uint256 public totalAllocated;
    uint256 public accruedPerformanceFees;

    mapping(address => bool) public isOperator;
    mapping(bytes32 => VenueConfig) public venues;

    event OperatorUpdated(address indexed operator, bool allowed);
    event VenueConfigured(bytes32 indexed venueId, address indexed vault, uint256 maxAllocation, bool active);
    event AllocatedToVenue(bytes32 indexed venueId, uint256 amount, uint256 newVenueAllocated);
    event RecalledFromVenue(bytes32 indexed venueId, uint256 amount, uint256 newVenueAllocated);
    event ProfitHarvested(bytes32 indexed venueId, uint256 grossProfit, uint256 feeAmount, uint256 netProfit);
    event PerformanceFeesSwept(address indexed to, uint256 amount);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    modifier onlyOperator() {
        require(msg.sender == admin || isOperator[msg.sender], "ONLY_OPERATOR");
        _;
    }

    constructor(address _collateral, uint256 _performanceFeeBps) {
        require(_collateral != address(0), "ZERO_COL");
        require(_performanceFeeBps <= MAX_FEE_BPS, "FEE_TOO_HIGH");
        collateral = MockERC20(_collateral);
        admin = msg.sender;
        performanceFeeBps = _performanceFeeBps;
        isOperator[msg.sender] = true;
    }

    function setOperator(address operator, bool allowed) external onlyAdmin {
        require(operator != address(0), "ZERO_OPERATOR");
        isOperator[operator] = allowed;
        emit OperatorUpdated(operator, allowed);
    }

    function configureVenue(
        bytes32 venueId,
        address venueVault,
        uint256 maxAllocation,
        bool active
    ) external onlyAdmin {
        require(venueId != bytes32(0) && venueVault != address(0), "INVALID_VENUE");
        VenueConfig storage cfg = venues[venueId];
        cfg.vault = venueVault;
        cfg.maxAllocation = maxAllocation;
        cfg.active = active;
        emit VenueConfigured(venueId, venueVault, maxAllocation, active);
    }

    function allocateToVenue(bytes32 venueId, uint256 amount) external onlyOperator {
        VenueConfig storage cfg = venues[venueId];
        require(cfg.active && cfg.vault != address(0), "VENUE_INACTIVE");
        require(amount > 0, "ZERO_AMOUNT");
        require(cfg.allocated + amount <= cfg.maxAllocation, "VENUE_CAP_EXCEEDED");
        require(collateral.balanceOf(address(this)) >= accruedPerformanceFees + amount, "INSUFFICIENT_IDLE");

        cfg.allocated += amount;
        totalAllocated += amount;
        require(collateral.transfer(cfg.vault, amount), "ALLOC_TRANSFER_FAILED");
        emit AllocatedToVenue(venueId, amount, cfg.allocated);
    }

    function recallFromVenue(bytes32 venueId, uint256 amount) external onlyOperator {
        VenueConfig storage cfg = venues[venueId];
        require(cfg.vault != address(0), "UNKNOWN_VENUE");
        require(amount > 0 && amount <= cfg.allocated, "INVALID_RECALL");

        cfg.allocated -= amount;
        totalAllocated -= amount;
        require(collateral.transferFrom(msg.sender, address(this), amount), "RECALL_PULL_FAILED");
        emit RecalledFromVenue(venueId, amount, cfg.allocated);
    }

    function harvestProfit(bytes32 venueId, uint256 grossProfit)
        external
        onlyOperator
        returns (uint256 feeAmount, uint256 netProfit)
    {
        VenueConfig storage cfg = venues[venueId];
        require(cfg.vault != address(0), "UNKNOWN_VENUE");
        require(grossProfit > 0, "ZERO_PROFIT");

        require(collateral.transferFrom(msg.sender, address(this), grossProfit), "HARVEST_PULL_FAILED");
        feeAmount = DeskAccountingLib.feeAmountUp(grossProfit, performanceFeeBps);
        if (feeAmount > grossProfit) {
            feeAmount = grossProfit;
        }
        netProfit = grossProfit - feeAmount;
        accruedPerformanceFees += feeAmount;
        emit ProfitHarvested(venueId, grossProfit, feeAmount, netProfit);
    }

    function sweepPerformanceFees(address to) external onlyAdmin returns (uint256 swept) {
        require(to != address(0), "ZERO_TO");
        swept = accruedPerformanceFees;
        require(swept > 0, "NO_FEES");
        accruedPerformanceFees = 0;
        require(collateral.transfer(to, swept), "SWEEP_FAILED");
        emit PerformanceFeesSwept(to, swept);
    }

    function remainingVenueCapacity(bytes32 venueId) external view returns (uint256) {
        VenueConfig memory cfg = venues[venueId];
        if (!cfg.active || cfg.allocated >= cfg.maxAllocation) return 0;
        return cfg.maxAllocation - cfg.allocated;
    }

    function totalManagedCollateral() external view returns (uint256) {
        uint256 idle = DeskAccountingLib.liquidSurplus(collateral.balanceOf(address(this)), accruedPerformanceFees);
        return idle + totalAllocated;
    }
}
