// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {StakingAccessControl} from "../src/StakingAccessControl.sol";
import {RewardDistributor} from "../src/RewardDistributor.sol";
import {StakingVault} from "../src/StakingVault.sol";
import {StakingRouter} from "../src/StakingRouter.sol";

interface VmLikeStake {
    function prank(address) external;
    function warp(uint256) external;
}

contract StakingEscrowHandler {
    MockERC20 public immutable stakeTok;
    MockERC20 public immutable rewardTok;
    StakingVault public immutable vault;
    RewardDistributor public immutable distributor;
    StakingRouter public immutable router;
    address public immutable admin;
    address public immutable treasury;
    address[3] public actors;
    uint256 public immutable unit;

    uint256 public ghostTotalFunded;
    uint256 public ghostTotalClaimed;
    bool public transferCreatedPhantomRewards;

    constructor(
        MockERC20 _stakeTok,
        MockERC20 _rewardTok,
        StakingVault _vault,
        RewardDistributor _distributor,
        StakingRouter _router,
        address _treasury,
        address[3] memory _actors,
        uint256 _unit
    ) {
        stakeTok = _stakeTok;
        rewardTok = _rewardTok;
        vault = _vault;
        distributor = _distributor;
        router = _router;
        admin = msg.sender;
        treasury = _treasury;
        actors = _actors;
        unit = _unit;
    }

    function _vm() internal pure returns (VmLikeStake) {
        return VmLikeStake(address(uint160(uint256(keccak256("hevm cheat code")))));
    }

    function actStake(uint8 idxRaw, uint96 amtRaw, bool viaRouter) external {
        address u = actors[idxRaw % 3];
        uint256 amt = (uint256(amtRaw) % (10_000 * unit)) + unit;
        if (stakeTok.balanceOf(u) < amt) return;
        _vm().prank(u);
        if (viaRouter) {
            try router.stakeViaRouter(amt) {} catch {}
        } else {
            try vault.stake(amt) {} catch {}
        }
    }

    function actTransferStake(uint8 fromRaw, uint8 toRaw, uint96 amtRaw) external {
        address from = actors[fromRaw % 3];
        address to = actors[toRaw % 3];
        if (from == to) return;
        uint256 bal = vault.stakedOf(from);
        if (bal == 0) return;
        uint256 amt = (uint256(amtRaw) % bal) + 1;
        uint256 sumBefore = vault.earned(from) + vault.earned(to);
        _vm().prank(from);
        try vault.transferStake(to, amt) {
            uint256 sumAfter = vault.earned(from) + vault.earned(to);
            if (sumAfter > sumBefore + 2) {
                transferCreatedPhantomRewards = true;
            }
        } catch {}
    }

    function actFundEpoch(uint96 amtRaw) external {
        uint256 amt = (uint256(amtRaw) % (14_000 * unit)) + (1_400 * unit);
        rewardTok.mint(admin, amt);
        _vm().prank(admin);
        try distributor.fundEpoch(amt) {
            ghostTotalFunded += amt;
        } catch {}
    }

    function actWarp(uint32 dtRaw) external {
        uint256 dt = (uint256(dtRaw) % 5 days) + 1 hours;
        _vm().warp(block.timestamp + dt);
    }

    function actClaim(uint8 idxRaw, bool viaRouter) external {
        address u = actors[idxRaw % 3];
        _vm().prank(u);
        if (viaRouter) {
            try router.claimViaRouter() returns (uint256 c) {
                ghostTotalClaimed += c;
            } catch {}
        } else {
            try vault.claimReward() returns (uint256 c) {
                ghostTotalClaimed += c;
            } catch {}
        }
    }

    function actSweepExcess() external {
        rewardTok.mint(address(vault), 10 * unit);
        _vm().prank(admin);
        try vault.sweepExcessRewards(treasury) {} catch {}
    }
}

contract StakingEscrowInvariantTest is TestBase {
    MockERC20 internal stakeTok;
    MockERC20 internal rewardTok;
    StakingAccessControl internal access;
    StakingVault internal vault;
    RewardDistributor internal distributor;
    StakingRouter internal router;
    StakingEscrowHandler internal handler;

    address[3] internal actors;
    address internal treasury = address(0x3099);
    uint256 internal constant UNIT = 10 ** 18;
    uint256 internal constant DURATION = 10 days;

    function setUp() public {
        vm.warp(50 days);
        actors[0] = address(0x3001);
        actors[1] = address(0x3002);
        actors[2] = address(0x3003);

        stakeTok = new MockERC20("Stake Token", "STK", 18);
        rewardTok = new MockERC20("Reward Token", "RWD", 18);
        access = new StakingAccessControl();
        vault = new StakingVault(address(stakeTok), address(rewardTok), address(access), DURATION);
        distributor = new RewardDistributor(address(rewardTok), address(vault));
        router = new StakingRouter(address(vault));

        access.setDistributor(address(distributor), true);
        vault.setRouter(address(router));
        rewardTok.approve(address(distributor), type(uint256).max);

        for (uint256 i = 0; i < 3; i++) {
            stakeTok.mint(actors[i], 200_000 * UNIT);
            vm.startPrank(actors[i]);
            stakeTok.approve(address(vault), type(uint256).max);
            stakeTok.approve(address(router), type(uint256).max);
            vm.stopPrank();
        }

        vm.prank(actors[0]);
        vault.stake(10_000 * UNIT);

        handler = new StakingEscrowHandler(
            stakeTok, rewardTok, vault, distributor, router, treasury, actors, UNIT
        );
        targetContract(address(handler));
    }

    function invariant_rewardSolvencyAndNoPhantomClaims() public view {
        assertGe(
            stakeTok.balanceOf(address(vault)),
            vault.totalStaked(),
            "vault staking balance below totalStaked"
        );
        assertGe(
            rewardTok.balanceOf(address(vault)),
            vault.committedRewards(),
            "vault reward balance below committedRewards"
        );
        assertEq(vault.stakedOf(address(router)), 0, "router trapped user stake");
        assertLe(
            handler.ghostTotalClaimed(),
            handler.ghostTotalFunded(),
            "total claimed rewards exceeded total funded"
        );
        assertFalse(
            handler.transferCreatedPhantomRewards(),
            "transferStake minted phantom retroactive rewards"
        );
    }
}
