// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./StrategyAllocationRouter.sol";
import "./VaultAccessControl.sol";
import "./VaultComplianceRegistry.sol";
import "./VaultFeeController.sol";
import "./VaultMathLib.sol";
import "./VaultOutflowGuard.sol";

contract ManagedYieldVault {
    using VaultMathLib for uint256;

    uint256 public constant VIRTUAL_SHARES = 1e6;
    uint256 public constant VIRTUAL_ASSETS = 1e6;
    uint256 public constant MIN_DEPOSIT = 1000;

    string public name;
    string public symbol;
    uint8 public immutable decimals;

    MockERC20 public immutable asset;
    VaultAccessControl public immutable accessControl;
    VaultComplianceRegistry public immutable compliance;
    VaultOutflowGuard public immutable outflowGuard;
    StrategyAllocationRouter public immutable strategyRouter;
    VaultFeeController public immutable feeController;

    address public cooldownDesk;
    bool public immutable enforceOutflowGuard;

    uint256 public totalSupply;
    uint256 public idleTrackedAssets;
    uint256 public totalDepositsVolume;
    uint256 public totalRedemptionsVolume;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    event Deposited(address indexed caller, address indexed receiver, uint256 assets, uint256 shares);
    event Redeemed(address indexed owner, address indexed receiver, uint256 shares, uint256 assetsOut, uint256 exitFee);
    event CooldownDeskBound(address indexed desk);

    modifier notPaused() {
        require(!accessControl.paused(), "VAULT_PAUSED");
        _;
    }

    modifier onlyAdmin() {
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }

    modifier onlyDesk() {
        require(msg.sender == cooldownDesk, "ONLY_DESK");
        _;
    }

    constructor(
        string memory name_,
        string memory symbol_,
        address asset_,
        address accessControl_,
        address compliance_,
        address outflowGuard_,
        address strategyRouter_,
        address feeController_
    ) {
        name = name_;
        symbol = symbol_;
        asset = MockERC20(asset_);
        decimals = MockERC20(asset_).decimals();
        accessControl = VaultAccessControl(accessControl_);
        compliance = VaultComplianceRegistry(compliance_);
        outflowGuard = VaultOutflowGuard(outflowGuard_);
        strategyRouter = StrategyAllocationRouter(strategyRouter_);
        feeController = VaultFeeController(feeController_);
        enforceOutflowGuard = false;
    }

    function setCooldownDesk(address desk_) external onlyAdmin {
        require(desk_ != address(0), "ZERO_DESK");
        cooldownDesk = desk_;
        emit CooldownDeskBound(desk_);
    }

    function totalAssets() public view returns (uint256) {
        return idleTrackedAssets + strategyRouter.managedAssets();
    }

    function convertToShares(uint256 assets) public view returns (uint256) {
        uint256 supply = totalSupply;
        uint256 nav = totalAssets();
        if (supply == 0 || nav == 0) return assets;
        return VaultMathLib.mulDivDown(assets, supply, nav);
    }

    function convertToAssets(uint256 shares) public view returns (uint256) {
        uint256 supply = totalSupply;
        if (supply == 0) return shares;
        return VaultMathLib.mulDivDown(shares, totalAssets(), supply);
    }

    function previewDeposit(uint256 assets) external view returns (uint256) {
        return convertToShares(assets);
    }

    function previewRedeem(uint256 shares) external view returns (uint256) {
        uint256 gross = convertToAssets(shares);
        uint256 fee = feeController.previewExitFee(gross);
        return gross > fee ? gross - fee : 0;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transfer(address to, uint256 amount) external notPaused returns (bool) {
        require(compliance.checkTransferActors(msg.sender, msg.sender, to), "COMPLIANCE_BLOCKED");
        _transfer(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external notPaused returns (bool) {
        require(compliance.checkTransferActors(msg.sender, from, to), "COMPLIANCE_BLOCKED");
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) {
            require(allowed >= amount, "INSUFFICIENT_ALLOWANCE");
            unchecked {
                allowance[from][msg.sender] = allowed - amount;
            }
        }
        _transfer(from, to, amount);
        return true;
    }

    function deposit(uint256 assets, address receiver) external notPaused returns (uint256 shares) {
        require(receiver != address(0), "ZERO_RECEIVER");
        require(assets >= MIN_DEPOSIT, "BELOW_MIN_DEPOSIT");
        require(compliance.checkTransferActors(msg.sender, msg.sender, receiver), "COMPLIANCE_BLOCKED");

        shares = convertToShares(assets);
        require(shares > 0, "ZERO_SHARES");

        require(asset.transferFrom(msg.sender, address(this), assets), "TRANSFER_FAIL");
        idleTrackedAssets += assets;
        totalDepositsVolume += assets;
        _mint(receiver, shares);
        emit Deposited(msg.sender, receiver, assets, shares);
    }

    function redeem(uint256 shares, address receiver) external notPaused returns (uint256 assetsOut) {
        require(receiver != address(0), "ZERO_RECEIVER");
        require(shares > 0, "ZERO_SHARES");
        require(compliance.checkTransferActors(msg.sender, msg.sender, receiver), "COMPLIANCE_BLOCKED");
        assetsOut = _executeRedeem(msg.sender, receiver, shares);
    }

    function escrowSharesForCooldown(address from, address to, uint256 shares) external onlyDesk {
        require(compliance.checkAccount(from), "COMPLIANCE_BLOCKED");
        _transfer(from, to, shares);
    }

    function releaseEscrowedShares(address from, address to, uint256 shares) external onlyDesk {
        _transfer(from, to, shares);
    }

    function settleRedemption(
        address shareOwner,
        address receiver,
        uint256 shares,
        bool
    ) external onlyDesk returns (uint256 assetsOut) {
        require(compliance.checkAccount(receiver), "COMPLIANCE_BLOCKED");
        assetsOut = _executeRedeem(shareOwner, receiver, shares);
    }

    function settleEmergencyExit(
        address shareOwner,
        address receiver,
        uint256 sharesToBurn,
        uint256 maxAssetsOut
    ) external onlyDesk returns (uint256 assetsOut) {
        require(compliance.checkAccount(receiver), "COMPLIANCE_BLOCKED");
        uint256 fullValue = convertToAssets(sharesToBurn);
        assetsOut = fullValue > maxAssetsOut ? maxAssetsOut : fullValue;
        _burn(shareOwner, sharesToBurn);
        _ensureIdleLiquidity(assetsOut);
        idleTrackedAssets -= assetsOut;
        totalRedemptionsVolume += assetsOut;
        require(asset.transfer(receiver, assetsOut), "TRANSFER_FAIL");
        emit Redeemed(shareOwner, receiver, sharesToBurn, assetsOut, 0);
    }

    function allocateToStrategy(uint256 amount) external notPaused {
        require(
            accessControl.hasRole(accessControl.STRATEGIST_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_STRATEGIST"
        );
        require(amount > 0 && amount <= idleTrackedAssets, "INSUFFICIENT_IDLE");
        uint256 nav = totalAssets();
        idleTrackedAssets -= amount;
        asset.approve(address(strategyRouter), amount);
        strategyRouter.deployToStrategy(amount, nav);
    }

    function recallFromStrategy(uint256 amount) external {
        require(
            accessControl.hasRole(accessControl.STRATEGIST_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_STRATEGIST"
        );
        uint256 recalled = strategyRouter.recallFromStrategy(amount, address(this));
        idleTrackedAssets += recalled;
    }

    function crystallizeFees() external returns (uint256 feeShares, uint256 feeAssets) {
        require(
            accessControl.hasRole(accessControl.FEE_MANAGER_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.KEEPER_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_FEE_MANAGER"
        );
        (feeShares, feeAssets) = feeController.crystallizePerformanceFee(totalAssets(), totalSupply);
        if (feeShares > 0) {
            _mint(feeController.feeRecipient(), feeShares);
        }
    }

    function _executeRedeem(address owner, address receiver, uint256 shares) internal returns (uint256 assetsOut) {
        uint256 grossAssets = convertToAssets(shares);
        require(grossAssets > 0, "ZERO_ASSETS_OUT");
        if (enforceOutflowGuard) {
            outflowGuard.consumeOutflow(grossAssets, totalAssets());
        }
        uint256 exitFee = feeController.previewExitFee(grossAssets);
        assetsOut = grossAssets - exitFee;

        _burn(owner, shares);
        _ensureIdleLiquidity(grossAssets);
        idleTrackedAssets -= grossAssets;
        totalRedemptionsVolume += assetsOut;

        if (exitFee > 0) {
            feeController.recordExitFee(exitFee);
            require(asset.transfer(feeController.feeRecipient(), exitFee), "FEE_TRANSFER_FAIL");
        }
        require(asset.transfer(receiver, assetsOut), "TRANSFER_FAIL");
        emit Redeemed(owner, receiver, shares, assetsOut, exitFee);
    }

    function _ensureIdleLiquidity(uint256 needed) internal {
        if (idleTrackedAssets >= needed) return;
        uint256 shortfall = needed - idleTrackedAssets;
        uint256 recalled = strategyRouter.recallFromStrategy(shortfall, address(this));
        idleTrackedAssets += recalled;
        require(idleTrackedAssets >= needed, "INSUFFICIENT_VAULT_LIQUIDITY");
    }

    function _mint(address to, uint256 amount) internal {
        require(to != address(0), "ZERO_TO");
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    function _burn(address from, uint256 amount) internal {
        uint256 bal = balanceOf[from];
        require(bal >= amount, "INSUFFICIENT_SHARES");
        unchecked {
            balanceOf[from] = bal - amount;
        }
        totalSupply -= amount;
        emit Transfer(from, address(0), amount);
    }

    function _transfer(address from, address to, uint256 amount) internal {
        require(to != address(0), "ZERO_TO");
        uint256 bal = balanceOf[from];
        require(bal >= amount, "INSUFFICIENT_SHARES");
        unchecked {
            balanceOf[from] = bal - amount;
        }
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
    }
}
