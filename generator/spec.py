from __future__ import annotations

import json
import shutil
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

FOUNDRY_TOML = """[profile.default]
src = "src"
out = "out"
libs = []
solc_version = "0.8.24"
optimizer = true
optimizer_runs = 200

[fuzz]
runs = 128

[invariant]
runs = 64
depth = 25
fail_on_revert = false
"""

TEST_BASE_SOL = """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

interface Vm {
    function warp(uint256) external;
    function roll(uint256) external;
    function deal(address, uint256) external;
    function prank(address) external;
    function startPrank(address) external;
    function stopPrank() external;
    function expectRevert() external;
    function expectRevert(bytes calldata) external;
    function addr(uint256 privateKey) external returns (address);
    function sign(uint256 privateKey, bytes32 digest) external returns (uint8 v, bytes32 r, bytes32 s);
}

abstract contract TestBase {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    address[] private _targetedContracts;

    function targetContract(address newTargetContract) internal {
        _targetedContracts.push(newTargetContract);
    }

    function targetContracts() public view returns (address[] memory) {
        return _targetedContracts;
    }

    function assertEq(uint256 a, uint256 b, string memory err) internal pure {
        require(a == b, err);
    }

    function assertEq(int256 a, int256 b, string memory err) internal pure {
        require(a == b, err);
    }

    function assertEq(address a, address b, string memory err) internal pure {
        require(a == b, err);
    }

    function assertEq(bool a, bool b, string memory err) internal pure {
        require(a == b, err);
    }

    function assertTrue(bool cond, string memory err) internal pure {
        require(cond, err);
    }

    function assertFalse(bool cond, string memory err) internal pure {
        require(!cond, err);
    }

    function assertLe(uint256 a, uint256 b, string memory err) internal pure {
        require(a <= b, err);
    }

    function assertGe(uint256 a, uint256 b, string memory err) internal pure {
        require(a >= b, err);
    }

    function assertLt(uint256 a, uint256 b, string memory err) internal pure {
        require(a < b, err);
    }

    function assertGt(uint256 a, uint256 b, string memory err) internal pure {
        require(a > b, err);
    }
}
"""

MOCK_ERC20_SOL = """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

interface ITransferCallback {
    function onTokenTransfer(address token, address from, address to, uint256 amount) external;
}

contract MockERC20 {
    string public name;
    string public symbol;
    uint8 public immutable decimals;
    uint256 public totalSupply;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    mapping(address => mapping(bytes32 => bool)) public authorizationState;
    mapping(address => bool) public callbackEnabled;

    bytes32 public constant TRANSFER_WITH_AUTH_TYPEHASH =
        keccak256("TransferWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)");
    bytes32 public constant RECEIVE_WITH_AUTH_TYPEHASH =
        keccak256("ReceiveWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)");

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    constructor(string memory _name, string memory _symbol, uint8 _decimals) {
        name = _name;
        symbol = _symbol;
        decimals = _decimals;
    }

    function setCallbackEnabled(address account, bool enabled) external {
        callbackEnabled[account] = enabled;
    }

    function mint(address to, uint256 amount) external {
        require(to != address(0), "ZERO_TO");
        balanceOf[to] += amount;
        totalSupply += amount;
        emit Transfer(address(0), to, amount);
    }

    function burn(address from, uint256 amount) external {
        uint256 bal = balanceOf[from];
        require(bal >= amount, "INSUFFICIENT_BALANCE");
        unchecked {
            balanceOf[from] = bal - amount;
        }
        totalSupply -= amount;
        emit Transfer(from, address(0), amount);
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) {
            require(allowed >= amount, "INSUFFICIENT_ALLOWANCE");
            unchecked {
                allowance[from][msg.sender] = allowed - amount;
            }
        }
        _transfer(from, to, amount);
        return true;
    }

    function domainSeparator() public view returns (bytes32) {
        return keccak256(abi.encode(keccak256("MockERC20Domain(string name,uint256 chainId,address verifyingContract)"), keccak256(bytes(name)), block.chainid, address(this)));
    }

    function transferWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external {
        require(block.timestamp > validAfter, "AUTH_NOT_YET_VALID");
        require(block.timestamp < validBefore, "AUTH_EXPIRED");
        require(!authorizationState[from][nonce], "AUTH_ALREADY_USED");
        bytes32 structHash = keccak256(abi.encode(TRANSFER_WITH_AUTH_TYPEHASH, from, to, value, validAfter, validBefore, nonce));
        bytes32 digest = keccak256(abi.encodePacked("\\x19\\x01", domainSeparator(), structHash));
        address recovered = ecrecover(digest, v, r, s);
        require(recovered != address(0) && recovered == from, "INVALID_SIGNATURE");
        authorizationState[from][nonce] = true;
        _transfer(from, to, value);
    }

    function receiveWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external {
        require(to == msg.sender, "CALLER_MUST_BE_PAYEE");
        require(block.timestamp > validAfter, "AUTH_NOT_YET_VALID");
        require(block.timestamp < validBefore, "AUTH_EXPIRED");
        require(!authorizationState[from][nonce], "AUTH_ALREADY_USED");
        bytes32 structHash = keccak256(abi.encode(RECEIVE_WITH_AUTH_TYPEHASH, from, to, value, validAfter, validBefore, nonce));
        bytes32 digest = keccak256(abi.encodePacked("\\x19\\x01", domainSeparator(), structHash));
        address recovered = ecrecover(digest, v, r, s);
        require(recovered != address(0) && recovered == from, "INVALID_SIGNATURE");
        authorizationState[from][nonce] = true;
        _transfer(from, to, value);
    }

    function _transfer(address from, address to, uint256 amount) internal {
        require(to != address(0), "ZERO_TO");
        uint256 bal = balanceOf[from];
        require(bal >= amount, "INSUFFICIENT_BALANCE");
        unchecked {
            balanceOf[from] = bal - amount;
        }
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
        if (callbackEnabled[to] && to.code.length > 0) {
            ITransferCallback(to).onTokenTransfer(address(this), from, to, amount);
        }
    }
}
"""

