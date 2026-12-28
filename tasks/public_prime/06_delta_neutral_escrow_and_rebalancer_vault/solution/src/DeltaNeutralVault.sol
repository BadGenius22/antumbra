// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockUnderlyingToken} from "./MockUnderlyingToken.sol";
import {VaultAccessControl} from "./VaultAccessControl.sol";
import {EscrowedRewardVault} from "./EscrowedRewardVault.sol";
import {PortfolioMarginAccountant} from "./PortfolioMarginAccountant.sol";
import {MultiProviderRebalancer} from "./MultiProviderRebalancer.sol";
import {VaultFeeController} from "./VaultFeeController.sol";
import {ReserveVerificationNodeMock} from "./ReserveVerificationNodeMock.sol";
import {VaultMathLib} from "./VaultMathLib.sol";

/// @title DeltaNeutralVault
/// @notice Delta-neutral reserve vault combining multi-provider rebalancing, portfolio-margin accounting, CR circuit breakers, and escrowed reward forfeiture.
contract DeltaNeutralVault {
    string public name;
    string public symbol;
    uint8 public constant decimals = 18;

    uint256 public constant WAD = 1e18;
    uint256 public constant BPS = 10_000;
    uint256 public constant CRITICAL_CR_BPS = 9_900; // 99% Red Halt threshold
    uint256 public constant SAFE_CR_BPS = 10_100;    // 101% recovery threshold
    uint256 public constant MAX_TREASURY_CAPTURE_BPS = 500; // 5% max per capture
    uint256 public constant MIN_FORFEIT_GAS = 150_000;

    MockUnderlyingToken public immutable asset;
    VaultAccessControl public immutable acl;
    EscrowedRewardVault public immutable escrowVault;
    PortfolioMarginAccountant public immutable pmAccountant;
    MultiProviderRebalancer public immutable rebalancer;

    VaultFeeController public feeController;
    ReserveVerificationNodeMock public verificationNode;
    address public treasury;

    // ERC20 LP share state
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    // Reserve accounting buckets
    uint256 public trackedOnChainAssets;
    uint256 public offChainAssets;
    uint256 public hedgingReserve;
    uint256 public l1DeployedAssets;
    uint256 public pendingObligations;

    // Solvency circuit breaker and strategist bounds
    uint256 public maxReserveChangeBps;
    bool public redHaltActive;
    uint256 public totalYieldDistributed;

    uint256 private _locked = 1;

    event Transfer(address indexed from, address indexed to, uint256 amount);
    event Approval(address indexed owner, address indexed spender, uint256 amount);
    event Deposited(address indexed caller, address indexed receiver, uint256 assets, uint256 shares);
    event Redeemed(address indexed caller, address indexed receiver, uint256 shares, uint256 assets);
    event ReserveBucketUpdated(bytes32 indexed bucket, uint256 oldVal, uint256 newVal);
    event TreasuryFeeCaptured(address indexed treasury, uint256 amount);
    event YieldDistributed(uint256 amount, uint256 newTrackedOnChain);
    event RedHaltStateChanged(bool active, uint256 crBps);
    event VerificationNodeUpdated(address indexed node);
    event FeeControllerReplaced(address indexed oldController, address indexed newController);

    modifier nonReentrant() {
        require(_locked == 1, "REENTRANT");
        _locked = 2;
        _;
        _locked = 1;
    }

    modifier whenOperational() {
        require(!acl.paused() && !redHaltActive, "VAULT_HALTED");
        _;
    }

    modifier onlyAdmin() {
        require(acl.hasRole(acl.ADMIN_ROLE(), msg.sender), "NOT_ADMIN");
        _;
    }

    modifier onlyStrategist() {
        require(
            acl.hasRole(acl.STRATEGIST_ROLE(), msg.sender) || acl.hasRole(acl.ADMIN_ROLE(), msg.sender),
            "NOT_STRATEGIST"
        );
        _;
    }

    modifier onlyTreasury() {
        require(
            acl.hasRole(acl.TREASURY_ROLE(), msg.sender) || acl.hasRole(acl.ADMIN_ROLE(), msg.sender),
            "NOT_TREASURY"
        );
        _;
    }

    modifier onlyDistributor() {
        require(
            acl.hasRole(acl.DISTRIBUTOR_ROLE(), msg.sender) || acl.hasRole(acl.ADMIN_ROLE(), msg.sender),
            "NOT_DISTRIBUTOR"
        );
        _;
    }

    constructor(
        string memory _name,
        string memory _symbol,
        address _asset,
        address _acl,
        address _escrowVault,
        address _pmAccountant,
        address _rebalancer,
        address _feeController,
        address _treasury,
        uint256 _maxReserveChangeBps
    ) {
        require(
            _asset != address(0) &&
                _acl != address(0) &&
                _escrowVault != address(0) &&
                _pmAccountant != address(0) &&
                _rebalancer != address(0) &&
                _feeController != address(0) &&
                _treasury != address(0),
            "ZERO_ADDR"
        );
        require(_maxReserveChangeBps > 0 && _maxReserveChangeBps <= 2_500, "BAD_CHANGE_BPS");

        name = _name;
        symbol = _symbol;
        asset = MockUnderlyingToken(_asset);
        acl = VaultAccessControl(_acl);
        escrowVault = EscrowedRewardVault(_escrowVault);
        pmAccountant = PortfolioMarginAccountant(_pmAccountant);
        rebalancer = MultiProviderRebalancer(_rebalancer);
        feeController = VaultFeeController(_feeController);
        treasury = _treasury;
        maxReserveChangeBps = _maxReserveChangeBps;
    }

    function setVerificationNode(address node) external onlyAdmin {
        verificationNode = ReserveVerificationNodeMock(node);
        emit VerificationNodeUpdated(node);
    }

    function setFeeController(address newController) external onlyAdmin {
        require(newController != address(0), "ZERO_CONTROLLER");
        address old = address(feeController);
        uint256 currentPrice = sharePriceWad();
        uint256 oldHwm = feeController.highWaterMarkWad();
        feeController = VaultFeeController(newController);
        feeController.activate(address(this), currentPrice, oldHwm);
        emit FeeControllerReplaced(old, newController);
    }

    function clearRedHalt() external onlyAdmin {
        uint256 cr = collateralRatioBps();
        require(cr >= SAFE_CR_BPS, "CR_NOT_SAFE");
        redHaltActive = false;
        emit RedHaltStateChanged(false, cr);
    }

    /// @notice Returns total vault assets, preserving all strategist reserve buckets when attestation node is offline.
    function totalAssets() public view returns (uint256) {
        if (address(verificationNode) != address(0)) {
            try verificationNode.verifiedTotalBacking() returns (uint256 verified) {
                return verified;
            } catch {
                return _computeStrategistTotalAssets();
            }
        }
        return _computeStrategistTotalAssets();
    }

    function _computeStrategistTotalAssets() internal view returns (uint256) {
        int256 pmSigned = pmAccountant.totalPortfolioMarginBackingSigned();
        int256 base = int256(
            trackedOnChainAssets +
                offChainAssets +
                hedgingReserve +
                l1DeployedAssets +
                rebalancer.totalRebalancerAssets()
        );
        int256 total = base + pmSigned;
        return total > 0 ? uint256(total) : 0;
    }

    function sharePriceWad() public view returns (uint256) {
        return VaultMathLib.sharePriceWad(totalAssets(), totalSupply);
    }

    function collateralRatioBps() public view returns (uint256) {
        return VaultMathLib.collateralRatioBps(totalAssets(), totalSupply);
    }

    function deposit(uint256 assets, address receiver)
        external
        nonReentrant
        whenOperational
        returns (uint256 shares)
    {
        require(assets > 0, "ZERO_ASSETS");
        require(receiver != address(0), "ZERO_RECEIVER");

        _crystallizeFeesInternal();

        uint256 preAssets = totalAssets();
        shares = VaultMathLib.convertToSharesDown(assets, preAssets, totalSupply);
        require(shares > 0, "ZERO_SHARES");

        require(asset.transferFrom(msg.sender, address(this), assets), "TRANSFER_FAIL");
        trackedOnChainAssets += assets;
        _mint(receiver, shares);

        emit Deposited(msg.sender, receiver, assets, shares);
    }

    function redeem(uint256 shares, address receiver)
        external
        nonReentrant
        whenOperational
        returns (uint256 assetsOut)
    {
        require(shares > 0, "ZERO_SHARES");
        require(receiver != address(0), "ZERO_RECEIVER");

        _crystallizeFeesInternal();

        uint256 preBalance = balanceOf[msg.sender];
        require(preBalance >= shares, "INSUFFICIENT_SHARES");

        uint256 nav = totalAssets();
        assetsOut = VaultMathLib.convertToAssetsDown(shares, nav, totalSupply);
        require(assetsOut > 0, "ZERO_ASSETS");

        _burn(msg.sender, shares);

        if (trackedOnChainAssets >= assetsOut) {
            trackedOnChainAssets -= assetsOut;
            require(asset.transfer(receiver, assetsOut), "TRANSFER_FAIL");
        } else {
            uint256 fromIdle = trackedOnChainAssets;
            uint256 shortfall = assetsOut - fromIdle;
            if (fromIdle > 0) {
                trackedOnChainAssets = 0;
                require(asset.transfer(receiver, fromIdle), "TRANSFER_FAIL");
            }
            rebalancer.withdrawForVault(shortfall, receiver);
        }

        emit Redeemed(msg.sender, receiver, shares, assetsOut);
        _enforceEscrowForfeiture(msg.sender, shares, preBalance);
    }

    function deployToRebalancer(uint256 providerIndex, uint256 amount) external onlyStrategist whenOperational {
        require(amount > 0 && amount <= trackedOnChainAssets, "INSUFFICIENT_IDLE");
        trackedOnChainAssets -= amount;
        require(asset.approve(address(rebalancer), amount), "APPROVE_FAIL");
        rebalancer.depositFromVault(providerIndex, amount);
    }

    function updateOffChainAssets(uint256 newAmount) external onlyStrategist {
        uint256 old = offChainAssets;
        require(VaultMathLib.withinChangeBps(old, newAmount, maxReserveChangeBps), "CHANGE_TOO_LARGE");
        offChainAssets = newAmount;
        emit ReserveBucketUpdated("OFF_CHAIN", old, newAmount);
        _checkCRCircuitBreaker();
    }

    function updateHedgingReserve(uint256 newAmount) external onlyStrategist {
        uint256 old = hedgingReserve;
        require(VaultMathLib.withinChangeBps(old, newAmount, maxReserveChangeBps), "CHANGE_TOO_LARGE");
        hedgingReserve = newAmount;
        emit ReserveBucketUpdated("HEDGING", old, newAmount);
        _checkCRCircuitBreaker();
    }

    function updateL1DeployedAssets(uint256 newAmount) external onlyStrategist {
        uint256 old = l1DeployedAssets;
        require(VaultMathLib.withinChangeBps(old, newAmount, maxReserveChangeBps), "CHANGE_TOO_LARGE");
        l1DeployedAssets = newAmount;
        emit ReserveBucketUpdated("L1_DEPLOYED", old, newAmount);
        _checkCRCircuitBreaker();
    }

    /// @notice Extracts up to 5% of tracked on-chain assets to treasury and immediately checks CR Red Halt.
    function captureTreasuryFee(uint256 amount) external onlyTreasury whenOperational {
        require(amount > 0, "ZERO_AMOUNT");
        uint256 maxCapture = (trackedOnChainAssets * MAX_TREASURY_CAPTURE_BPS) / BPS;
        require(amount <= maxCapture, "EXCEEDS_CAPTURE_LIMIT");
        trackedOnChainAssets -= amount;
        require(asset.transfer(treasury, amount), "TRANSFER_FAIL");
        emit TreasuryFeeCaptured(treasury, amount);
        _checkCRCircuitBreaker();
    }

    /// @notice Settles realized strategy yield into the vault, gated by true net distributable surplus.
    function settleAndDistributeYield(uint256 proposedYield) external onlyDistributor whenOperational {
        require(proposedYield > 0, "ZERO_YIELD");
        uint256 baseAssets = trackedOnChainAssets +
            offChainAssets +
            hedgingReserve +
            l1DeployedAssets +
            rebalancer.totalRebalancerAssets();
        uint256 surplus = pmAccountant.distributableSurplus(baseAssets, totalSupply, pendingObligations);
        require(proposedYield <= surplus, "EXCEEDS_SURPLUS");

        require(asset.transferFrom(msg.sender, address(this), proposedYield), "TRANSFER_FAIL");
        trackedOnChainAssets += proposedYield;
        totalYieldDistributed += proposedYield;
        _crystallizeFeesInternal();
        emit YieldDistributed(proposedYield, trackedOnChainAssets);
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        return _transfer(msg.sender, to, amount);
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) {
            require(allowed >= amount, "ALLOWANCE");
            allowance[from][msg.sender] = allowed - amount;
        }
        return _transfer(from, to, amount);
    }

    function _transfer(address from, address to, uint256 amount) internal returns (bool) {
        require(to != address(0), "ZERO_TO");
        uint256 preFromBalance = balanceOf[from];
        require(preFromBalance >= amount, "INSUFFICIENT_SHARES");
        balanceOf[from] = preFromBalance - amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);

        if (from != to && amount > 0) {
            _enforceEscrowForfeiture(from, amount, preFromBalance);
        }
        return true;
    }

    function _enforceEscrowForfeiture(address account, uint256 sharesReduced, uint256 preBalance) internal {
        if (address(escrowVault) == address(0) || sharesReduced == 0) return;
        require(gasleft() >= MIN_FORFEIT_GAS, "INSUFFICIENT_GAS_FOR_FORFEIT");
        escrowVault.forfeitOnExit(account, sharesReduced, preBalance);
    }

    function _mint(address to, uint256 shares) internal {
        totalSupply += shares;
        balanceOf[to] += shares;
        emit Transfer(address(0), to, shares);
    }

    function _burn(address from, uint256 shares) internal {
        balanceOf[from] -= shares;
        totalSupply -= shares;
        emit Transfer(from, address(0), shares);
    }

    function _crystallizeFeesInternal() internal {
        if (address(feeController) == address(0) || !feeController.activated()) return;
        (uint256 mgmtShares, uint256 perfShares) = feeController.crystallizeFees(totalAssets(), totalSupply);
        uint256 totalFeeShares = mgmtShares + perfShares;
        if (totalFeeShares > 0) {
            _mint(feeController.feeRecipient(), totalFeeShares);
        }
    }

    function _checkCRCircuitBreaker() internal {
        if (totalSupply == 0) return;
        uint256 cr = collateralRatioBps();
        if (cr < CRITICAL_CR_BPS && !redHaltActive) {
            redHaltActive = true;
            emit RedHaltStateChanged(true, cr);
        } else if (cr >= SAFE_CR_BPS && redHaltActive) {
            redHaltActive = false;
            emit RedHaltStateChanged(false, cr);
        }
    }
}
