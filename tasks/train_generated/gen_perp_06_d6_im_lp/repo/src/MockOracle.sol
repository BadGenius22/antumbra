// SPDX-License-Identifier: MIT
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
