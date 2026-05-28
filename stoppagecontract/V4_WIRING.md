## V4 Wiring

This repo now supports an additive v4 path without replacing the existing prediction exchange.

### Root-side bridge

- `src/v4/OutcomeTokenVault.sol`
  - wraps ERC-1155 conditional outcome tokens into ERC-20 tokens
  - one wrapper token per `conditionId + outcomeIndex`
- `src/v4/PredictionPriceBook.sol`
  - stores best bid / best ask from your backend matcher
  - stores last trade from the v4 hook
  - exposes `getDisplayPrice()`
  - midpoint is used when spread is `<= 1000` bps, otherwise last trade is used

### Hook-side bridge

- `hooks-v4/src/PredictionMarketHook.sol`
  - blocks swaps and new liquidity when the linked market is inactive
  - records swap-driven trade observations into `PredictionPriceBook`
  - binds a Uniswap v4 pool to `conditionId + outcomeIndex`

### Intended architecture

1. Create the prediction market in `MarketFactory`.
2. Create outcome wrappers in `OutcomeTokenVault`.
3. Deploy a v4 pool for `USDC <-> wrapped outcome token`.
4. Deploy `PredictionMarketHook`.
5. Register the hook as an updater in `PredictionPriceBook`.
6. Register the v4 pool in `PredictionMarketHook`.
7. Keep using `ExchangeV2` plus your backend matcher for signed-order settlement.
8. Push best bid / ask from the matcher into `PredictionPriceBook`.
9. Let the hook push trade-driven last-trade prices into `PredictionPriceBook`.
10. Read `getDisplayPrice()` in the frontend.

### What this means

- Existing pool mode still works.
- Existing signed-order settlement still works.
- The market view no longer has to depend on `setPrice()`.
- You now have a clean path to:
  - orderbook midpoint from backend quotes
  - last trade from v4 swaps
  - market lifecycle enforcement at the hook layer

### Current limitation

The `hooks-v4` workspace still contains the template's old test and script helpers, and those expect a fuller `v4-periphery` checkout than what is currently in `lib/uniswap-hooks/lib/v4-periphery`.

What is already verified:

- Root repo tests pass for:
  - `PredictionPriceBook`
  - `OutcomeTokenVault`
- The hook contract itself builds with:
  - `forge build src/PredictionMarketHook.sol`
