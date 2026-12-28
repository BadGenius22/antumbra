// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./SettlementAccessControl.sol";

contract SettlementComplianceRegistry {
    SettlementAccessControl public immutable accessControl;

    bool public allowlistEnabled;
    bool public blocklistEnabled;
    uint256 public blockedCount;
    uint256 public allowlistedCount;

    mapping(address => bool) public isBlocked;
    mapping(address => bool) public isAllowlisted;
    mapping(address => uint256) public lastStatusChangeAt;

    event AccountBlocked(address indexed account, bool blocked);
    event AccountAllowlisted(address indexed account, bool allowed);
    event ComplianceModeUpdated(bool allowlistMode, bool blocklistMode);

    modifier onlyAdmin() {
        require(accessControl.hasRole(accessControl.ADMIN_ROLE(), msg.sender), "ONLY_ADMIN");
        _;
    }

    constructor(address accessControl_) {
        require(accessControl_ != address(0), "ZERO_AC");
        accessControl = SettlementAccessControl(accessControl_);
        blocklistEnabled = true;
        allowlistEnabled = false;
    }

    function setComplianceModes(bool allowlistMode, bool blocklistMode) external onlyAdmin {
        allowlistEnabled = allowlistMode;
        blocklistEnabled = blocklistMode;
        emit ComplianceModeUpdated(allowlistMode, blocklistMode);
    }

    function setBlocked(address account, bool blocked) external onlyAdmin {
        require(account != address(0), "ZERO_ACCOUNT");
        bool prev = isBlocked[account];
        if (prev != blocked) {
            isBlocked[account] = blocked;
            lastStatusChangeAt[account] = block.timestamp;
            if (blocked) {
                blockedCount += 1;
            } else if (blockedCount > 0) {
                blockedCount -= 1;
            }
            emit AccountBlocked(account, blocked);
        }
    }

    function setAllowlisted(address account, bool allowed) external onlyAdmin {
        require(account != address(0), "ZERO_ACCOUNT");
        bool prev = isAllowlisted[account];
        if (prev != allowed) {
            isAllowlisted[account] = allowed;
            lastStatusChangeAt[account] = block.timestamp;
            if (allowed) {
                allowlistedCount += 1;
            } else if (allowlistedCount > 0) {
                allowlistedCount -= 1;
            }
            emit AccountAllowlisted(account, allowed);
        }
    }

    function batchSetBlocked(address[] calldata accounts, bool blocked) external onlyAdmin {
        for (uint256 i = 0; i < accounts.length; i++) {
            address account = accounts[i];
            if (account == address(0)) continue;
            bool prev = isBlocked[account];
            if (prev != blocked) {
                isBlocked[account] = blocked;
                lastStatusChangeAt[account] = block.timestamp;
                if (blocked) blockedCount += 1;
                else if (blockedCount > 0) blockedCount -= 1;
                emit AccountBlocked(account, blocked);
            }
        }
    }

    function checkAccount(address account) public view returns (bool) {
        if (account == address(0)) return true;
        if (blocklistEnabled && isBlocked[account]) return false;
        if (allowlistEnabled && !isAllowlisted[account]) return false;
        return true;
    }

    function checkTransferActors(address spender, address from, address to) external view returns (bool) {
        if (!checkAccount(spender)) return false;
        if (!checkAccount(from)) return false;
        if (!checkAccount(to)) return false;
        return true;
    }
}
