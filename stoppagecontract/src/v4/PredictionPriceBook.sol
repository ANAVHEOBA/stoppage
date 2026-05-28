// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../access/AccessControl.sol";
import "../guards/SecurityGuards.sol";

contract PredictionPriceBook is AccessControl, SecurityGuards {
    uint256 public constant DISPLAY_SPREAD_THRESHOLD_BPS = 1000;

    enum PriceSource {
        None,
        Midpoint,
        LastTrade
    }

    struct QuoteState {
        uint256 bestBid;
        uint256 bestAsk;
        uint256 midpoint;
        uint256 spreadBps;
        uint256 lastTradePrice;
        uint256 quoteUpdatedAt;
        uint256 lastTradeAt;
        int24 lastPoolTick;
        uint160 lastPoolSqrtPriceX96;
        uint128 lastPoolLiquidity;
        uint256 lastTradeOutcomeAmount;
        uint256 lastTradeQuoteAmount;
    }

    mapping(bytes32 => mapping(uint256 => QuoteState)) private _quotes;
    mapping(address => bool) public orderbookUpdaters;
    mapping(address => bool) public hookUpdaters;

    event OrderbookUpdaterSet(address indexed updater, bool allowed);
    event HookUpdaterSet(address indexed updater, bool allowed);
    event OrderbookQuoteUpdated(
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        uint256 bestBid,
        uint256 bestAsk,
        uint256 midpoint,
        uint256 spreadBps
    );
    event OrderbookTradeRecorded(
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        uint256 tradePriceBps
    );
    event HookTradeRecorded(
        address indexed hook,
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        uint256 tradePriceBps,
        int24 poolTick,
        uint160 sqrtPriceX96,
        uint128 poolLiquidity,
        uint256 outcomeAmount,
        uint256 quoteAmount
    );

    modifier onlyOrderbookUpdater() {
        require(
            orderbookUpdaters[msg.sender] || hasRole(OPERATOR_ROLE, msg.sender) || hasRole(ADMIN_ROLE, msg.sender),
            "PredictionPriceBook: not orderbook updater"
        );
        _;
    }

    modifier onlyHookUpdater() {
        require(
            hookUpdaters[msg.sender] || hasRole(ADMIN_ROLE, msg.sender),
            "PredictionPriceBook: not hook updater"
        );
        _;
    }

    function setOrderbookUpdater(address updater, bool allowed) external onlyAdmin nonZeroAddress(updater) {
        orderbookUpdaters[updater] = allowed;
        emit OrderbookUpdaterSet(updater, allowed);
    }

    function setHookUpdater(address updater, bool allowed) external onlyAdmin nonZeroAddress(updater) {
        hookUpdaters[updater] = allowed;
        emit HookUpdaterSet(updater, allowed);
    }

    function recordOrderbookQuote(bytes32 conditionId, uint256 outcomeIndex, uint256 bestBid, uint256 bestAsk)
        external
        onlyOrderbookUpdater
    {
        require(bestBid <= 10_000, "PredictionPriceBook: bid too high");
        require(bestAsk <= 10_000, "PredictionPriceBook: ask too high");

        if (bestBid > 0 && bestAsk > 0) {
            require(bestBid <= bestAsk, "PredictionPriceBook: crossed book");
        }

        QuoteState storage quote = _quotes[conditionId][outcomeIndex];
        quote.bestBid = bestBid;
        quote.bestAsk = bestAsk;
        quote.quoteUpdatedAt = block.timestamp;

        if (bestBid > 0 && bestAsk > 0) {
            quote.midpoint = (bestBid + bestAsk) / 2;
            quote.spreadBps = bestAsk - bestBid;
        } else {
            quote.midpoint = 0;
            quote.spreadBps = 0;
        }

        emit OrderbookQuoteUpdated(
            conditionId,
            outcomeIndex,
            quote.bestBid,
            quote.bestAsk,
            quote.midpoint,
            quote.spreadBps
        );
    }

    function recordOrderbookTrade(bytes32 conditionId, uint256 outcomeIndex, uint256 tradePriceBps)
        external
        onlyOrderbookUpdater
    {
        QuoteState storage quote = _quotes[conditionId][outcomeIndex];
        _recordTrade(quote, tradePriceBps);

        emit OrderbookTradeRecorded(conditionId, outcomeIndex, tradePriceBps);
    }

    function recordHookTrade(
        bytes32 conditionId,
        uint256 outcomeIndex,
        uint256 tradePriceBps,
        int24 poolTick,
        uint160 sqrtPriceX96,
        uint128 poolLiquidity,
        uint256 outcomeAmount,
        uint256 quoteAmount
    ) external onlyHookUpdater {
        QuoteState storage quote = _quotes[conditionId][outcomeIndex];
        _recordTrade(quote, tradePriceBps);

        quote.lastPoolTick = poolTick;
        quote.lastPoolSqrtPriceX96 = sqrtPriceX96;
        quote.lastPoolLiquidity = poolLiquidity;
        quote.lastTradeOutcomeAmount = outcomeAmount;
        quote.lastTradeQuoteAmount = quoteAmount;

        emit HookTradeRecorded(
            msg.sender,
            conditionId,
            outcomeIndex,
            tradePriceBps,
            poolTick,
            sqrtPriceX96,
            poolLiquidity,
            outcomeAmount,
            quoteAmount
        );
    }

    function getDisplayPrice(bytes32 conditionId, uint256 outcomeIndex)
        external
        view
        returns (uint256 price, PriceSource source)
    {
        QuoteState storage quote = _quotes[conditionId][outcomeIndex];

        if (quote.bestBid > 0 && quote.bestAsk > 0 && quote.spreadBps <= DISPLAY_SPREAD_THRESHOLD_BPS) {
            return (quote.midpoint, PriceSource.Midpoint);
        }

        if (quote.lastTradePrice > 0) {
            return (quote.lastTradePrice, PriceSource.LastTrade);
        }

        if (quote.midpoint > 0) {
            return (quote.midpoint, PriceSource.Midpoint);
        }

        return (0, PriceSource.None);
    }

    function getQuoteState(bytes32 conditionId, uint256 outcomeIndex) external view returns (QuoteState memory quote) {
        return _quotes[conditionId][outcomeIndex];
    }

    function _recordTrade(QuoteState storage quote, uint256 tradePriceBps) internal {
        require(tradePriceBps > 0 && tradePriceBps <= 10_000, "PredictionPriceBook: invalid trade price");

        quote.lastTradePrice = tradePriceBps;
        quote.lastTradeAt = block.timestamp;
    }
}
