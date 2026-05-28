// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {PredictionPriceBook} from "../src/v4/PredictionPriceBook.sol";

contract PredictionPriceBookTest is Test {
    PredictionPriceBook internal priceBook;

    bytes32 internal constant CONDITION_ID = keccak256("world-cup-final");
    uint256 internal constant OUTCOME_INDEX = 0;

    address internal constant ORDERBOOK_UPDATER = address(0xB0B);
    address internal constant HOOK_UPDATER = address(0xCAFE);

    function setUp() public {
        priceBook = new PredictionPriceBook();
        priceBook.setOrderbookUpdater(ORDERBOOK_UPDATER, true);
        priceBook.setHookUpdater(HOOK_UPDATER, true);
    }

    function testDisplayPriceUsesMidpointWhenSpreadIsTight() public {
        vm.prank(ORDERBOOK_UPDATER);
        priceBook.recordOrderbookQuote(CONDITION_ID, OUTCOME_INDEX, 4_900, 5_100);

        (uint256 price, PredictionPriceBook.PriceSource source) = priceBook.getDisplayPrice(CONDITION_ID, OUTCOME_INDEX);

        assertEq(price, 5_000);
        assertEq(uint256(source), uint256(PredictionPriceBook.PriceSource.Midpoint));
    }

    function testDisplayPriceFallsBackToLastTradeWhenSpreadIsWide() public {
        vm.prank(ORDERBOOK_UPDATER);
        priceBook.recordOrderbookQuote(CONDITION_ID, OUTCOME_INDEX, 4_000, 5_600);

        vm.prank(HOOK_UPDATER);
        priceBook.recordHookTrade(CONDITION_ID, OUTCOME_INDEX, 5_250, 120, 123, 456, 100e6, 52_500_000);

        (uint256 price, PredictionPriceBook.PriceSource source) = priceBook.getDisplayPrice(CONDITION_ID, OUTCOME_INDEX);
        PredictionPriceBook.QuoteState memory quote = priceBook.getQuoteState(CONDITION_ID, OUTCOME_INDEX);

        assertEq(price, 5_250);
        assertEq(uint256(source), uint256(PredictionPriceBook.PriceSource.LastTrade));
        assertEq(quote.lastTradePrice, 5_250);
        assertEq(quote.lastTradeQuoteAmount, 52_500_000);
    }
}
