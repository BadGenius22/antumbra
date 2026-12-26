// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {VaultAccessControl} from "./VaultAccessControl.sol";
import {VaultMathLib} from "./VaultMathLib.sol";
import {YieldStrategyAdapter} from "./YieldStrategyAdapter.sol";

/// @title ManagedYieldVault
/// @notice Pooled ERC20 yield vault allocating idle liquidity to a strategy adapter and accruing performance fees.
contract ManagedYieldVault {
    uint256 public constant VIRTUAL_SHARES = 1_000;
    uint256 public constant VIRTUAL_ASSETS = 1;
    uint256 public constant MAX_FEE_BPS = 2_500;

    MockERC20 public immutable asset;
    YieldStrategyAdapter public immutable strategy;
    VaultAccessControl public immutable access;

    uint256 public feeBps;
    uint256 public totalShares;
    uint256 public trackedIdle;
    uint256 public accruedFees;

    mapping(address => uint256) public sharesOf;

    event Deposited(address indexed caller, address indexed receiver, uint256 assets, uint256 shares);
    event Withdrawn(address indexed caller, address indexed receiver, uint256 assets, uint256 shares);
    event StrategyAllocated(uint256 amount);
    event StrategyRecalled(uint256 amount);
    event YieldHarvested(uint256 grossProfit, uint256 fee);
    event FeesSwept(address indexed to, uint256 amount);

    modifier whenNotPaused() {
        require(!access.paused(), "PAUSED");
        _;
    }

    modifier onlyOperator() {
        require(msg.sender == access.owner() || access.isOperator(msg.sender), "ONLY_OPERATOR");
        _;
    }

    modifier onlyOwner() {
        require(msg.sender == access.owner(), "ONLY_OWNER");
        _;
    }

    constructor(address _asset, address _strategy, address _access, uint256 _feeBps) {
        require(_asset != address(0) && _strategy != address(0) && _access != address(0), "ZERO_ADDR");
        require(_feeBps <= MAX_FEE_BPS, "FEE_TOO_HIGH");
        asset = MockERC20(_asset);
        strategy = YieldStrategyAdapter(_strategy);
        access = VaultAccessControl(_access);
        feeBps = _feeBps;
    }

    function totalAssets() public view returns (uint256) {
        uint256 bal = asset.balanceOf(address(this));
        uint256 idle = bal > accruedFees ? bal - accruedFees : 0;
        return idle + strategy.totalDeployed();
    }

    function previewDeposit(uint256 assets) public view returns (uint256) {
        uint256 supply = totalShares;
        uint256 ta = totalAssets();
        if (supply == 0 || ta == 0) return assets;
        return VaultMathLib.mulDivDown(assets, supply, ta);
    }

    function previewMint(uint256 shares) public view returns (uint256) {
        uint256 supply = totalShares;
        uint256 ta = totalAssets();
        if (supply == 0 || ta == 0) return shares;
        return VaultMathLib.mulDivUp(shares, ta, supply);
    }

    function previewWithdraw(uint256 assets) public view returns (uint256) {
        uint256 supply = totalShares;
        uint256 ta = totalAssets();
        if (supply == 0 || ta == 0) return assets;
        return VaultMathLib.mulDivUp(assets, supply, ta);
    }

    function previewRedeem(uint256 shares) public view returns (uint256) {
        uint256 supply = totalShares;
        if (supply == 0) return shares;
        return VaultMathLib.mulDivDown(shares, totalAssets(), supply);
    }

    function deposit(uint256 assets, address receiver) external whenNotPaused returns (uint256 shares) {
        require(receiver != address(0), "ZERO_RECEIVER");
        require(assets > 0, "ZERO_AMOUNT");
        shares = previewDeposit(assets);

        require(asset.transferFrom(msg.sender, address(this), assets), "DEPOSIT_TRANSFER_FAILED");
        trackedIdle += assets;
        totalShares += shares;
        sharesOf[receiver] += shares;
        emit Deposited(msg.sender, receiver, assets, shares);
    }

    function mint(uint256 shares, address receiver) external whenNotPaused returns (uint256 assets) {
        require(receiver != address(0), "ZERO_RECEIVER");
        require(shares > 0, "ZERO_SHARES");
        assets = previewMint(shares);
        require(assets > 0, "ZERO_ASSETS");

        if (assets > 0) {
            require(asset.transferFrom(msg.sender, address(this), assets), "MINT_TRANSFER_FAILED");
            trackedIdle += assets;
        }
        totalShares += shares;
        sharesOf[receiver] += shares;
        emit Deposited(msg.sender, receiver, assets, shares);
    }

    function withdraw(uint256 assets, address receiver) external whenNotPaused returns (uint256 shares) {
        require(receiver != address(0), "ZERO_RECEIVER");
        require(assets > 0, "ZERO_AMOUNT");
        shares = previewWithdraw(assets);
        require(shares > 0, "ZERO_SHARES");
        require(sharesOf[msg.sender] >= shares, "INSUFFICIENT_SHARES");
        require(trackedIdle >= assets, "INSUFFICIENT_IDLE");

        sharesOf[msg.sender] -= shares;
        totalShares -= shares;
        trackedIdle -= assets;
        require(asset.transfer(receiver, assets), "WITHDRAW_TRANSFER_FAILED");
        emit Withdrawn(msg.sender, receiver, assets, shares);
    }

    function redeem(uint256 shares, address receiver) external whenNotPaused returns (uint256 assets) {
        require(receiver != address(0), "ZERO_RECEIVER");
        require(shares > 0 && sharesOf[msg.sender] >= shares, "INSUFFICIENT_SHARES");
        assets = previewRedeem(shares);
        require(assets > 0, "ZERO_ASSETS");
        require(trackedIdle >= assets, "INSUFFICIENT_IDLE");

        sharesOf[msg.sender] -= shares;
        totalShares -= shares;
        trackedIdle -= assets;
        require(asset.transfer(receiver, assets), "REDEEM_TRANSFER_FAILED");
        emit Withdrawn(msg.sender, receiver, assets, shares);
    }

    function allocateToStrategy(uint256 amount) external onlyOperator whenNotPaused {
        require(amount > 0 && trackedIdle >= amount, "INSUFFICIENT_IDLE");
        trackedIdle -= amount;
        require(asset.approve(address(strategy), amount), "APPROVE_FAILED");
        strategy.deploy(amount);
        emit StrategyAllocated(amount);
    }

    function recallFromStrategy(uint256 amount) external onlyOperator {
        require(amount > 0, "ZERO_AMOUNT");
        strategy.recall(amount);
        trackedIdle += amount;
        emit StrategyRecalled(amount);
    }

    function harvestYield(uint256 profit) external onlyOperator {
        require(profit > 0, "ZERO_PROFIT");
        strategy.forwardYield(profit);
        uint256 fee = VaultMathLib.applyBpsUp(profit, feeBps);
        if (fee > profit) fee = profit;
        accruedFees += fee;
        trackedIdle += (profit - fee);
        emit YieldHarvested(profit, fee);
    }

    function sweepProtocolFees(address to) external onlyOwner returns (uint256 swept) {
        require(to != address(0), "ZERO_TO");
        swept = asset.balanceOf(address(this));
        require(swept > 0, "NO_FEES");
        accruedFees = 0;
        require(asset.transfer(to, swept), "SWEEP_FAILED");
        emit FeesSwept(to, swept);
    }
}
