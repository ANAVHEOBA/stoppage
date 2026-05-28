// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IPredictionPriceBook {
    function recordHookTrade(
        bytes32 conditionId,
        uint256 outcomeIndex,
        uint256 tradePriceBps,
        int24 poolTick,
        uint160 sqrtPriceX96,
        uint128 poolLiquidity,
        uint256 outcomeAmount,
        uint256 quoteAmount
    ) external;
}
