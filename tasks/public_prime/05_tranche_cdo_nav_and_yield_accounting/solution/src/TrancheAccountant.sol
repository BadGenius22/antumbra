// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TrancheAccessControl} from "./TrancheAccessControl.sol";
import {TrancheMathLib} from "./TrancheMathLib.sol";

/// @title TrancheAccountant
/// @notice Tracks Senior/Junior effective NAVs, impermanent loss waterfalls, coverage/LLTV ratios, and market state.
contract TrancheAccountant {
    using TrancheMathLib for uint256;

    enum MarketState {
        PERPETUAL,
        FIXED_TERM
    }

    struct SyncPreview {
        uint256 newStEffectiveNav;
        uint256 newJtEffectiveNav;
        uint256 newStImpermanentLoss;
        uint256 newJtCoverageImpermanentLoss;
        uint256 newJtSelfImpermanentLoss;
        uint256 stFeeAssets;
        uint256 jtFeeAssets;
        MarketState newMarketState;
        uint256 newFixedTermEnd;
    }

    uint256 public constant WAD = 1e18;
    uint256 public constant MAX_FEE_WAD = 0.50e18;
    uint256 public constant MAX_BONUS_WAD = 0.25e18;

    TrancheAccessControl public immutable acl;
    address public kernel;

    uint256 public lastSeniorRawNav;
    uint256 public lastJuniorRawNav;
    uint256 public seniorEffectiveNav;
    uint256 public juniorEffectiveNav;

    uint256 public seniorImpermanentLoss;
    uint256 public juniorCoverageImpermanentLoss;
    uint256 public juniorSelfImpermanentLoss;

    MarketState public marketState;
    uint256 public fixedTermDuration;
    uint256 public fixedTermEndTimestamp;

    uint256 public coverageWad;
    uint256 public lltvWad;
    uint256 public yieldShareWad;
    uint256 public seniorFeeWad;
    uint256 public juniorFeeWad;
    uint256 public selfLiqBonusWad;

    event KernelConfigured(address indexed kernel);
    event AccountingSynced(
        uint256 stRawNav,
        uint256 jtRawNav,
        uint256 stEffectiveNav,
        uint256 jtEffectiveNav,
        MarketState state
    );
    event MarketStateTransitioned(MarketState oldState, MarketState newState, uint256 fixedTermEnd);
    event RiskParametersUpdated(uint256 coverageWad, uint256 lltvWad, uint256 yieldShareWad, uint256 selfLiqBonusWad);
    event FixedTermDurationUpdated(uint256 oldDuration, uint256 newDuration);
    event FeeRatesUpdated(uint256 seniorFeeWad, uint256 juniorFeeWad);

    modifier onlyKernel() {
        require(msg.sender == kernel, "ONLY_KERNEL");
        _;
    }

    modifier onlyRiskManager() {
        require(
            acl.hasRole(acl.RISK_MANAGER_ROLE(), msg.sender) || acl.hasRole(acl.ADMIN_ROLE(), msg.sender),
            "NOT_RISK_MANAGER"
        );
        _;
    }

    modifier onlyAdmin() {
        require(acl.hasRole(acl.ADMIN_ROLE(), msg.sender), "NOT_ADMIN");
        _;
    }

    constructor(
        address _acl,
        uint256 _coverageWad,
        uint256 _lltvWad,
        uint256 _yieldShareWad,
        uint256 _seniorFeeWad,
        uint256 _juniorFeeWad,
        uint256 _selfLiqBonusWad,
        uint256 _fixedTermDuration
    ) {
        require(_acl != address(0), "ZERO_ACL");
        require(_seniorFeeWad <= MAX_FEE_WAD && _juniorFeeWad <= MAX_FEE_WAD, "BAD_FEE");
        _validateStaticRiskConfig(_coverageWad, _lltvWad, _yieldShareWad, _selfLiqBonusWad);

        acl = TrancheAccessControl(_acl);
        coverageWad = _coverageWad;
        lltvWad = _lltvWad;
        yieldShareWad = _yieldShareWad;
        seniorFeeWad = _seniorFeeWad;
        juniorFeeWad = _juniorFeeWad;
        selfLiqBonusWad = _selfLiqBonusWad;
        fixedTermDuration = _fixedTermDuration;
        marketState = MarketState.PERPETUAL;
    }

    function setKernel(address _kernel) external onlyAdmin {
        require(_kernel != address(0), "ZERO_KERNEL");
        require(kernel == address(0), "KERNEL_SET");
        kernel = _kernel;
        emit KernelConfigured(_kernel);
    }

    function setCoverageWad(uint256 newCoverage) external onlyRiskManager {
        _validateRiskConfigWithLiveState(newCoverage, lltvWad, yieldShareWad, selfLiqBonusWad);
        coverageWad = newCoverage;
        emit RiskParametersUpdated(coverageWad, lltvWad, yieldShareWad, selfLiqBonusWad);
    }

    function setLltvWad(uint256 newLltv) external onlyRiskManager {
        _validateRiskConfigWithLiveState(coverageWad, newLltv, yieldShareWad, selfLiqBonusWad);
        lltvWad = newLltv;
        emit RiskParametersUpdated(coverageWad, lltvWad, yieldShareWad, selfLiqBonusWad);
    }

    function setRiskParameters(
        uint256 newCoverage,
        uint256 newLltv,
        uint256 newYieldShare,
        uint256 newSelfLiqBonus
    ) external onlyRiskManager {
        _validateRiskConfigWithLiveState(newCoverage, newLltv, newYieldShare, newSelfLiqBonus);
        coverageWad = newCoverage;
        lltvWad = newLltv;
        yieldShareWad = newYieldShare;
        selfLiqBonusWad = newSelfLiqBonus;
        emit RiskParametersUpdated(coverageWad, lltvWad, yieldShareWad, selfLiqBonusWad);
    }

    function setFixedTermDuration(uint256 newDuration) external onlyRiskManager {
        if (newDuration == 0) {
            require(marketState == MarketState.PERPETUAL, "ACTIVE_FIXED_TERM");
        }
        uint256 oldDuration = fixedTermDuration;
        fixedTermDuration = newDuration;
        emit FixedTermDurationUpdated(oldDuration, newDuration);
    }

    function setFeeRates(uint256 newSeniorFeeWad, uint256 newJuniorFeeWad) external onlyRiskManager {
        require(newSeniorFeeWad <= MAX_FEE_WAD && newJuniorFeeWad <= MAX_FEE_WAD, "BAD_FEE");
        seniorFeeWad = newSeniorFeeWad;
        juniorFeeWad = newJuniorFeeWad;
        emit FeeRatesUpdated(newSeniorFeeWad, newJuniorFeeWad);
    }

    /// @notice Previews the tranche NAV and IL waterfall given live Senior and Junior raw NAVs.
    function previewSync(
        uint256 stRawNav,
        uint256 jtRawNav,
        uint256 stSupply,
        uint256 jtSupply
    ) public view returns (SyncPreview memory p) {
        p = SyncPreview({
            newStEffectiveNav: seniorEffectiveNav,
            newJtEffectiveNav: juniorEffectiveNav,
            newStImpermanentLoss: seniorImpermanentLoss,
            newJtCoverageImpermanentLoss: juniorCoverageImpermanentLoss,
            newJtSelfImpermanentLoss: juniorSelfImpermanentLoss,
            stFeeAssets: 0,
            jtFeeAssets: 0,
            newMarketState: marketState,
            newFixedTermEnd: fixedTermEndTimestamp
        });

        _settleTermExpiryIfNeeded(p);

        (int256 deltaSt, int256 deltaJt) = _computeAttributedDeltas(
            stRawNav,
            jtRawNav,
            p.newStEffectiveNav,
            p.newJtEffectiveNav,
            p.newStImpermanentLoss,
            stSupply
        );

        _applyJuniorDelta(p, deltaJt);
        _applySeniorDelta(p, deltaSt, jtSupply);
        _settleTermExpiryIfNeeded(p);
    }

    function preOpSync(
        uint256 stRawNav,
        uint256 jtRawNav,
        uint256 stSupply,
        uint256 jtSupply
    ) external onlyKernel returns (uint256 stFeeAssets, uint256 jtFeeAssets) {
        SyncPreview memory p = previewSync(stRawNav, jtRawNav, stSupply, jtSupply);
        MarketState prevState = marketState;

        lastSeniorRawNav = stRawNav;
        lastJuniorRawNav = jtRawNav;
        seniorEffectiveNav = p.newStEffectiveNav;
        juniorEffectiveNav = p.newJtEffectiveNav;
        seniorImpermanentLoss = p.newStImpermanentLoss;
        juniorCoverageImpermanentLoss = p.newJtCoverageImpermanentLoss;
        juniorSelfImpermanentLoss = p.newJtSelfImpermanentLoss;
        marketState = p.newMarketState;
        fixedTermEndTimestamp = p.newFixedTermEnd;

        if (prevState != marketState) {
            emit MarketStateTransitioned(prevState, marketState, fixedTermEndTimestamp);
        }
        emit AccountingSynced(stRawNav, jtRawNav, seniorEffectiveNav, juniorEffectiveNav, marketState);

        return (p.stFeeAssets, p.jtFeeAssets);
    }

    function postOpSyncSeniorDeposit(uint256 assets) external onlyKernel {
        require(seniorImpermanentLoss == 0, "ST_IMPERMANENT_LOSS");
        if (seniorEffectiveNav > 0) {
            require(currentLtvWad() < lltvWad, "LLTV_BREACHED");
        }

        lastSeniorRawNav += assets;
        seniorEffectiveNav += assets;

        uint256 util = TrancheMathLib.computeUtilizationWad(lastSeniorRawNav, juniorEffectiveNav, coverageWad);
        require(util <= WAD, "COVERAGE_EXCEEDED");
        require(currentLtvWad() < lltvWad, "LLTV_BREACHED");
    }

    function postOpSyncJuniorDeposit(uint256 assets) external onlyKernel {
        lastJuniorRawNav += assets;
        juniorEffectiveNav += assets;
    }

    /// @notice Computes the self-liquidation bonus capped to the Senior NAV withdrawal needed to cure LTV to LLTV.
    function previewSelfLiquidationBonus(uint256 stNavWithdrawn) public view returns (uint256 bonus) {
        if (stNavWithdrawn == 0 || selfLiqBonusWad == 0 || juniorEffectiveNav == 0) return 0;
        uint256 ltv = currentLtvWad();
        if (ltv < lltvWad) return 0;

        uint256 cureEligible = TrancheMathLib.computeCureEligibleSeniorNav(
            seniorEffectiveNav,
            juniorEffectiveNav,
            lltvWad,
            selfLiqBonusWad
        );
        uint256 eligibleNav = TrancheMathLib.min(stNavWithdrawn, cureEligible);
        uint256 rawBonus = (eligibleNav * selfLiqBonusWad) / WAD;
        bonus = TrancheMathLib.min(rawBonus, juniorEffectiveNav);
    }

    function postOpSyncSeniorRedeem(
        uint256 stNavWithdrawn,
        uint256 bonusPaid,
        uint256 fromStRaw,
        uint256 fromJtRaw
    ) external onlyKernel {
        uint256 preStEff = seniorEffectiveNav;
        require(stNavWithdrawn <= preStEff, "ST_NAV_EXCEEDED");
        require(bonusPaid <= juniorEffectiveNav, "JT_BONUS_EXCEEDED");

        if (seniorImpermanentLoss > 0 && preStEff > 0) {
            uint256 ilReduction = (seniorImpermanentLoss * stNavWithdrawn) / preStEff;
            seniorImpermanentLoss = TrancheMathLib.zeroFloorSub(seniorImpermanentLoss, ilReduction);
        }

        seniorEffectiveNav = preStEff - stNavWithdrawn;
        juniorEffectiveNav -= bonusPaid;
        lastSeniorRawNav -= fromStRaw;
        lastJuniorRawNav -= fromJtRaw;
    }

    function postOpSyncJuniorRedeem(
        uint256 jtNavWithdrawn,
        uint256 fromStRaw,
        uint256 fromJtRaw
    ) external onlyKernel {
        uint256 preJtEff = juniorEffectiveNav;
        require(jtNavWithdrawn <= preJtEff, "JT_NAV_EXCEEDED");
        require(marketState == MarketState.PERPETUAL, "FIXED_TERM_LOCKED");

        if (juniorSelfImpermanentLoss > 0 && preJtEff > 0) {
            uint256 ilReduction = (juniorSelfImpermanentLoss * jtNavWithdrawn) / preJtEff;
            juniorSelfImpermanentLoss = TrancheMathLib.zeroFloorSub(juniorSelfImpermanentLoss, ilReduction);
        }

        juniorEffectiveNav = preJtEff - jtNavWithdrawn;
        lastSeniorRawNav -= fromStRaw;
        lastJuniorRawNav -= fromJtRaw;

        uint256 util = TrancheMathLib.computeUtilizationWad(lastSeniorRawNav, juniorEffectiveNav, coverageWad);
        require(util <= WAD, "COVERAGE_EXCEEDED");
        if (seniorEffectiveNav > 0) {
            require(currentLtvWad() < lltvWad, "LLTV_BREACHED");
        }
    }

    function currentLtvWad() public view returns (uint256) {
        return TrancheMathLib.computeLtvWad(seniorEffectiveNav, juniorEffectiveNav);
    }

    function currentUtilizationWad() public view returns (uint256) {
        return TrancheMathLib.computeUtilizationWad(lastSeniorRawNav, juniorEffectiveNav, coverageWad);
    }

    function maxSeniorDepositAssets() external view returns (uint256) {
        if (seniorImpermanentLoss > 0) return 0;
        if (seniorEffectiveNav > 0 && currentLtvWad() >= lltvWad) return 0;
        if (juniorEffectiveNav == 0) return 0;

        uint256 maxByCoverage = coverageWad == 0
            ? type(uint256).max
            : TrancheMathLib.zeroFloorSub((juniorEffectiveNav * WAD) / coverageWad, lastSeniorRawNav);

        uint256 maxStEffByLltv = (juniorEffectiveNav * lltvWad) / (WAD - lltvWad);
        uint256 maxByLltv = TrancheMathLib.zeroFloorSub(maxStEffByLltv, seniorEffectiveNav);
        if (maxByLltv > 0 && TrancheMathLib.computeLtvWad(seniorEffectiveNav + maxByLltv, juniorEffectiveNav) >= lltvWad) {
            maxByLltv -= 1;
        }

        return TrancheMathLib.min(maxByCoverage, maxByLltv);
    }

    function _validateStaticRiskConfig(
        uint256 _coverageWad,
        uint256 _lltvWad,
        uint256 _yieldShareWad,
        uint256 _selfLiqBonusWad
    ) internal pure {
        require(_coverageWad > 0 && _coverageWad < WAD, "BAD_COVERAGE");
        require(_lltvWad > 0 && _lltvWad < WAD, "BAD_LLTV");
        require(_yieldShareWad <= WAD, "BAD_YIELD_SHARE");
        require(_selfLiqBonusWad <= MAX_BONUS_WAD, "BAD_BONUS");
        require((_lltvWad * (WAD + _selfLiqBonusWad)) / WAD < WAD, "BAD_LLTV_BONUS");
        require((WAD * WAD) / (WAD + _coverageWad) <= _lltvWad, "COVERAGE_LLTV_MISMATCH");
    }

    function _validateRiskConfigWithLiveState(
        uint256 _coverageWad,
        uint256 _lltvWad,
        uint256 _yieldShareWad,
        uint256 _selfLiqBonusWad
    ) internal view {
        _validateStaticRiskConfig(_coverageWad, _lltvWad, _yieldShareWad, _selfLiqBonusWad);
        if (seniorEffectiveNav > 0 || lastSeniorRawNav > 0) {
            uint256 util = TrancheMathLib.computeUtilizationWad(lastSeniorRawNav, juniorEffectiveNav, _coverageWad);
            require(util <= WAD, "LIVE_COVERAGE_BREACHED");
            uint256 ltv = TrancheMathLib.computeLtvWad(seniorEffectiveNav, juniorEffectiveNav);
            require(ltv < _lltvWad, "LIVE_LLTV_BREACHED");
        }
    }

    function _settleTermExpiryIfNeeded(SyncPreview memory p) internal view {
        if (p.newMarketState != MarketState.FIXED_TERM) return;
        uint256 ltv = TrancheMathLib.computeLtvWad(p.newStEffectiveNav, p.newJtEffectiveNav);
        if (p.newFixedTermEnd <= block.timestamp || ltv >= lltvWad || p.newStImpermanentLoss > 0) {
            p.newMarketState = MarketState.PERPETUAL;
            p.newFixedTermEnd = 0;
            p.newJtCoverageImpermanentLoss = 0;
        }
    }

    function _decomposeClaims(
        uint256 stEff,
        uint256 jtEff,
        uint256 stRaw
    ) internal pure returns (uint256 stOnSt, uint256 stOnJt) {
        if (stEff <= stRaw) {
            stOnSt = stEff;
            stOnJt = 0;
        } else {
            stOnSt = stRaw;
            stOnJt = stEff - stRaw;
            if (jtEff == 0 && stOnJt == 0) {
                stOnJt = 0;
            }
        }
    }

    function _computeAttributedDeltas(
        uint256 stRawNav,
        uint256 jtRawNav,
        uint256 stEff,
        uint256 jtEff,
        uint256 stIL,
        uint256 stSupply
    ) internal view returns (int256 deltaSt, int256 deltaJt) {
        int256 deltaStRaw = int256(stRawNav) - int256(lastSeniorRawNav);
        int256 deltaJtRaw = int256(jtRawNav) - int256(lastJuniorRawNav);

        (uint256 stOnSt, uint256 stOnJt) = _decomposeClaims(stEff, jtEff, lastSeniorRawNav);

        int256 deltaStOnSt;
        if (lastSeniorRawNav == 0) {
            deltaStOnSt = (stEff > 0 || stIL > 0 || stSupply > 0) ? deltaStRaw : int256(0);
        } else {
            deltaStOnSt = TrancheMathLib.attributeSignedDelta(deltaStRaw, stOnSt, lastSeniorRawNav);
        }
        int256 deltaJtOnSt = deltaStRaw - deltaStOnSt;

        int256 deltaStOnJt;
        if (lastJuniorRawNav == 0) {
            deltaStOnJt = 0;
        } else {
            deltaStOnJt = TrancheMathLib.attributeSignedDelta(deltaJtRaw, stOnJt, lastJuniorRawNav);
        }
        int256 deltaJtOnJt = deltaJtRaw - deltaStOnJt;

        deltaSt = deltaStOnSt + deltaStOnJt;
        deltaJt = deltaJtOnJt + deltaJtOnSt;
    }

    function _applyJuniorDelta(SyncPreview memory p, int256 deltaJt) internal view {
        if (deltaJt < 0) {
            uint256 loss = uint256(-deltaJt);
            uint256 jtHit = TrancheMathLib.min(loss, p.newJtEffectiveNav);
            p.newJtEffectiveNav -= jtHit;
            p.newJtSelfImpermanentLoss += jtHit;

            uint256 residual = loss - jtHit;
            if (residual > 0) {
                uint256 stHit = TrancheMathLib.min(residual, p.newStEffectiveNav);
                p.newStEffectiveNav -= stHit;
                p.newStImpermanentLoss += stHit;
            }
        } else if (deltaJt > 0) {
            uint256 gain = uint256(deltaJt);
            if (p.newStImpermanentLoss > 0) {
                uint256 stRec = TrancheMathLib.min(gain, p.newStImpermanentLoss);
                p.newStImpermanentLoss -= stRec;
                p.newStEffectiveNav += stRec;
                gain -= stRec;
            }

            if (gain > 0 && p.newJtSelfImpermanentLoss > 0) {
                uint256 selfRec = TrancheMathLib.min(gain, p.newJtSelfImpermanentLoss);
                p.newJtSelfImpermanentLoss -= selfRec;
                p.newJtEffectiveNav += selfRec;
                gain -= selfRec;
            }

            if (gain > 0) {
                p.newJtEffectiveNav += gain;
                p.jtFeeAssets += (gain * juniorFeeWad) / WAD;
            }
        }
    }

    function _applySeniorDelta(SyncPreview memory p, int256 deltaSt, uint256 jtSupply) internal view {
        if (deltaSt < 0) {
            uint256 loss = uint256(-deltaSt);
            uint256 jtCovered = TrancheMathLib.min(loss, p.newJtEffectiveNav);
            p.newJtEffectiveNav -= jtCovered;
            if (jtCovered > 0 && fixedTermDuration > 0) {
                if (p.newMarketState == MarketState.PERPETUAL) {
                    p.newMarketState = MarketState.FIXED_TERM;
                    p.newFixedTermEnd = block.timestamp + fixedTermDuration;
                }
                p.newJtCoverageImpermanentLoss += jtCovered;
            }

            uint256 stLoss = loss - jtCovered;
            if (stLoss > 0) {
                uint256 stHit = TrancheMathLib.min(stLoss, p.newStEffectiveNav);
                p.newStEffectiveNav -= stHit;
                p.newStImpermanentLoss += stHit;
            }
        } else if (deltaSt > 0) {
            uint256 gain = uint256(deltaSt);
            uint256 stRec = TrancheMathLib.min(gain, p.newStImpermanentLoss);
            p.newStImpermanentLoss -= stRec;
            p.newStEffectiveNav += stRec;
            gain -= stRec;

            if (gain > 0 && p.newJtCoverageImpermanentLoss > 0) {
                uint256 jtCovRec = TrancheMathLib.min(gain, p.newJtCoverageImpermanentLoss);
                p.newJtCoverageImpermanentLoss -= jtCovRec;
                p.newJtEffectiveNav += jtCovRec;
                gain -= jtCovRec;

                if (p.newMarketState == MarketState.FIXED_TERM && p.newJtCoverageImpermanentLoss == 0) {
                    p.newMarketState = MarketState.PERPETUAL;
                    p.newFixedTermEnd = 0;
                }
            }

            if (gain > 0) {
                uint256 jtPremium = jtSupply > 0 ? (gain * yieldShareWad) / WAD : 0;
                uint256 stNet = gain - jtPremium;
                p.newStEffectiveNav += stNet;
                p.newJtEffectiveNav += jtPremium;
                p.stFeeAssets += (stNet * seniorFeeWad) / WAD;
                p.jtFeeAssets += (jtPremium * juniorFeeWad) / WAD;
            }
        }
    }
}
