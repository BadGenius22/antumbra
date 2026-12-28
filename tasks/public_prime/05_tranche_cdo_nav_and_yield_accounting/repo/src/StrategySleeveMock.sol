// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockAssetToken} from "./MockAssetToken.sol";

/// @title StrategySleeveMock
/// @notice Simulated leveraged yield sleeve holding collateral assets and tracking external debt liabilities.
contract StrategySleeveMock {
    MockAssetToken public immutable asset;
    address public immutable allocator;
    string public sleeveName;

    uint256 public collateralAssets;
    uint256 public debtAssets;
    bool public active;

    event SleeveFunded(uint256 amount, uint256 newCollateral);
    event SleeveWithdrawn(address indexed to, uint256 amount, uint256 newCollateral);
    event YieldAccrued(uint256 amount, uint256 newCollateral);
    event CollateralMarkedDown(uint256 lossAmount, uint256 newCollateral);
    event DebtAccrued(uint256 amount, uint256 newDebt);
    event DebtRepaid(uint256 amount, uint256 newDebt);
    event SleeveStatusUpdated(bool active);

    modifier onlyAllocator() {
        require(msg.sender == allocator, "ONLY_ALLOCATOR");
        _;
    }

    constructor(address _asset, address _allocator, string memory _sleeveName) {
        require(_asset != address(0) && _allocator != address(0), "ZERO_ADDR");
        asset = MockAssetToken(_asset);
        allocator = _allocator;
        sleeveName = _sleeveName;
        active = true;
    }

    function depositToSleeve(uint256 amount) external onlyAllocator {
        require(active, "SLEEVE_INACTIVE");
        if (amount == 0) return;
        require(asset.transferFrom(msg.sender, address(this), amount), "TRANSFER_FAIL");
        collateralAssets += amount;
        emit SleeveFunded(amount, collateralAssets);
    }

    function withdrawFromSleeve(uint256 amount, address to) external onlyAllocator returns (uint256 withdrawn) {
        require(to != address(0), "ZERO_TO");
        uint256 freeEquity = collateralAssets > debtAssets ? collateralAssets - debtAssets : 0;
        uint256 bal = asset.balanceOf(address(this));
        uint256 maxOut = freeEquity < bal ? freeEquity : bal;
        withdrawn = amount < maxOut ? amount : maxOut;
        if (withdrawn > 0) {
            collateralAssets -= withdrawn;
            require(asset.transfer(to, withdrawn), "TRANSFER_FAIL");
            emit SleeveWithdrawn(to, withdrawn, collateralAssets);
        }
    }

    function repaySleeveDebt(uint256 amount) external onlyAllocator returns (uint256 repaid) {
        if (amount == 0 || debtAssets == 0) return 0;
        repaid = amount < debtAssets ? amount : debtAssets;
        require(asset.transferFrom(msg.sender, address(this), repaid), "TRANSFER_FAIL");
        asset.burn(address(this), repaid);
        debtAssets -= repaid;
        emit DebtRepaid(repaid, debtAssets);
    }

    /// @notice Simulates realized yield entering the sleeve with matching underlying liquidity.
    function realizeYield(uint256 amount) external {
        if (amount == 0) return;
        asset.mint(address(this), amount);
        collateralAssets += amount;
        emit YieldAccrued(amount, collateralAssets);
    }

    /// @notice Simulates collateral value markdown and burns matching liquidity from the sleeve.
    function realizeCollateralLoss(uint256 lossAmount) external {
        uint256 applied = lossAmount > collateralAssets ? collateralAssets : lossAmount;
        if (applied == 0) return;
        collateralAssets -= applied;
        uint256 bal = asset.balanceOf(address(this));
        uint256 toBurn = applied < bal ? applied : bal;
        if (toBurn > 0) {
            asset.burn(address(this), toBurn);
        }
        emit CollateralMarkedDown(applied, collateralAssets);
    }

    /// @notice Simulates external borrow debt accrual (may exceed collateralAssets when underwater).
    function accrueDebtLiability(uint256 amount) external {
        if (amount == 0) return;
        debtAssets += amount;
        emit DebtAccrued(amount, debtAssets);
    }

    /// @notice Simulates partial or full external debt forgiveness or settlement.
    function reduceDebtLiability(uint256 amount) external {
        uint256 applied = amount > debtAssets ? debtAssets : amount;
        if (applied == 0) return;
        debtAssets -= applied;
        emit DebtRepaid(applied, debtAssets);
    }

    function setActive(bool _active) external onlyAllocator {
        active = _active;
        emit SleeveStatusUpdated(_active);
    }

    function signedNetAssets() external view returns (int256) {
        return int256(collateralAssets) - int256(debtAssets);
    }

    function withdrawableLiquidity() external view returns (uint256) {
        uint256 freeEquity = collateralAssets > debtAssets ? collateralAssets - debtAssets : 0;
        uint256 bal = asset.balanceOf(address(this));
        return freeEquity < bal ? freeEquity : bal;
    }
}
