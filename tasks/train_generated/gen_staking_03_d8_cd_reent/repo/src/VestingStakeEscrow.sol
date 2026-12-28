// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./StakingAccessControl.sol";

contract VestingStakeEscrow {
    MockERC20 public immutable stakeToken;
    StakingAccessControl public immutable accessControl;

    uint256 public constant DEFAULT_VEST_DURATION = 10368000;
    uint256 public totalEscrowed;

    struct VestingGrant {
        uint256 totalAmount;
        uint256 initialUnlock;
        uint256 claimed;
        uint256 startAt;
        uint256 duration;
        uint256 clawedBackAmount;
        uint256 revokedAt;
        bool revoked;
    }

    mapping(address => VestingGrant) public grants;

    event GrantCreated(address indexed beneficiary, uint256 totalAmount, uint256 initialUnlock, uint256 duration);
    event VestedClaimed(address indexed beneficiary, uint256 amount);
    event GrantClawedBack(address indexed beneficiary, uint256 unvestedSeized, address indexed treasury);

    modifier onlyAdmin() {
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }

    constructor(address stakeToken_, address accessControl_) {
        require(stakeToken_ != address(0) && accessControl_ != address(0), "ZERO_ADDR");
        stakeToken = MockERC20(stakeToken_);
        accessControl = StakingAccessControl(accessControl_);
    }

    function createGrant(
        address beneficiary,
        uint256 totalAmount,
        uint256 initialUnlock,
        uint256 duration
    ) external onlyAdmin {
        require(beneficiary != address(0) && totalAmount > 0, "INVALID_GRANT");
        require(initialUnlock <= totalAmount && duration > 0, "INVALID_SCHEDULE");
        require(grants[beneficiary].totalAmount == 0, "GRANT_EXISTS");
        require(stakeToken.transferFrom(msg.sender, address(this), totalAmount), "FUND_FAIL");

        grants[beneficiary] = VestingGrant({
            totalAmount: totalAmount,
            initialUnlock: initialUnlock,
            claimed: 0,
            startAt: block.timestamp,
            duration: duration,
            clawedBackAmount: 0,
            revokedAt: 0,
            revoked: false
        });
        totalEscrowed += totalAmount;
        emit GrantCreated(beneficiary, totalAmount, initialUnlock, duration);
    }

    function vestedAmount(address beneficiary) public view returns (uint256) {
        VestingGrant storage g = grants[beneficiary];
        if (g.totalAmount == 0) return 0;
        if (g.revoked) return g.totalAmount;
        if (block.timestamp <= g.startAt) return g.initialUnlock;
        uint256 elapsed = block.timestamp - g.startAt;
        if (elapsed >= g.duration) return g.totalAmount;
        uint256 linearPart = ((g.totalAmount - g.initialUnlock) * elapsed) / g.duration;
        return g.initialUnlock + linearPart;
    }

    function claimable(address beneficiary) public view returns (uint256) {
        VestingGrant storage g = grants[beneficiary];
        uint256 vested = vestedAmount(beneficiary);
        return vested > g.claimed ? vested - g.claimed : 0;
    }

    function claimVested(address receiver) external returns (uint256 amount) {
        require(receiver != address(0), "ZERO_RECEIVER");
        amount = claimable(msg.sender);
        require(amount > 0, "NOTHING_CLAIMABLE");
        grants[msg.sender].claimed += amount;
        totalEscrowed -= amount;
        require(stakeToken.transfer(receiver, amount), "CLAIM_TRANSFER_FAIL");
        emit VestedClaimed(msg.sender, amount);
    }

    function clawback(address beneficiary, address treasury) external onlyAdmin returns (uint256 unvested) {
        require(treasury != address(0), "ZERO_TREASURY");
        VestingGrant storage g = grants[beneficiary];
        require(g.totalAmount > 0 && !g.revoked, "NO_ACTIVE_GRANT");
        uint256 alreadyVested = vestedAmount(beneficiary);
        unvested = g.totalAmount > alreadyVested ? g.totalAmount - alreadyVested : 0;
        require(unvested > 0, "NOTHING_TO_CLAWBACK");
        g.revoked = true;
        g.revokedAt = block.timestamp;
        g.totalAmount = alreadyVested;
        g.clawedBackAmount += unvested;
        totalEscrowed -= unvested;
        require(stakeToken.transfer(treasury, unvested), "CLAWBACK_TRANSFER_FAIL");
        emit GrantClawedBack(beneficiary, unvested, treasury);
    }
}
