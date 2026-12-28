// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockAssetToken} from "./MockAssetToken.sol";
import {StrategySleeveMock} from "./StrategySleeveMock.sol";
import {TrancheAccessControl} from "./TrancheAccessControl.sol";
import {TrancheMathLib} from "./TrancheMathLib.sol";

/// @title YieldSleeveAllocator
/// @notice Custodies idle tranche liquidity and allocates assets across Senior and Junior yield sleeves.
contract YieldSleeveAllocator {
    MockAssetToken public immutable asset;
    TrancheAccessControl public immutable acl;
    address public kernel;

    uint256 public idleSenior;
    uint256 public idleJunior;

    StrategySleeveMock[] public seniorSleeves;
    StrategySleeveMock[] public juniorSleeves;
    mapping(address => bool) public isRegisteredSleeve;

    event KernelConfigured(address indexed kernel);
    event SleeveRegistered(bool indexed isSenior, address indexed sleeve, uint256 index);
    event PoolDeposited(bool indexed isSenior, uint256 amount);
    event PoolWithdrawn(bool indexed isSenior, address indexed recipient, uint256 amount);
    event AllocatedToSleeve(bool indexed isSenior, uint256 indexed sleeveIndex, uint256 amount);
    event RecalledFromSleeve(bool indexed isSenior, uint256 indexed sleeveIndex, uint256 amount);
    event SleeveDebtRepaid(bool indexed isSenior, uint256 indexed sleeveIndex, uint256 amount);

    modifier onlyKernel() {
        require(msg.sender == kernel, "ONLY_KERNEL");
        _;
    }

    modifier onlySleeveManager() {
        require(
            acl.hasRole(acl.SLEEVE_MANAGER_ROLE(), msg.sender) || acl.hasRole(acl.ADMIN_ROLE(), msg.sender),
            "NOT_SLEEVE_MANAGER"
        );
        _;
    }

    modifier onlyAdmin() {
        require(acl.hasRole(acl.ADMIN_ROLE(), msg.sender), "NOT_ADMIN");
        _;
    }

    constructor(address _asset, address _acl) {
        require(_asset != address(0) && _acl != address(0), "ZERO_ADDR");
        asset = MockAssetToken(_asset);
        acl = TrancheAccessControl(_acl);
    }

    function setKernel(address _kernel) external onlyAdmin {
        require(_kernel != address(0), "ZERO_KERNEL");
        require(kernel == address(0), "KERNEL_SET");
        kernel = _kernel;
        emit KernelConfigured(_kernel);
    }

    function registerSleeve(bool isSenior, address sleeve) external onlySleeveManager returns (uint256 index) {
        require(sleeve != address(0), "ZERO_SLEEVE");
        require(!isRegisteredSleeve[sleeve], "ALREADY_REGISTERED");
        StrategySleeveMock s = StrategySleeveMock(sleeve);
        require(address(s.asset()) == address(asset), "ASSET_MISMATCH");
        require(s.allocator() == address(this), "ALLOCATOR_MISMATCH");

        isRegisteredSleeve[sleeve] = true;
        if (isSenior) {
            seniorSleeves.push(s);
            index = seniorSleeves.length - 1;
        } else {
            juniorSleeves.push(s);
            index = juniorSleeves.length - 1;
        }
        emit SleeveRegistered(isSenior, sleeve, index);
    }

    function depositToPool(bool isSenior, uint256 amount) external onlyKernel {
        if (amount == 0) return;
        require(asset.transferFrom(msg.sender, address(this), amount), "TRANSFER_FAIL");
        if (isSenior) {
            idleSenior += amount;
        } else {
            idleJunior += amount;
        }
        emit PoolDeposited(isSenior, amount);
    }

    function withdrawFromPool(
        bool isSenior,
        uint256 amount,
        address recipient
    ) external onlyKernel returns (uint256 withdrawn) {
        require(recipient != address(0), "ZERO_RECIPIENT");
        if (amount == 0) return 0;

        uint256 remaining = amount;
        uint256 idle = isSenior ? idleSenior : idleJunior;
        if (idle > 0) {
            uint256 fromIdle = remaining < idle ? remaining : idle;
            if (isSenior) {
                idleSenior -= fromIdle;
            } else {
                idleJunior -= fromIdle;
            }
            require(asset.transfer(recipient, fromIdle), "TRANSFER_FAIL");
            remaining -= fromIdle;
            withdrawn += fromIdle;
        }

        if (remaining > 0) {
            StrategySleeveMock[] storage sleeves = isSenior ? seniorSleeves : juniorSleeves;
            uint256 len = sleeves.length;
            for (uint256 i = 0; i < len && remaining > 0; ++i) {
                uint256 pulled = sleeves[i].withdrawFromSleeve(remaining, recipient);
                remaining -= pulled;
                withdrawn += pulled;
            }
        }

        require(remaining == 0, "INSUFFICIENT_POOL_LIQUIDITY");
        emit PoolWithdrawn(isSenior, recipient, withdrawn);
    }

    function allocateToSleeve(bool isSenior, uint256 sleeveIndex, uint256 amount) external onlySleeveManager {
        require(amount > 0, "ZERO_AMOUNT");
        StrategySleeveMock sleeve = _getSleeve(isSenior, sleeveIndex);
        if (isSenior) {
            require(idleSenior >= amount, "INSUFFICIENT_IDLE");
            idleSenior -= amount;
        } else {
            require(idleJunior >= amount, "INSUFFICIENT_IDLE");
            idleJunior -= amount;
        }
        require(asset.approve(address(sleeve), amount), "APPROVE_FAIL");
        sleeve.depositToSleeve(amount);
        emit AllocatedToSleeve(isSenior, sleeveIndex, amount);
    }

    function recallFromSleeve(bool isSenior, uint256 sleeveIndex, uint256 amount)
        external
        onlySleeveManager
        returns (uint256 pulled)
    {
        require(amount > 0, "ZERO_AMOUNT");
        StrategySleeveMock sleeve = _getSleeve(isSenior, sleeveIndex);
        pulled = sleeve.withdrawFromSleeve(amount, address(this));
        if (isSenior) {
            idleSenior += pulled;
        } else {
            idleJunior += pulled;
        }
        emit RecalledFromSleeve(isSenior, sleeveIndex, pulled);
    }

    function repaySleeveDebt(bool isSenior, uint256 sleeveIndex, uint256 amount)
        external
        onlySleeveManager
        returns (uint256 repaid)
    {
        require(amount > 0, "ZERO_AMOUNT");
        StrategySleeveMock sleeve = _getSleeve(isSenior, sleeveIndex);
        if (isSenior) {
            require(idleSenior >= amount, "INSUFFICIENT_IDLE");
            idleSenior -= amount;
        } else {
            require(idleJunior >= amount, "INSUFFICIENT_IDLE");
            idleJunior -= amount;
        }
        require(asset.approve(address(sleeve), amount), "APPROVE_FAIL");
        repaid = sleeve.repaySleeveDebt(amount);
        if (repaid < amount) {
            uint256 refund = amount - repaid;
            if (isSenior) {
                idleSenior += refund;
            } else {
                idleJunior += refund;
            }
        }
        emit SleeveDebtRepaid(isSenior, sleeveIndex, repaid);
    }

    /// @notice Returns the reported raw NAV of a tranche pool across idle cash and active sleeves.
    function poolRawNav(bool isSenior) public view returns (uint256 nav) {
        nav = isSenior ? idleSenior : idleJunior;
        StrategySleeveMock[] storage sleeves = isSenior ? seniorSleeves : juniorSleeves;
        uint256 len = sleeves.length;
        for (uint256 i = 0; i < len; ++i) {
            uint256 col = sleeves[i].collateralAssets();
            uint256 debt = sleeves[i].debtAssets();
            nav += TrancheMathLib.zeroFloorSub(col, debt);
        }
    }

    function totalRawNav() external view returns (uint256) {
        return poolRawNav(true) + poolRawNav(false);
    }

    function poolWithdrawableLiquidity(bool isSenior) external view returns (uint256 liq) {
        liq = isSenior ? idleSenior : idleJunior;
        StrategySleeveMock[] storage sleeves = isSenior ? seniorSleeves : juniorSleeves;
        uint256 len = sleeves.length;
        for (uint256 i = 0; i < len; ++i) {
            liq += sleeves[i].withdrawableLiquidity();
        }
    }

    function sleeveCount(bool isSenior) external view returns (uint256) {
        return isSenior ? seniorSleeves.length : juniorSleeves.length;
    }

    function _getSleeve(bool isSenior, uint256 sleeveIndex) internal view returns (StrategySleeveMock) {
        StrategySleeveMock[] storage sleeves = isSenior ? seniorSleeves : juniorSleeves;
        require(sleeveIndex < sleeves.length, "BAD_SLEEVE_INDEX");
        return sleeves[sleeveIndex];
    }
}
