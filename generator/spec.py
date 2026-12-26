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
    function prank(address) external;
    function startPrank(address) external;
    function stopPrank() external;
    function expectRevert() external;
    function expectRevert(bytes calldata) external;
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
}
"""

MOCK_ERC20_SOL = """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

contract MockERC20 {
    string public name;
    string public symbol;
    uint8 public immutable decimals;
    uint256 public totalSupply;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    constructor(string memory _name, string memory _symbol, uint8 _decimals) {
        name = _name;
        symbol = _symbol;
        decimals = _decimals;
    }

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
        totalSupply += amount;
    }

    function burn(address from, uint256 amount) external {
        uint256 bal = balanceOf[from];
        require(bal >= amount, "INSUFFICIENT_BALANCE");
        unchecked {
            balanceOf[from] = bal - amount;
        }
        totalSupply -= amount;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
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

    function _transfer(address from, address to, uint256 amount) internal {
        uint256 bal = balanceOf[from];
        require(bal >= amount, "INSUFFICIENT_BALANCE");
        unchecked {
            balanceOf[from] = bal - amount;
        }
        balanceOf[to] += amount;
    }
}
"""

MOCK_ORACLE_SOL = """// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

interface IPriceOracle {
    function price18(address asset) external view returns (uint256);
    function updatedAt(address asset) external view returns (uint256);
}

contract MockOracle is IPriceOracle {
    mapping(address => uint256) public prices;
    mapping(address => uint256) public timestamps;

    function setPrice(address asset, uint256 price, uint256 ts) external {
        prices[asset] = price;
        timestamps[asset] = ts;
    }

    function price18(address asset) external view returns (uint256) {
        return prices[asset];
    }

    function updatedAt(address asset) external view returns (uint256) {
        return timestamps[asset];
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
