// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";
import "./MultiRewardDistributor.sol";
import "./StakingAccessControl.sol";
import "./StakingComplianceRegistry.sol";
import "./StakingMathLib.sol";
import "./StakingOutflowGuard.sol";
import "./UnderlyingValidatorPool.sol";
import "./ValidatorSetRegistry.sol";

contract LiquidStakingVault {
    using StakingMathLib for uint256;

    MockERC20 public immutable stakeToken;
    StakingAccessControl public immutable accessControl;
    StakingComplianceRegistry public immutable compliance;
    StakingOutflowGuard public immutable outflowGuard;
    ValidatorSetRegistry public immutable validatorRegistry;
    UnderlyingValidatorPool public immutable validatorPool;
    MultiRewardDistributor public immutable rewardDistributor;

    uint256 private _lockStatus = 1;
    uint256 public totalStaked;
    uint256 public readyUnbondLiquidity;
    uint256 public totalPendingWithdrawals;
    uint256 public nextWithdrawalId;

    struct WithdrawalTicket {
        address owner;
        uint256 validatorId;
        uint256 amount;
        uint256 requestedAt;
        bool claimed;
    }

    mapping(address => uint256) public stakedBalance;
    mapping(address => uint256) public userPrimaryValidator;
    mapping(uint256 => uint256) public pendingUnstakeQueue;
    mapping(uint256 => WithdrawalTicket) public tickets;

    event Staked(address indexed staker, uint256 indexed validatorId, uint256 amount);
    event UnstakeRequested(uint256 indexed ticketId, address indexed owner, uint256 indexed validatorId, uint256 amount);
    event BatchUnstakeProcessed(uint256 indexed validatorId, uint256 amount);
    event BatchUnstakeSettled(uint256 indexed validatorId, uint256 amount);
    event TicketClaimed(uint256 indexed ticketId, address indexed receiver, uint256 amount);
    event DelegatorForceRemoved(address indexed delegator, address indexed receiver, uint256 amount);

    modifier nonReentrant() {
        require(_lockStatus == 1, "REENTRANT");
        _lockStatus = 2;
        _;
        _lockStatus = 1;
    }

    modifier notPaused() {
        require(!accessControl.paused(), "STAKING_PAUSED");
        _;
    }

    constructor(
        address stakeToken_,
        address accessControl_,
        address compliance_,
        address outflowGuard_,
        address validatorRegistry_,
        address validatorPool_,
        address rewardDistributor_
    ) {
        stakeToken = MockERC20(stakeToken_);
        accessControl = StakingAccessControl(accessControl_);
        compliance = StakingComplianceRegistry(compliance_);
        outflowGuard = StakingOutflowGuard(outflowGuard_);
        validatorRegistry = ValidatorSetRegistry(validatorRegistry_);
        validatorPool = UnderlyingValidatorPool(validatorPool_);
        rewardDistributor = MultiRewardDistributor(rewardDistributor_);
    }

    function fundInstantLiquidity(uint256 amount) external {
        require(amount > 0, "ZERO_AMOUNT");
        require(stakeToken.transferFrom(msg.sender, address(this), amount), "TRANSFER_FAIL");
        readyUnbondLiquidity += amount;
    }

    function stake(uint256 validatorId, uint256 amount, address beneficiary) external nonReentrant notPaused returns (uint256 chosenValidator) {
        require(beneficiary != address(0) && amount > 0, "INVALID_STAKE");
        require(compliance.checkTransferActors(msg.sender, msg.sender, beneficiary), "COMPLIANCE_BLOCKED");

        uint256 targetValidator = validatorId;
        if (targetValidator == 0) {
            targetValidator = validatorRegistry.selectNextValidator(amount);
        } else {
            ValidatorSetRegistry.ValidatorInfo memory vInfo = validatorRegistry.getValidator(targetValidator);
            require(vInfo.exists && vInfo.active && !vInfo.slashed, "INVALID_VALIDATOR");
        }

        rewardDistributor.checkpointAccount(beneficiary, stakedBalance[beneficiary], totalStaked);

        require(stakeToken.transferFrom(msg.sender, address(this), amount), "TRANSFER_FAIL");
        stakeToken.approve(address(validatorPool), amount);
        validatorPool.delegate(targetValidator, amount);
        validatorRegistry.recordDelegation(targetValidator, amount);

        stakedBalance[beneficiary] += amount;
        totalStaked += amount;
        if (userPrimaryValidator[beneficiary] == 0) {
            userPrimaryValidator[beneficiary] = targetValidator;
        }
        chosenValidator = targetValidator;
        emit Staked(beneficiary, chosenValidator, amount);
    }

    function requestUnstake(uint256 validatorId, uint256 amount) external nonReentrant returns (uint256 ticketId) {
        require(amount > 0 && stakedBalance[msg.sender] >= amount, "INSUFFICIENT_STAKE");
        uint256 vid = validatorId == 0 ? userPrimaryValidator[msg.sender] : validatorId;
        ValidatorSetRegistry.ValidatorInfo memory vInfo = validatorRegistry.getValidator(vid);
        require(vInfo.exists && vInfo.delegatedAssets >= pendingUnstakeQueue[vid] + amount, "INSUFFICIENT_VAL_BACKING");

        rewardDistributor.checkpointAccount(msg.sender, stakedBalance[msg.sender], totalStaked);
        stakedBalance[msg.sender] -= amount;
        totalStaked -= amount;

        pendingUnstakeQueue[vid] += amount;
        totalPendingWithdrawals += amount;
        ticketId = ++nextWithdrawalId;
        tickets[ticketId] = WithdrawalTicket({
            owner: msg.sender,
            validatorId: vid,
            amount: amount,
            requestedAt: block.timestamp,
            claimed: false
        });
        emit UnstakeRequested(ticketId, msg.sender, vid, amount);
    }

    function processBatchUnstake(uint256 validatorId) external nonReentrant returns (uint256 unbonded) {
        require(
            accessControl.hasRole(accessControl.KEEPER_ROLE(), msg.sender) ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "ONLY_KEEPER"
        );
        ValidatorSetRegistry.ValidatorInfo memory vInfo = validatorRegistry.getValidator(validatorId);
        require(vInfo.exists && vInfo.active && !vInfo.slashed, "VALIDATOR_NOT_ACTIVE");
        (uint256 coolingAmt, uint256 readyAt) = validatorPool.cooldownSlots(validatorId, address(this));
        require(coolingAmt == 0 || block.timestamp >= readyAt, "ACTIVE_COOLDOWN_IN_FLIGHT");
        if (coolingAmt > 0 && block.timestamp >= readyAt) {
            uint256 settled = validatorPool.withdrawMatured(validatorId, address(this));
            readyUnbondLiquidity += settled;
        }
        uint256 unbondAmt = pendingUnstakeQueue[validatorId];
        require(unbondAmt > 0, "EMPTY_QUEUE");
        pendingUnstakeQueue[validatorId] = 0;
        validatorRegistry.recordUnbond(validatorId, unbondAmt);
        validatorPool.unstake(validatorId, unbondAmt);
        unbonded = unbondAmt;
        emit BatchUnstakeProcessed(validatorId, unbonded);
    }

    function settleMaturedUnstake(uint256 validatorId) external nonReentrant returns (uint256 received) {
        received = validatorPool.withdrawMatured(validatorId, address(this));
        readyUnbondLiquidity += received;
        emit BatchUnstakeSettled(validatorId, received);
    }

    function claimWithdrawalTicket(uint256 ticketId, address receiver) external nonReentrant returns (uint256 amount) {
        require(receiver != address(0), "ZERO_RECEIVER");
        WithdrawalTicket storage t = tickets[ticketId];
        require(!t.claimed && t.owner == msg.sender, "INVALID_TICKET");
        require(readyUnbondLiquidity >= t.amount, "LIQUIDITY_NOT_READY");

        amount = t.amount;
        t.claimed = true;
        readyUnbondLiquidity -= amount;
        totalPendingWithdrawals -= amount;
        require(stakeToken.transfer(receiver, amount), "CLAIM_FAIL");
        emit TicketClaimed(ticketId, receiver, amount);
    }

    function claimRewards(address receiver) external nonReentrant returns (uint256 paid) {
        require(receiver != address(0), "ZERO_RECEIVER");
        paid = rewardDistributor.claimAll(msg.sender, receiver, stakedBalance[msg.sender], totalStaked);
    }

    function forceRemoveDelegator(address delegator, address receiver) external nonReentrant returns (uint256 paid) {
        require(
            msg.sender == delegator ||
                accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender),
            "NOT_AUTHORIZED"
        );
        require(receiver != address(0), "ZERO_RECEIVER");
        uint256 userBal = stakedBalance[delegator];
        require(userBal > 0, "NO_STAKE");
        require(readyUnbondLiquidity >= userBal, "INSUFFICIENT_READY_LIQ");

        uint256 preTotal = totalStaked;
        rewardDistributor.checkpointAccount(delegator, userBal, preTotal);
        stakedBalance[delegator] = 0;
        totalStaked -= userBal;
        readyUnbondLiquidity -= userBal;
        paid = userBal;

        rewardDistributor.claimAll(delegator, receiver, 0, totalStaked);
        require(stakeToken.transfer(receiver, paid), "TRANSFER_FAIL");
        emit DelegatorForceRemoved(delegator, receiver, paid);
    }
}
