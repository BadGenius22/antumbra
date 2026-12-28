// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {VaultAccessControl} from "./VaultAccessControl.sol";
import {PortfolioMarginVenueMock} from "./PortfolioMarginVenueMock.sol";

/// @title PortfolioMarginAccountant
/// @notice Aggregates signed portfolio-margin venue backing (supplied minus borrowed debt) and calculates distributable surplus.
contract PortfolioMarginAccountant {
    VaultAccessControl public immutable acl;
    address public vault;

    PortfolioMarginVenueMock[] public venues;
    mapping(address => bool) public isRegisteredVenue;

    event VaultConfigured(address indexed vault);
    event VenueRegistered(address indexed venue, uint256 index);

    modifier onlyAdmin() {
        require(acl.hasRole(acl.ADMIN_ROLE(), msg.sender), "NOT_ADMIN");
        _;
    }

    constructor(address _acl) {
        require(_acl != address(0), "ZERO_ACL");
        acl = VaultAccessControl(_acl);
    }

    function setVault(address _vault) external onlyAdmin {
        require(_vault != address(0), "ZERO_VAULT");
        require(vault == address(0), "VAULT_SET");
        vault = _vault;
        emit VaultConfigured(_vault);
    }

    function registerVenue(address venue) external onlyAdmin returns (uint256 index) {
        require(venue != address(0), "ZERO_VENUE");
        require(!isRegisteredVenue[venue], "ALREADY_REGISTERED");
        isRegisteredVenue[venue] = true;
        venues.push(PortfolioMarginVenueMock(venue));
        index = venues.length - 1;
        emit VenueRegistered(venue, index);
    }

    /// @notice Reads supplied portfolio-margin collateral for the vault from a registered venue.
    function venueSuppliedBalance(uint256 index) public view returns (uint256 supplied) {
        require(index < venues.length, "BAD_VENUE");
        (supplied, , ) = venues[index].getMarginState(vault);
    }

    /// @notice Reads signed net equity (suppliedAssets - borrowedDebt) for the vault on a venue.
    function venueNetBalanceSigned(uint256 index) public view returns (int256) {
        require(index < venues.length, "BAD_VENUE");
        (uint256 supplied, uint256 borrowed, ) = venues[index].getMarginState(vault);
        return int256(supplied) - int256(borrowed);
    }

    /// @notice Returns signed net portfolio-margin backing across all registered venues, accounting for borrow liabilities.
    function totalPortfolioMarginBackingSigned() public view returns (int256 netBacking) {
        uint256 len = venues.length;
        for (uint256 i = 0; i < len; ++i) {
            netBacking += venueNetBalanceSigned(i);
        }
    }

    function totalPortfolioMarginBacking() external view returns (uint256) {
        int256 net = totalPortfolioMarginBackingSigned();
        return net > 0 ? uint256(net) : 0;
    }

    /// @notice Computes free distributable surplus above total vault share liabilities and pending obligations.
    function distributableSurplus(
        uint256 baseVaultAssets,
        uint256 totalLiabilities,
        uint256 pendingObligations
    ) external view returns (uint256) {
        int256 totalBacking = int256(baseVaultAssets) + totalPortfolioMarginBackingSigned();
        int256 required = int256(totalLiabilities) + int256(pendingObligations);
        if (totalBacking <= required) return 0;
        return uint256(totalBacking - required);
    }

    function venueCount() external view returns (uint256) {
        return venues.length;
    }
}
