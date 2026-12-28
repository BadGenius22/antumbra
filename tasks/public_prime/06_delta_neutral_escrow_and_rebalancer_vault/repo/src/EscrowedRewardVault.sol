// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockRewardToken} from "./MockRewardToken.sol";
import {VaultAccessControl} from "./VaultAccessControl.sol";
import {VaultMathLib} from "./VaultMathLib.sol";

/// @title EscrowedRewardVault
/// @notice Vests escrowed protocol rewards to vault LPs and forfeits unvested grants proportionally on early LP exit.
contract EscrowedRewardVault {
    struct VestingGrant {
        uint256 totalAmount;
        uint256 claimedAmount;
        uint256 forfeitedAmount;
        uint256 startTime;
        uint256 duration;
    }

    MockRewardToken public immutable rewardToken;
    VaultAccessControl public immutable acl;
    address public vault;

    uint256 public totalEscrowed;
    uint256 public totalForfeited;
    uint256 public totalClaimed;

    mapping(address => VestingGrant[]) private _grants;
    mapping(address => uint256) public lastForfeitTimestamp;
    mapping(address => uint256) public forfeitAuditCounter;

    event VaultConfigured(address indexed vault);
    event RewardGranted(address indexed beneficiary, uint256 indexed grantIndex, uint256 amount, uint256 duration);
    event UnvestedForfeited(address indexed account, uint256 forfeitedAmount, uint256 sharesExited);
    event VestedClaimed(address indexed account, address indexed receiver, uint256 amount);
    event ForfeitedPoolSwept(address indexed to, uint256 amount);

    modifier onlyVault() {
        require(msg.sender == vault, "ONLY_VAULT");
        _;
    }

    modifier onlyDistributor() {
        require(
            acl.hasRole(acl.DISTRIBUTOR_ROLE(), msg.sender) || acl.hasRole(acl.ADMIN_ROLE(), msg.sender),
            "NOT_DISTRIBUTOR"
        );
        _;
    }

    modifier onlyAdmin() {
        require(acl.hasRole(acl.ADMIN_ROLE(), msg.sender), "NOT_ADMIN");
        _;
    }

    constructor(address _rewardToken, address _acl) {
        require(_rewardToken != address(0) && _acl != address(0), "ZERO_ADDR");
        rewardToken = MockRewardToken(_rewardToken);
        acl = VaultAccessControl(_acl);
    }

    function setVault(address _vault) external onlyAdmin {
        require(_vault != address(0), "ZERO_VAULT");
        require(vault == address(0), "VAULT_SET");
        vault = _vault;
        emit VaultConfigured(_vault);
    }

    function grantEscrowedReward(address beneficiary, uint256 amount, uint256 duration)
        external
        onlyDistributor
        returns (uint256 grantIndex)
    {
        require(beneficiary != address(0), "ZERO_BENEFICIARY");
        require(amount > 0, "ZERO_AMOUNT");
        require(duration > 0, "ZERO_DURATION");
        require(rewardToken.transferFrom(msg.sender, address(this), amount), "TRANSFER_FAIL");

        grantIndex = _grants[beneficiary].length;
        _grants[beneficiary].push(
            VestingGrant({
                totalAmount: amount,
                claimedAmount: 0,
                forfeitedAmount: 0,
                startTime: block.timestamp,
                duration: duration
            })
        );
        totalEscrowed += amount;
        emit RewardGranted(beneficiary, grantIndex, amount, duration);
    }

    /// @notice Forfeits unvested rewards proportionally when a vault LP reduces their share position.
    function forfeitOnExit(
        address account,
        uint256 sharesExited,
        uint256 preExitShares
    ) external onlyVault returns (uint256 forfeited) {
        if (sharesExited == 0 || preExitShares == 0) return 0;
        uint256 effectiveExited = VaultMathLib.min(sharesExited, preExitShares);
        VestingGrant[] storage grants = _grants[account];
        uint256 len = grants.length;
        if (len == 0) return 0;

        for (uint256 i = 0; i < len; ++i) {
            VestingGrant storage g = grants[i];
            uint256 unvested = _grantUnvested(g);
            if (unvested == 0) continue;
            uint256 slash = (unvested * effectiveExited) / preExitShares;
            if (slash > 0) {
                g.forfeitedAmount += slash;
                forfeited += slash;
            }
        }

        if (forfeited > 0) {
            totalForfeited += forfeited;
            totalEscrowed = VaultMathLib.zeroFloorSub(totalEscrowed, forfeited);
            lastForfeitTimestamp[account] = block.timestamp;
            forfeitAuditCounter[account] += 1;
            emit UnvestedForfeited(account, forfeited, effectiveExited);
        }
    }

    function claimVested(address receiver) external returns (uint256 claimed) {
        require(receiver != address(0), "ZERO_RECEIVER");
        VestingGrant[] storage grants = _grants[msg.sender];
        uint256 len = grants.length;
        for (uint256 i = 0; i < len; ++i) {
            VestingGrant storage g = grants[i];
            uint256 claimable = _grantClaimable(g);
            if (claimable > 0) {
                g.claimedAmount += claimable;
                claimed += claimable;
            }
        }
        require(claimed > 0, "NOTHING_TO_CLAIM");
        totalClaimed += claimed;
        totalEscrowed = VaultMathLib.zeroFloorSub(totalEscrowed, claimed);
        require(rewardToken.transfer(receiver, claimed), "TRANSFER_FAIL");
        emit VestedClaimed(msg.sender, receiver, claimed);
    }

    function sweepForfeited(address to, uint256 amount) external onlyAdmin {
        require(to != address(0), "ZERO_TO");
        require(amount <= totalForfeited, "EXCEEDS_FORFEITED");
        totalForfeited -= amount;
        require(rewardToken.transfer(to, amount), "TRANSFER_FAIL");
        emit ForfeitedPoolSwept(to, amount);
    }

    function grantCount(address account) external view returns (uint256) {
        return _grants[account].length;
    }

    function unvestedOf(address account) external view returns (uint256 total) {
        VestingGrant[] storage grants = _grants[account];
        uint256 len = grants.length;
        for (uint256 i = 0; i < len; ++i) {
            total += _grantUnvested(grants[i]);
        }
    }

    function claimableOf(address account) external view returns (uint256 total) {
        VestingGrant[] storage grants = _grants[account];
        uint256 len = grants.length;
        for (uint256 i = 0; i < len; ++i) {
            total += _grantClaimable(grants[i]);
        }
    }

    function _grantVested(VestingGrant storage g) internal view returns (uint256) {
        uint256 activeTotal = VaultMathLib.zeroFloorSub(g.totalAmount, g.forfeitedAmount);
        if (block.timestamp <= g.startTime) return 0;
        uint256 elapsed = block.timestamp - g.startTime;
        if (elapsed >= g.duration) return activeTotal;
        uint256 rawVested = (g.totalAmount * elapsed) / g.duration;
        return VaultMathLib.min(rawVested, activeTotal);
    }

    function _grantClaimable(VestingGrant storage g) internal view returns (uint256) {
        return VaultMathLib.zeroFloorSub(_grantVested(g), g.claimedAmount);
    }

    function _grantUnvested(VestingGrant storage g) internal view returns (uint256) {
        uint256 activeTotal = VaultMathLib.zeroFloorSub(g.totalAmount, g.forfeitedAmount);
        uint256 vested = _grantVested(g);
        return VaultMathLib.zeroFloorSub(activeTotal, vested);
    }
}
