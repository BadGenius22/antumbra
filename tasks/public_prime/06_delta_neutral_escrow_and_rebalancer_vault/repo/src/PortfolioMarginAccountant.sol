// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {VaultAccessControl} from "./VaultAccessControl.sol";
import {PortfolioMarginVenueMock} from "./PortfolioMarginVenueMock.sol";

/// @title PortfolioMarginAccountant
/// @notice Aggregates portfolio-margin venue backing and calculates distributable surplus for yield settlement.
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

    /// @notice Returns net portfolio-margin backing across all registered venues.
    function totalPortfolioMarginBackingSigned() public view returns (int256 netBacking) {
        uint256 len = venues.length;
        for (uint256 i = 0; i < len; ++i) {
            netBacking += int256(venueSuppliedBalance(i));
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
