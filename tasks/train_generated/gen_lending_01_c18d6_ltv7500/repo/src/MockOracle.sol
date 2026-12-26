// SPDX-License-Identifier: MIT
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
