// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./MockERC20.sol";

contract SwapVenueMock {
    // Exchange rate in WAD: outputAmount = (inputAmount * rateWad) / 1e18
    mapping(address => mapping(address => uint256)) public rateWad;

    event RateConfigured(address indexed tokenIn, address indexed tokenOut, uint256 rateWad);
    event Swapped(address indexed sender, address indexed tokenIn, address indexed tokenOut, uint256 amtIn, uint256 amtOut, address recipient);

    function setRate(address tokenIn, address tokenOut, uint256 rate) external {
        rateWad[tokenIn][tokenOut] = rate;
        emit RateConfigured(tokenIn, tokenOut, rate);
    }

    function swapExactIn(
        address tokenIn,
        address tokenOut,
        uint256 amountIn,
        address recipient
    ) external returns (uint256 amountOut) {
        uint256 r = rateWad[tokenIn][tokenOut];
        require(r > 0 && amountIn > 0, "INVALID_SWAP");
        amountOut = (amountIn * r) / 1e18;
        require(MockERC20(tokenIn).transferFrom(msg.sender, address(this), amountIn), "IN_PULL_FAIL");
        require(MockERC20(tokenOut).transfer(recipient, amountOut), "OUT_SEND_FAIL");
        emit Swapped(msg.sender, tokenIn, tokenOut, amountIn, amountOut, recipient);
    }
}
