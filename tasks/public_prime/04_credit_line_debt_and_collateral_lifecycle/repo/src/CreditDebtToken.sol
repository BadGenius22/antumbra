// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title CreditDebtToken
/// @notice Protocol stablecoin minted and burned by authorized credit markets under per-market minter ceilings.
contract CreditDebtToken {
    string public name;
    string public symbol;
    uint8 public constant decimals = 18;

    address public immutable admin;
    uint256 public totalSupply;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    mapping(address => bool) public isMinter;
    mapping(address => bool) public isBurner;
    mapping(address => uint256) public minterCeiling;
    mapping(address => uint256) public marketMinted;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    event MarketConfigUpdated(address indexed market, bool minter, bool burner, uint256 ceiling);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    constructor(string memory _name, string memory _symbol) {
        name = _name;
        symbol = _symbol;
        admin = msg.sender;
    }

    function configureMarket(address market, bool minter, bool burner, uint256 ceiling) external onlyAdmin {
        require(market != address(0), "ZERO_MARKET");
        isMinter[market] = minter;
        isBurner[market] = burner;
        minterCeiling[market] = ceiling;
        emit MarketConfigUpdated(market, minter, burner, ceiling);
    }

    function setMinterCeiling(address market, uint256 ceiling) external onlyAdmin {
        require(market != address(0), "ZERO_MARKET");
        minterCeiling[market] = ceiling;
        emit MarketConfigUpdated(market, isMinter[market], isBurner[market], ceiling);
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
            require(allowed >= amount, "INSUFFICIENT_ALLOWANCE");
            allowance[from][msg.sender] = allowed - amount;
        }
        return _transfer(from, to, amount);
    }

    function mint(address to, uint256 amount) external {
        require(isMinter[msg.sender], "ONLY_MINTER");
        require(to != address(0), "ZERO_TO");
        if (amount == 0) {
            return;
        }
        uint256 nextMinted = marketMinted[msg.sender] + amount;
        require(nextMinted <= minterCeiling[msg.sender], "MINTER_CEILING_EXCEEDED");
        marketMinted[msg.sender] = nextMinted;

        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    function burnFrom(address from, uint256 amount) external {
        require(isBurner[msg.sender], "ONLY_BURNER");
        if (amount == 0) {
            return;
        }
        require(marketMinted[msg.sender] >= amount, "BURN_EXCEEDS_MARKET_MINTED");
        if (from != msg.sender) {
            uint256 allowed = allowance[from][msg.sender];
            if (allowed != type(uint256).max) {
                require(allowed >= amount, "INSUFFICIENT_ALLOWANCE");
                allowance[from][msg.sender] = allowed - amount;
            }
        }
        require(balanceOf[from] >= amount, "INSUFFICIENT_BALANCE");

        marketMinted[msg.sender] -= amount;
        balanceOf[from] -= amount;
        totalSupply -= amount;
        emit Transfer(from, address(0), amount);
    }

    function availableMintHeadroom(address market) external view returns (uint256) {
        uint256 cap = minterCeiling[market];
        uint256 minted = marketMinted[market];
        return cap > minted ? cap - minted : 0;
    }

    function _transfer(address from, address to, uint256 amount) internal returns (bool) {
        require(to != address(0), "ZERO_TO");
        require(balanceOf[from] >= amount, "INSUFFICIENT_BALANCE");
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
        return true;
    }
}
