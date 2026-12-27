// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

interface IPriceFeed {
    function decimals() external view returns (uint8);
    function latestRoundData()
        external
        view
        returns (
            uint80 roundId,
            int256 answer,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        );
}

/// @title MockPriceFeed
/// @notice Deterministic Chainlink-compatible oracle feed for offline credit protocol testing.
contract MockPriceFeed is IPriceFeed {
    uint8 private immutable _decimals;
    int256 private _answer;
    uint256 private _updatedAt;
    uint80 private _roundId;

    constructor(uint8 decimals_, int256 initialAnswer, uint256 initialUpdatedAt) {
        _decimals = decimals_;
        _answer = initialAnswer;
        _updatedAt = initialUpdatedAt;
        _roundId = 1;
    }

    function setPrice(int256 newAnswer, uint256 newUpdatedAt) external {
        _answer = newAnswer;
        _updatedAt = newUpdatedAt;
        _roundId += 1;
    }

    function decimals() external view returns (uint8) {
        return _decimals;
    }

    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return (_roundId, _answer, _updatedAt, _updatedAt, _roundId);
    }
}

/// @title CreditOracleRegistry
/// @notice Multi-mode collateral oracle registry supporting live Chainlink feeds and governed static prices.
contract CreditOracleRegistry {
    struct PriceConfig {
        address feed;
        uint256 maxStaleness;
        uint256 staticPrice;
        uint8 staticDecimals;
        bool useStatic;
    }

    uint256 public constant MAX_SUPPORTED_DECIMALS = 18;

    address public immutable admin;
    mapping(address => PriceConfig) public configs;

    event FeedConfigured(address indexed token, address indexed feed, uint256 maxStaleness);
    event StaticPriceConfigured(address indexed token, uint256 price, uint8 decimals);
    event PriceConfigCleared(address indexed token);

    modifier onlyAdmin() {
        require(msg.sender == admin, "ONLY_ADMIN");
        _;
    }

    constructor() {
        admin = msg.sender;
    }

    function setFeed(address token, address feed, uint256 maxStaleness) external onlyAdmin {
        require(token != address(0) && feed != address(0), "ZERO_ADDR");
        require(maxStaleness > 0, "ZERO_STALENESS");
        require(IPriceFeed(feed).decimals() <= MAX_SUPPORTED_DECIMALS, "FEED_DECIMALS_TOO_HIGH");

        PriceConfig storage cfg = configs[token];
        cfg.feed = feed;
        cfg.maxStaleness = maxStaleness;
        cfg.staticPrice = 0;
        cfg.staticDecimals = 0;
        cfg.useStatic = false;
        emit FeedConfigured(token, feed, maxStaleness);
    }

    function setStaticPrice(address token, uint256 price, uint8 priceDecimals) external onlyAdmin {
        require(token != address(0), "ZERO_TOKEN");
        require(price > 0, "ZERO_STATIC_PRICE");
        require(priceDecimals <= MAX_SUPPORTED_DECIMALS, "STATIC_DECIMALS_TOO_HIGH");

        PriceConfig storage cfg = configs[token];
        cfg.feed = address(0);
        cfg.maxStaleness = 0;
        cfg.staticPrice = price;
        cfg.staticDecimals = priceDecimals;
        cfg.useStatic = true;
        emit StaticPriceConfigured(token, price, priceDecimals);
    }

    function clearPriceConfig(address token) external onlyAdmin {
        require(token != address(0), "ZERO_TOKEN");
        delete configs[token];
        emit PriceConfigCleared(token);
    }

    function getPrice18(address token) public view returns (uint256) {
        PriceConfig memory cfg = configs[token];
        if (cfg.useStatic) {
            require(cfg.staticPrice > 0, "INVALID_STATIC_PRICE");
            require(cfg.staticDecimals <= MAX_SUPPORTED_DECIMALS, "STATIC_DECIMALS_TOO_HIGH");
            return cfg.staticPrice * (10 ** (18 - cfg.staticDecimals));
        }

        require(cfg.feed != address(0), "ORACLE_NOT_CONFIGURED");
        IPriceFeed feed = IPriceFeed(cfg.feed);
        (, int256 answer,, uint256 updatedAt,) = feed.latestRoundData();
        require(answer > 0, "INVALID_FEED_PRICE");
        require(updatedAt > 0 && updatedAt <= block.timestamp, "INVALID_FEED_TIMESTAMP");
        require(block.timestamp - updatedAt <= cfg.maxStaleness, "STALE_FEED_PRICE");

        uint8 dec = feed.decimals();
        require(dec <= MAX_SUPPORTED_DECIMALS, "FEED_DECIMALS_TOO_HIGH");
        return uint256(answer) * (10 ** (18 - dec));
    }

    function isPriceable(address token) external view returns (bool) {
        PriceConfig memory cfg = configs[token];
        if (cfg.useStatic) {
            return cfg.staticPrice > 0 && cfg.staticDecimals <= MAX_SUPPORTED_DECIMALS;
        }
        if (cfg.feed == address(0) || cfg.maxStaleness == 0) {
            return false;
        }
        IPriceFeed feed = IPriceFeed(cfg.feed);
        if (feed.decimals() > MAX_SUPPORTED_DECIMALS) {
            return false;
        }
        (, int256 answer,, uint256 updatedAt,) = feed.latestRoundData();
        if (answer <= 0 || updatedAt == 0 || updatedAt > block.timestamp) {
            return false;
        }
        return block.timestamp - updatedAt <= cfg.maxStaleness;
    }
}
