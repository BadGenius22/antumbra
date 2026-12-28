// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MockAssetToken} from "./MockAssetToken.sol";
import {TrancheAccessControl} from "./TrancheAccessControl.sol";
import {TrancheComplianceRegistry} from "./TrancheComplianceRegistry.sol";
import {SeniorTrancheVault} from "./SeniorTrancheVault.sol";
import {JuniorTrancheVault} from "./JuniorTrancheVault.sol";
import {TrancheKernel} from "./TrancheKernel.sol";

/// @title TrancheRedemptionRouter
/// @notice Asynchronous epoch-based deposit and redemption queue enforcing Senior-first settlement priority.
contract TrancheRedemptionRouter {
    enum RequestStatus {
        NONE,
        PENDING,
        SETTLED,
        CANCELLED,
        REFUNDED,
        FROZEN_HELD
    }

    struct DepositRequest {
        uint256 id;
        address owner;
        address receiver;
        bool isSenior;
        uint256 assets;
        uint256 targetEpoch;
        RequestStatus status;
    }

    struct RedemptionRequest {
        uint256 id;
        address owner;
        address receiver;
        bool isSenior;
        uint256 shares;
        uint256 targetEpoch;
        RequestStatus status;
    }

    MockAssetToken public immutable asset;
    TrancheAccessControl public immutable acl;
    TrancheComplianceRegistry public immutable compliance;
    TrancheKernel public immutable kernel;
    SeniorTrancheVault public immutable seniorVault;
    JuniorTrancheVault public immutable juniorVault;

    uint256 public immutable epochDuration;
    uint256 public immutable genesisTimestamp;

    uint256 public nextDepositId;
    uint256 public nextRedeemId;

    mapping(uint256 => DepositRequest) public depositRequests;
    mapping(uint256 => RedemptionRequest) public redemptionRequests;

    uint256[] public seniorRedeemQueue;
    uint256[] public juniorRedeemQueue;
    uint256[] public depositQueue;

    uint256 public seniorRedeemHead;
    uint256 public juniorRedeemHead;
    uint256 public depositHead;

    event DepositQueued(uint256 indexed id, address indexed owner, address indexed receiver, bool isSenior, uint256 assets, uint256 targetEpoch);
    event RedemptionQueued(uint256 indexed id, address indexed owner, address indexed receiver, bool isSenior, uint256 shares, uint256 targetEpoch);
    event RedemptionCancelled(uint256 indexed id, address indexed owner, address indexed recipient, uint256 shares);
    event RedemptionSettled(uint256 indexed id, address indexed receiver, bool isSenior, uint256 shares, uint256 assetsOut);
    event RedemptionRefunded(uint256 indexed id, address indexed owner, bool isSenior, uint256 shares);
    event DepositSettled(uint256 indexed id, address indexed receiver, bool isSenior, uint256 assets, uint256 sharesMinted);
    event RequestHeldForCompliance(uint256 indexed id, bool isRedemption, address indexed owner);

    modifier whenNotPaused() {
        require(!acl.globalPaused(), "PAUSED");
        _;
    }

    constructor(
        address _asset,
        address _acl,
        address _compliance,
        address _kernel,
        address _seniorVault,
        address _juniorVault,
        uint256 _epochDuration
    ) {
        require(
            _asset != address(0) &&
                _acl != address(0) &&
                _compliance != address(0) &&
                _kernel != address(0) &&
                _seniorVault != address(0) &&
                _juniorVault != address(0),
            "ZERO_ADDR"
        );
        require(_epochDuration > 0, "ZERO_EPOCH");
        asset = MockAssetToken(_asset);
        acl = TrancheAccessControl(_acl);
        compliance = TrancheComplianceRegistry(_compliance);
        kernel = TrancheKernel(_kernel);
        seniorVault = SeniorTrancheVault(_seniorVault);
        juniorVault = JuniorTrancheVault(_juniorVault);
        epochDuration = _epochDuration;
        genesisTimestamp = block.timestamp;
    }

    function currentEpoch() public view returns (uint256) {
        return (block.timestamp - genesisTimestamp) / epochDuration;
    }

    function queueDeposit(bool isSenior, uint256 assets, address receiver)
        external
        whenNotPaused
        returns (uint256 id)
    {
        require(assets > 0, "ZERO_ASSETS");
        require(receiver != address(0), "ZERO_RECEIVER");
        compliance.checkAccount(msg.sender);
        compliance.checkAccount(receiver);
        require(asset.transferFrom(msg.sender, address(this), assets), "TRANSFER_FAIL");

        id = ++nextDepositId;
        uint256 targetEpoch = currentEpoch() + 1;
        depositRequests[id] = DepositRequest({
            id: id,
            owner: msg.sender,
            receiver: receiver,
            isSenior: isSenior,
            assets: assets,
            targetEpoch: targetEpoch,
            status: RequestStatus.PENDING
        });
        depositQueue.push(id);
        emit DepositQueued(id, msg.sender, receiver, isSenior, assets, targetEpoch);
    }

    function queueRedemption(bool isSenior, uint256 shares, address receiver)
        external
        whenNotPaused
        returns (uint256 id)
    {
        require(shares > 0, "ZERO_SHARES");
        require(receiver != address(0), "ZERO_RECEIVER");
        compliance.checkAccount(msg.sender);
        compliance.checkAccount(receiver);

        if (isSenior) {
            require(seniorVault.transferFrom(msg.sender, address(this), shares), "TRANSFER_FAIL");
        } else {
            require(juniorVault.transferFrom(msg.sender, address(this), shares), "TRANSFER_FAIL");
        }

        id = ++nextRedeemId;
        uint256 targetEpoch = currentEpoch() + 1;
        redemptionRequests[id] = RedemptionRequest({
            id: id,
            owner: msg.sender,
            receiver: receiver,
            isSenior: isSenior,
            shares: shares,
            targetEpoch: targetEpoch,
            status: RequestStatus.PENDING
        });
        if (isSenior) {
            seniorRedeemQueue.push(id);
        } else {
            juniorRedeemQueue.push(id);
        }
        emit RedemptionQueued(id, msg.sender, receiver, isSenior, shares, targetEpoch);
    }

    function cancelRedemption(uint256 requestId, address recipient) external whenNotPaused {
        RedemptionRequest storage req = redemptionRequests[requestId];
        require(req.status == RequestStatus.PENDING, "NOT_PENDING");
        require(req.owner == msg.sender, "NOT_OWNER");
        require(recipient != address(0), "ZERO_RECIPIENT");
        compliance.checkAccount(req.owner);
        compliance.checkAccount(recipient);

        req.status = RequestStatus.CANCELLED;
        if (req.isSenior) {
            require(seniorVault.transfer(recipient, req.shares), "TRANSFER_FAIL");
        } else {
            require(juniorVault.transfer(recipient, req.shares), "TRANSFER_FAIL");
        }
        emit RedemptionCancelled(requestId, req.owner, recipient, req.shares);
    }

    /// @notice Settles matured redemption and deposit queues up to the current epoch.
    function settleEpochQueue(uint256 maxSteps) external whenNotPaused returns (uint256 processed) {
        require(maxSteps > 0, "ZERO_STEPS");
        uint256 epochNow = currentEpoch();

        kernel.syncAccounting();

        (uint256 stSteps, bool seniorBacklog) = _settleSeniorRedemptions(epochNow, maxSteps);
        processed += stSteps;

        if (!seniorBacklog && processed < maxSteps) {
            processed += _settleJuniorRedemptions(epochNow, maxSteps - processed);
        }

        if (processed < maxSteps) {
            processed += _settleDeposits(epochNow, maxSteps - processed);
        }
    }

    function _settleSeniorRedemptions(uint256 epochNow, uint256 budget)
        internal
        returns (uint256 steps, bool seniorBacklog)
    {
        while (seniorRedeemHead < seniorRedeemQueue.length && steps < budget) {
            uint256 id = seniorRedeemQueue[seniorRedeemHead];
            RedemptionRequest storage req = redemptionRequests[id];

            if (req.status != RequestStatus.PENDING) {
                seniorRedeemHead += 1;
                continue;
            }
            if (req.targetEpoch > epochNow) {
                break;
            }

            if (!compliance.isAccountCompliant(req.owner) || !compliance.isAccountCompliant(req.receiver)) {
                req.status = RequestStatus.FROZEN_HELD;
                seniorRedeemHead += 1;
                steps += 1;
                emit RequestHeldForCompliance(id, true, req.owner);
                continue;
            }

            // Reprice against canonical post-burn Senior effective NAV and share supply.
            (uint256 quoteNav, ) = kernel.previewRedeemSenior(req.shares);
            if (quoteNav == 0) {
                req.status = RequestStatus.REFUNDED;
                seniorRedeemHead += 1;
                require(seniorVault.transfer(req.owner, req.shares), "TRANSFER_FAIL");
                emit RedemptionRefunded(id, req.owner, true, req.shares);
                steps += 1;
                continue;
            }

            try kernel.redeemSenior(req.shares, req.receiver) returns (uint256 outAssets) {
                req.status = RequestStatus.SETTLED;
                seniorRedeemHead += 1;
                steps += 1;
                emit RedemptionSettled(id, req.receiver, true, req.shares, outAssets);
            } catch {
                seniorBacklog = true;
                break;
            }
        }
    }

    function _settleJuniorRedemptions(uint256 epochNow, uint256 budget) internal returns (uint256 steps) {
        while (juniorRedeemHead < juniorRedeemQueue.length && steps < budget) {
            uint256 id = juniorRedeemQueue[juniorRedeemHead];
            RedemptionRequest storage req = redemptionRequests[id];

            if (req.status != RequestStatus.PENDING) {
                juniorRedeemHead += 1;
                continue;
            }
            if (req.targetEpoch > epochNow) {
                break;
            }

            if (!compliance.isAccountCompliant(req.owner) || !compliance.isAccountCompliant(req.receiver)) {
                req.status = RequestStatus.FROZEN_HELD;
                juniorRedeemHead += 1;
                steps += 1;
                emit RequestHeldForCompliance(id, true, req.owner);
                continue;
            }

            uint256 quoteAssets = kernel.previewRedeemJunior(req.shares);
            if (quoteAssets == 0) {
                req.status = RequestStatus.REFUNDED;
                juniorRedeemHead += 1;
                require(juniorVault.transfer(req.owner, req.shares), "TRANSFER_FAIL");
                emit RedemptionRefunded(id, req.owner, false, req.shares);
                steps += 1;
                continue;
            }

            try kernel.redeemJunior(req.shares, req.receiver) returns (uint256 outAssets) {
                req.status = RequestStatus.SETTLED;
                juniorRedeemHead += 1;
                steps += 1;
                emit RedemptionSettled(id, req.receiver, false, req.shares, outAssets);
            } catch {
                break;
            }
        }
    }

    function _settleDeposits(uint256 epochNow, uint256 budget) internal returns (uint256 steps) {
        while (depositHead < depositQueue.length && steps < budget) {
            uint256 id = depositQueue[depositHead];
            DepositRequest storage req = depositRequests[id];

            if (req.status != RequestStatus.PENDING) {
                depositHead += 1;
                continue;
            }
            if (req.targetEpoch > epochNow) {
                break;
            }

            if (!compliance.isAccountCompliant(req.owner) || !compliance.isAccountCompliant(req.receiver)) {
                req.status = RequestStatus.FROZEN_HELD;
                depositHead += 1;
                steps += 1;
                emit RequestHeldForCompliance(id, false, req.owner);
                continue;
            }

            require(asset.approve(address(kernel), req.assets), "APPROVE_FAIL");
            if (req.isSenior) {
                try kernel.depositSenior(req.assets, req.receiver) returns (uint256 minted) {
                    req.status = RequestStatus.SETTLED;
                    depositHead += 1;
                    steps += 1;
                    emit DepositSettled(id, req.receiver, true, req.assets, minted);
                } catch {
                    break;
                }
            } else {
                try kernel.depositJunior(req.assets, req.receiver) returns (uint256 minted) {
                    req.status = RequestStatus.SETTLED;
                    depositHead += 1;
                    steps += 1;
                    emit DepositSettled(id, req.receiver, false, req.assets, minted);
                } catch {
                    break;
                }
            }
        }
    }

    function pendingSeniorRedeemCount() external view returns (uint256) {
        return seniorRedeemQueue.length - seniorRedeemHead;
    }

    function pendingJuniorRedeemCount() external view returns (uint256) {
        return juniorRedeemQueue.length - juniorRedeemHead;
    }

    function pendingDepositCount() external view returns (uint256) {
        return depositQueue.length - depositHead;
    }
}