MOCK_ORACLE_SOL = """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

interface IPriceFeedSource {
    function price18(address asset) external view returns (uint256);
    function updatedAt(address asset) external view returns (uint256);
    function roundId(address asset) external view returns (uint256);
    function latestFeedData(address asset) external view returns (uint256 price, uint256 ts, uint256 round);
}

contract MockOracle is IPriceFeedSource {
    struct FeedEntry {
        uint256 price;
        uint256 updatedAt;
        uint256 roundId;
    }

    mapping(address => FeedEntry) public feeds;
    mapping(address => mapping(uint256 => FeedEntry)) public historicalFeeds;

    event FeedUpdated(address indexed asset, uint256 price, uint256 updatedAt, uint256 roundId);

    function setPrice(address asset, uint256 price, uint256 ts) external {
        uint256 nextRound = feeds[asset].roundId + 1;
        FeedEntry memory entry = FeedEntry({price: price, updatedAt: ts, roundId: nextRound});
        feeds[asset] = entry;
        historicalFeeds[asset][nextRound] = entry;
        emit FeedUpdated(asset, price, ts, nextRound);
    }

    function setPriceWithRound(address asset, uint256 price, uint256 ts, uint256 round) external {
        FeedEntry memory entry = FeedEntry({price: price, updatedAt: ts, roundId: round});
        feeds[asset] = entry;
        historicalFeeds[asset][round] = entry;
        emit FeedUpdated(asset, price, ts, round);
    }

    function price18(address asset) external view returns (uint256) {
        return feeds[asset].price;
    }

    function updatedAt(address asset) external view returns (uint256) {
        return feeds[asset].updatedAt;
    }

    function roundId(address asset) external view returns (uint256) {
        return feeds[asset].roundId;
    }

    function latestFeedData(address asset) external view returns (uint256 price, uint256 ts, uint256 round) {
        FeedEntry storage entry = feeds[asset];
        return (entry.price, entry.updatedAt, entry.roundId);
    }
}
"""


@dataclass(frozen=True)
class GeneratorVariant:
    task_id: str
    family: str
    title: str
    category: str
    bugs: tuple[str, ...]
    params: dict[str, Any] = field(default_factory=dict)
    subsystems: dict[str, str] = field(default_factory=dict)
    tier: int = 1


@dataclass(frozen=True)
class GeneratedTaskBundle:
    variant: GeneratorVariant
    suite: str
    difficulty: str
    prompt: str
    editable_paths: tuple[str, ...]
    pass_to_pass: tuple[str, ...]
    fail_to_pass: tuple[str, ...]
    required_baseline_failures: tuple[str, ...]
    repo_files: dict[str, str]
    verifier_files: dict[str, str]
    solution_files: dict[str, str]


def count_src_metrics(repo_files: dict[str, str]) -> tuple[int, int]:
    sol_files = [
        (rel, content)
        for rel, content in repo_files.items()
        if rel.startswith("src/") and rel.endswith(".sol")
    ]
    total_loc = sum(len(content.splitlines()) for _, content in sol_files)
    return len(sol_files), total_loc


def write_task_bundle(bundle: GeneratedTaskBundle, suite_dir: Path) -> Path:
    task_dir = suite_dir / bundle.variant.task_id
    if task_dir.exists():
        shutil.rmtree(task_dir)
    task_dir.mkdir(parents=True, exist_ok=True)

    meta = {
        "id": bundle.variant.task_id,
        "suite": bundle.suite,
        "title": bundle.variant.title,
        "difficulty": bundle.difficulty,
        "category": bundle.variant.category,
        "editable_paths": list(bundle.editable_paths),
        "pass_to_pass": list(bundle.pass_to_pass),
        "fail_to_pass": list(bundle.fail_to_pass),
        "prompt": bundle.prompt,
    }
    (task_dir / "task.json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")

    for rel, content in bundle.repo_files.items():
        dst = task_dir / "repo" / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_text(content, encoding="utf-8")

    for rel, content in bundle.verifier_files.items():
        dst = task_dir / "verifier" / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_text(content, encoding="utf-8")

    # Only write solution files that differ from repo_files so gold diffs stay minimal.
    for rel, content in bundle.solution_files.items():
        if bundle.repo_files.get(rel) == content:
            continue
        dst = task_dir / "solution" / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_text(content, encoding="utf-8")

    return task_dir
