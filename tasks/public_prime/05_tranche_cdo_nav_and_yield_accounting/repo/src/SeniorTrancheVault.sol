// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TrancheComplianceRegistry} from "./TrancheComplianceRegistry.sol";

/// @title SeniorTrancheVault
/// @notice ERC20 share token representing Senior Tranche ownership with kernel-gated mint/burn and compliance checks.
contract SeniorTrancheVault {
    string public name;
    string public symbol;
    uint8 public constant decimals = 18;

    address public immutable kernel;
    TrancheComplianceRegistry public immutable compliance;

    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 amount);
    event Approval(address indexed owner, address indexed spender, uint256 amount);

    modifier onlyKernel() {
        require(msg.sender == kernel, "ONLY_KERNEL");
        _;
    }

    constructor(
        string memory _name,
        string memory _symbol,
        address _kernel,
        address _compliance
    ) {
        require(_kernel != address(0) && _compliance != address(0), "ZERO_ADDR");
        name = _name;
        symbol = _symbol;
        kernel = _kernel;
        compliance = TrancheComplianceRegistry(_compliance);
    }

    function mint(address to, uint256 shares) external onlyKernel {
        require(to != address(0), "ZERO_TO");
        compliance.checkAccount(to);
        totalSupply += shares;
        balanceOf[to] += shares;
        emit Transfer(address(0), to, shares);
    }

    function burn(address from, uint256 shares) external onlyKernel {
        compliance.checkAccount(from);
        require(balanceOf[from] >= shares, "INSUFFICIENT_SHARES");
        balanceOf[from] -= shares;
        totalSupply -= shares;
        emit Transfer(from, address(0), shares);
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        return _transfer(msg.sender, to, amount);
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) {
            require(allowed >= amount, "ALLOWANCE");
            allowance[from][msg.sender] = allowed - amount;
        }
        return _transfer(from, to, amount);
    }

    function _transfer(address from, address to, uint256 amount) internal returns (bool) {
        require(to != address(0), "ZERO_TO");
        compliance.checkTransfer(from, to);
        require(balanceOf[from] >= amount, "INSUFFICIENT_SHARES");
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
        return true;
    }
}
