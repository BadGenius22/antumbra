// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {BridgeAccountingLib} from "./BridgeAccountingLib.sol";

/// @title BridgeRelayerEscrow
/// @notice Custodies relayer security bonds, credits delivery fees, enforces slashing, and lets governance sweep slashed funds.
contract BridgeRelayerEscrow {
    MockERC20 public immutable token;
    address public immutable admin;
    uint256 public immutable minBond;

    uint256 public totalBonded;
    uint256 public totalUnclaimedFees;
    uint256 public slashedTreasury;

    mapping(address => uint256) public bondOf;
    mapping(address => uint256) public claimableFeesOf;

    event BondPosted(address indexed relayer, uint256 amount, uint256 newBond);
    event BondWithdrawn(address indexed relayer, uint256 amount, uint256 remainingBond);
    event RelayerFeeCredited(address indexed relayer, uint256 amount);
    event RelayerFeeClaimed(address indexed relayer, uint256 amount);
    event RelayerSlashed(address indexed relayer, uint256 amount, uint256 remainingBond);
    event SlashedFundsSwept(address indexed to, uint256 amount);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    constructor(address _token, uint256 _minBond) {
        require(_token != address(0) && _minBond > 0, "INVALID_INIT");
        token = MockERC20(_token);
        admin = msg.sender;
        minBond = _minBond;
    }

    function postBond(uint256 amount) external {
        require(amount > 0, "ZERO_AMOUNT");
        require(token.transferFrom(msg.sender, address(this), amount), "BOND_PULL_FAILED");
        bondOf[msg.sender] += amount;
        totalBonded += amount;
        emit BondPosted(msg.sender, amount, bondOf[msg.sender]);
    }

    function withdrawBond(uint256 amount) external {
        require(amount > 0 && bondOf[msg.sender] >= amount, "INSUFFICIENT_BOND");
        bondOf[msg.sender] -= amount;
        totalBonded -= amount;
        require(token.transfer(msg.sender, amount), "BOND_SEND_FAILED");
        emit BondWithdrawn(msg.sender, amount, bondOf[msg.sender]);
    }

    function creditRelayerFee(address relayer, uint256 amount) external onlyAdmin {
        require(relayer != address(0) && amount > 0, "INVALID_FEE");
        require(token.transferFrom(msg.sender, address(this), amount), "FEE_PULL_FAILED");
        claimableFeesOf[relayer] += amount;
        totalUnclaimedFees += amount;
        emit RelayerFeeCredited(relayer, amount);
    }

    function claimRelayerFees() external returns (uint256 paid) {
        paid = claimableFeesOf[msg.sender];
        require(paid > 0, "NO_FEES");
        claimableFeesOf[msg.sender] = 0;
        totalUnclaimedFees -= paid;
        require(token.transfer(msg.sender, paid), "FEE_CLAIM_FAILED");
        emit RelayerFeeClaimed(msg.sender, paid);
    }

    function slashRelayer(address relayer, uint256 amount) external onlyAdmin {
        require(relayer != address(0) && amount > 0, "INVALID_SLASH");
        uint256 current = bondOf[relayer];
        require(current >= amount, "SLASH_EXCEEDS_BOND");
        bondOf[relayer] = current - amount;
        totalBonded -= amount;
        slashedTreasury += amount;
        emit RelayerSlashed(relayer, amount, bondOf[relayer]);
    }

    function sweepSlashedFunds(address to) external onlyAdmin returns (uint256 swept) {
        require(to != address(0), "ZERO_TO");
        swept = slashedTreasury;
        require(swept > 0, "NO_SLASHED_FUNDS");
        slashedTreasury = 0;
        require(token.transfer(to, swept), "SWEEP_FAILED");
        emit SlashedFundsSwept(to, swept);
    }

    function isActiveRelayer(address relayer) external view returns (bool) {
        return bondOf[relayer] >= minBond;
    }

    function totalObligations() external view returns (uint256) {
        return totalBonded + totalUnclaimedFees + slashedTreasury;
    }

    function escrowSurplus() external view returns (uint256) {
        return BridgeAccountingLib.surplusBalance(
            token.balanceOf(address(this)),
            totalBonded + totalUnclaimedFees + slashedTreasury
        );
    }
}
