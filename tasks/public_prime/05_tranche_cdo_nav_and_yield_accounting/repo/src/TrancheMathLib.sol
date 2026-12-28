// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title TrancheMathLib
/// @notice Pure fixed-point WAD arithmetic, proportional attribution, and CDO risk-ratio helpers.
library TrancheMathLib {
    uint256 internal constant WAD = 1e18;
    uint256 internal constant BPS = 10_000;

    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    function max(uint256 a, uint256 b) internal pure returns (uint256) {
        return a > b ? a : b;
    }

    function zeroFloorSub(uint256 a, uint256 b) internal pure returns (uint256) {
        return a > b ? a - b : 0;
    }

    function mulDivDown(uint256 x, uint256 y, uint256 denom) internal pure returns (uint256) {
        require(denom > 0, "DIV_ZERO");
        return (x * y) / denom;
    }

    function mulDivUp(uint256 x, uint256 y, uint256 denom) internal pure returns (uint256) {
        require(denom > 0, "DIV_ZERO");
        if (x == 0 || y == 0) return 0;
        return ((x * y) - 1) / denom + 1;
    }

    function wadMulDown(uint256 x, uint256 y) internal pure returns (uint256) {
        return (x * y) / WAD;
    }

    function wadMulUp(uint256 x, uint256 y) internal pure returns (uint256) {
        return mulDivUp(x, y, WAD);
    }

    function wadDivDown(uint256 x, uint256 y) internal pure returns (uint256) {
        require(y > 0, "DIV_ZERO");
        return (x * WAD) / y;
    }

    function wadDivUp(uint256 x, uint256 y) internal pure returns (uint256) {
        return mulDivUp(x, WAD, y);
    }

    /// @notice Computes Senior Loan-to-Value ratio in WAD: stEffective / (stEffective + jtEffective).
    function computeLtvWad(uint256 stEffectiveNav, uint256 jtEffectiveNav) internal pure returns (uint256) {
        uint256 total = stEffectiveNav + jtEffectiveNav;
        if (total == 0) return 0;
        return (stEffectiveNav * WAD) / total;
    }

    /// @notice Computes coverage utilization in WAD: (stRaw * coverageWad) / jtEffective.
    /// Returns type(uint256).max if coverage is required (stRaw > 0 && coverageWad > 0) while jtEffective == 0.
    function computeUtilizationWad(
        uint256 stRawNav,
        uint256 jtEffectiveNav,
        uint256 coverageWad
    ) internal pure returns (uint256) {
        uint256 requiredCoverage = (stRawNav * coverageWad) / WAD;
        if (requiredCoverage == 0) return 0;
        if (jtEffectiveNav == 0) return type(uint256).max;
        return (requiredCoverage * WAD) / jtEffectiveNav;
    }

    /// @notice Attributes a signed raw NAV delta proportionally to a claim share of the prior raw NAV.
    function attributeSignedDelta(
        int256 totalDelta,
        uint256 claimOnRaw,
        uint256 priorRawNav
    ) internal pure returns (int256) {
        if (totalDelta == 0 || claimOnRaw == 0 || priorRawNav == 0) return 0;
        if (claimOnRaw >= priorRawNav) return totalDelta;
        if (totalDelta > 0) {
            return int256((uint256(totalDelta) * claimOnRaw) / priorRawNav);
        } else {
            uint256 absDelta = uint256(-totalDelta);
            uint256 attributed = (absDelta * claimOnRaw) / priorRawNav;
            return -int256(attributed);
        }
    }

    /// @notice Converts asset value to tranche shares (rounds down to protect existing holders).
    function assetsToSharesDown(
        uint256 assets,
        uint256 totalAssets,
        uint256 totalSupply
    ) internal pure returns (uint256) {
        if (assets == 0) return 0;
        if (totalSupply == 0 || totalAssets == 0) return assets;
        return (assets * totalSupply) / totalAssets;
    }

    /// @notice Converts tranche shares to asset value (rounds down on redemption).
    function sharesToAssetsDown(
        uint256 shares,
        uint256 totalAssets,
        uint256 totalSupply
    ) internal pure returns (uint256) {
        if (shares == 0 || totalSupply == 0 || totalAssets == 0) return 0;
        return (shares * totalAssets) / totalSupply;
    }

    /// @notice Computes maximum Senior withdrawal NAV eligible for self-liquidation bonus to cure LTV to lltvWad.
    function computeCureEligibleSeniorNav(
        uint256 stEffectiveNav,
        uint256 jtEffectiveNav,
        uint256 lltvWad,
        uint256 bonusWad
    ) internal pure returns (uint256) {
        uint256 total = stEffectiveNav + jtEffectiveNav;
        if (total == 0) return 0;
        uint256 stScaled = stEffectiveNav * WAD;
        uint256 lltvLimit = total * lltvWad;
        if (stScaled < lltvLimit) return 0;
        uint256 numerator = stScaled - lltvLimit;
        uint256 lltvWithBonus = (lltvWad * (WAD + bonusWad)) / WAD;
        if (lltvWithBonus >= WAD) {
            return stEffectiveNav;
        }
        uint256 denom = WAD - lltvWithBonus;
        uint256 cureNav = mulDivUp(numerator, 1, denom);
        return min(cureNav, stEffectiveNav);
    }
}
