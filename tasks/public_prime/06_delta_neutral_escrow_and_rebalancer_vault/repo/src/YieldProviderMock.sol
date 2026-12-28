// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockUnderlyingToken} from "./MockUnderlyingToken.sol";

/// @title YieldProviderMock
/// @notice Simulated external curated lending vault supporting utilization caps, temporary reverts, and persistent lostAssets.
contract YieldProviderMock {
    MockUnderlyingToken public immutable asset;
    string public providerName;

    uint256 public totalShares;
    mapping(address => uint256) public sharesOf;

    /// @notice Book total assets (includes persistent `lostAssets` from realized bad debt, like curated lending vaults).
    uint256 public bookTotalAssets;
    /// @notice Realized bad debt recorded persistently (real recoverable assets = bookTotalAssets - lostAssets).
    uint256 public lostAssets;
    /// @notice Liquidity currently lent out to borrowers and therefore not immediately withdrawable.
    uint256 public borrowedLiquidity;
    /// @notice Annualized yield rate in BPS for telemetry.
    uint256 public supplyRateBps;
    /// @notice Optional test toggle simulating a temporarily reverting provider.
    bool public revertOnWithdraw;

    event Deposited(address indexed caller, uint256 assets, uint256 shares);
    event Withdrawn(address indexed caller, address indexed receiver, uint256 assets, uint256 shares);
    event BadDebtRecorded(uint256 lossAmount, uint256 totalLostAssets);
    event BorrowedLiquidityUpdated(uint256 borrowed);

    constructor(address _asset, string memory _providerName, uint256 _supplyRateBps) {
        require(_asset != address(0), "ZERO_ASSET");
        asset = MockUnderlyingToken(_asset);
        providerName = _providerName;
        supplyRateBps = _supplyRateBps;
    }

    function deposit(uint256 assets) external returns (uint256 shares) {
        require(assets > 0, "ZERO_ASSETS");
        uint256 realAssets = recoverableTotalAssets();
        if (totalShares == 0 || realAssets == 0) {
            shares = assets;
        } else {
            shares = (assets * totalShares) / realAssets;
        }
        require(shares > 0, "ZERO_SHARES");
        require(asset.transferFrom(msg.sender, address(this), assets), "TRANSFER_FAIL");
        totalShares += shares;
        sharesOf[msg.sender] += shares;
        bookTotalAssets += assets;
        emit Deposited(msg.sender, assets, shares);
    }

    function withdraw(uint256 assets, address receiver) external returns (uint256 sharesBurned) {
        require(!revertOnWithdraw, "PROVIDER_UNAVAILABLE");
        require(receiver != address(0), "ZERO_RECEIVER");
        require(assets > 0, "ZERO_ASSETS");

        uint256 avail = availableLiquidity();
        require(assets <= avail, "PROVIDER_ILLIQUID");

        uint256 realAssets = recoverableTotalAssets();
        require(realAssets > 0 && totalShares > 0, "EMPTY_PROVIDER");

        sharesBurned = ((assets * totalShares) - 1) / realAssets + 1;
        if (sharesBurned > sharesOf[msg.sender]) {
            sharesBurned = sharesOf[msg.sender];
            assets = (sharesBurned * realAssets) / totalShares;
        }
        require(assets <= avail, "PROVIDER_ILLIQUID");

        sharesOf[msg.sender] -= sharesBurned;
        totalShares -= sharesBurned;
        bookTotalAssets = bookTotalAssets > assets ? bookTotalAssets - assets : lostAssets;

        require(asset.transfer(receiver, assets), "TRANSFER_FAIL");
        emit Withdrawn(msg.sender, receiver, assets, sharesBurned);
    }

    /// @notice Book accounting balance (includes persistent lostAssets, overstating recoverable value after bad debt).
    function getBookBalance(address account) external view returns (uint256) {
        if (totalShares == 0) return 0;
        return (sharesOf[account] * bookTotalAssets) / totalShares;
    }

    /// @notice True recoverable asset claim excluding persistent lostAssets.
    function getRecoverableBalance(address account) public view returns (uint256) {
        if (totalShares == 0) return 0;
        return (sharesOf[account] * recoverableTotalAssets()) / totalShares;
    }

    function recoverableTotalAssets() public view returns (uint256) {
        return bookTotalAssets > lostAssets ? bookTotalAssets - lostAssets : 0;
    }

    function availableLiquidity() public view returns (uint256) {
        uint256 bal = asset.balanceOf(address(this));
        return bal > borrowedLiquidity ? bal - borrowedLiquidity : 0;
    }

    /// @notice Immediately withdrawable liquidity for `account`, bounded by both recoverable claim and free cash.
    function maxWithdrawable(address account) external view returns (uint256) {
        if (revertOnWithdraw) return 0;
        uint256 claim = getRecoverableBalance(account);
        uint256 avail = availableLiquidity();
        return claim < avail ? claim : avail;
    }

    function simulateYield(uint256 amount) external {
        if (amount == 0) return;
        asset.mint(address(this), amount);
        bookTotalAssets += amount;
    }

    /// @notice Simulates realized bad debt: burns real tokens and records persistent lostAssets while keeping bookTotalAssets inflated.
    function simulateBadDebt(uint256 lossAmount) external {
        uint256 realAvail = recoverableTotalAssets();
        uint256 applied = lossAmount > realAvail ? realAvail : lossAmount;
        if (applied == 0) return;
        lostAssets += applied;
        uint256 bal = asset.balanceOf(address(this));
        uint256 toBurn = applied < bal ? applied : bal;
        if (toBurn > 0) {
            asset.burn(address(this), toBurn);
        }
        emit BadDebtRecorded(applied, lostAssets);
    }

    function setBorrowedLiquidity(uint256 borrowed) external {
        borrowedLiquidity = borrowed;
        emit BorrowedLiquidityUpdated(borrowed);
    }

    function setRevertOnWithdraw(bool flag) external {
        revertOnWithdraw = flag;
    }
}
