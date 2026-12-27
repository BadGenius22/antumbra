// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {CreditMathLib} from "./CreditMathLib.sol";

/// @title CollateralEscrowVault
/// @notice ERC4626-style yield-bearing collateral escrow vault whose share exchange rate tracks accrued yield and drawdowns.
contract CollateralEscrowVault {
    MockERC20 public immutable asset;
    address public immutable admin;

    string public name;
    string public symbol;
    uint8 public immutable decimals;

    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;

    event Deposit(address indexed caller, address indexed owner, uint256 assets, uint256 shares);
    event Withdraw(address indexed caller, address indexed receiver, address indexed owner, uint256 assets, uint256 shares);
    event YieldDonated(address indexed donor, uint256 assets);
    event StrategyLossRealized(address indexed sink, uint256 assets);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    constructor(address _asset, string memory _name, string memory _symbol) {
        require(_asset != address(0), "ZERO_ASSET");
        asset = MockERC20(_asset);
        admin = msg.sender;
        name = _name;
        symbol = _symbol;
        decimals = MockERC20(_asset).decimals();
    }

    function totalAssets() public view returns (uint256) {
        return asset.balanceOf(address(this));
    }

    function convertToShares(uint256 assets) public view returns (uint256) {
        uint256 supply = totalSupply;
        uint256 ta = totalAssets();
        if (supply == 0 || ta == 0) {
            return assets;
        }
        return CreditMathLib.mulDivDown(assets, supply, ta);
    }

    function convertToAssets(uint256 shares) public view returns (uint256) {
        uint256 supply = totalSupply;
        uint256 ta = totalAssets();
        if (supply == 0 || ta == 0) {
            return shares;
        }
        return CreditMathLib.mulDivDown(shares, ta, supply);
    }

    function previewDeposit(uint256 assets) external view returns (uint256) {
        return convertToShares(assets);
    }

    function previewWithdraw(uint256 assets) public view returns (uint256) {
        uint256 supply = totalSupply;
        uint256 ta = totalAssets();
        if (supply == 0 || ta == 0) {
            return assets;
        }
        return CreditMathLib.mulDivUp(assets, supply, ta);
    }

    function previewRedeem(uint256 shares) public view returns (uint256) {
        return convertToAssets(shares);
    }

    function deposit(uint256 assets, address receiver) external returns (uint256 shares) {
        require(assets > 0 && receiver != address(0), "INVALID_DEPOSIT");
        shares = convertToShares(assets);
        require(shares > 0, "ZERO_SHARES");

        require(asset.transferFrom(msg.sender, address(this), assets), "PULL_FAILED");
        totalSupply += shares;
        balanceOf[receiver] += shares;
        emit Deposit(msg.sender, receiver, assets, shares);
    }

    function withdraw(uint256 assets, address receiver, address owner) external returns (uint256 shares) {
        require(assets > 0 && receiver != address(0), "INVALID_WITHDRAW");
        require(msg.sender == owner, "ONLY_OWNER");
        shares = previewWithdraw(assets);
        require(balanceOf[owner] >= shares, "INSUFFICIENT_SHARES");

        balanceOf[owner] -= shares;
        totalSupply -= shares;
        require(asset.transfer(receiver, assets), "SEND_FAILED");
        emit Withdraw(msg.sender, receiver, owner, assets, shares);
    }

    function redeem(uint256 shares, address receiver, address owner) external returns (uint256 assets) {
        require(shares > 0 && receiver != address(0), "INVALID_REDEEM");
        require(msg.sender == owner, "ONLY_OWNER");
        require(balanceOf[owner] >= shares, "INSUFFICIENT_SHARES");

        assets = previewRedeem(shares);
        balanceOf[owner] -= shares;
        totalSupply -= shares;
        require(asset.transfer(receiver, assets), "SEND_FAILED");
        emit Withdraw(msg.sender, receiver, owner, assets, shares);
    }

    function donateYield(uint256 assets) external {
        require(assets > 0, "ZERO_YIELD");
        require(asset.transferFrom(msg.sender, address(this), assets), "YIELD_PULL_FAILED");
        emit YieldDonated(msg.sender, assets);
    }

    function realizeStrategyLoss(address sink, uint256 assets) external onlyAdmin {
        require(sink != address(0) && assets > 0, "INVALID_LOSS");
        require(assets < totalAssets(), "LOSS_EXCEEDS_ASSETS");
        require(asset.transfer(sink, assets), "LOSS_TRANSFER_FAILED");
        emit StrategyLossRealized(sink, assets);
    }
}
