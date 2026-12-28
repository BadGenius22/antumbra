// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TrancheAccessControl} from "./TrancheAccessControl.sol";

/// @title TrancheComplianceRegistry
/// @notice Account freeze and transfer restriction registry enforced across tranche vaults and routers.
contract TrancheComplianceRegistry {
    TrancheAccessControl public immutable acl;

    mapping(address => bool) public isFrozen;
    mapping(address => bool) public isAllowlisted;
    bool public allowlistMode;

    event AccountFreezeUpdated(address indexed account, bool frozen);
    event AccountAllowlistUpdated(address indexed account, bool allowed);
    event AllowlistModeUpdated(bool enabled);

    modifier onlyCompliance() {
        require(
            acl.hasRole(acl.COMPLIANCE_ROLE(), msg.sender) || acl.hasRole(acl.ADMIN_ROLE(), msg.sender),
            "NOT_COMPLIANCE"
        );
        _;
    }

    constructor(address _acl) {
        require(_acl != address(0), "ZERO_ACL");
        acl = TrancheAccessControl(_acl);
    }

    function setFrozen(address account, bool frozen) external onlyCompliance {
        require(account != address(0), "ZERO_ACCOUNT");
        isFrozen[account] = frozen;
        emit AccountFreezeUpdated(account, frozen);
    }

    function setAllowlisted(address account, bool allowed) external onlyCompliance {
        require(account != address(0), "ZERO_ACCOUNT");
        isAllowlisted[account] = allowed;
        emit AccountAllowlistUpdated(account, allowed);
    }

    function setAllowlistMode(bool enabled) external onlyCompliance {
        allowlistMode = enabled;
        emit AllowlistModeUpdated(enabled);
    }

    function isAccountCompliant(address account) public view returns (bool) {
        if (account == address(0)) return true;
        if (isFrozen[account]) return false;
        if (allowlistMode && !isAllowlisted[account]) return false;
        return true;
    }

    function checkTransfer(address from, address to) external view {
        require(isAccountCompliant(from), "FROM_RESTRICTED");
        require(isAccountCompliant(to), "TO_RESTRICTED");
    }

    function checkAccount(address account) external view {
        require(isAccountCompliant(account), "ACCOUNT_RESTRICTED");
    }
}
