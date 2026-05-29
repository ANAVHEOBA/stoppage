# Stoppage

**A World Cup-native prediction market on X Layer that feels like a Web2 consumer app, but settles on-chain.**

Stoppage is built for the **OKX X Layer Build X Hackathon** around the **FIFA World Cup 2026** theme. The core bet is simple:

> billions of fans understand football, but most of them do **not** want to manage wallets, gas, bridges, or complex crypto flows.

Stoppage turns that friction into product advantage. Users can sign in, get a managed smart account, trade sports markets, and interact with on-chain liquidity on X Layer with a much lower onboarding burden than a typical crypto-first product.

## Live Links

- **Live demo:** [stoppagefrontend.vercel.app](https://stoppagefrontend.vercel.app)
- **X / Twitter:** [@stoppagex](https://x.com/stoppagex)
- **Repository:** [ANAVHEOBA/stoppage](https://github.com/ANAVHEOBA/stoppage)

## Why This Project Stands Out

This is not just "a prediction market for football."

This is a **consumer-grade sports trading app** with:

- **World Cup-specific market structure**
  One match card contains multiple markets like `Home / Draw / Away`, `Either Team to Win`, `Both Teams to Score`, and `Over 1.5 / 2.5 / 3.5 Goals`.
- **Web2-style onboarding**
  Users can authenticate and interact without needing to arrive as advanced wallet users.
- **Gasless UX via account abstraction**
  The app uses **ERC-4337 smart accounts** and paymaster infrastructure so users do not need to manually handle gas for the core experience.
- **Real on-chain settlement on X Layer**
  The easy UX is not fake custody theater. Market creation, liquidity, pricing, and trading are wired into deployed contracts on **X Layer testnet**.
- **Operational tooling, not just a trader UI**
  There is a dedicated admin product for event creation, market generation, pricing, image updates, liquidity bootstrap, and batch sports operations.

The product thesis is:

> **make prediction markets feel mainstream enough for football fans, while keeping the market engine on-chain.**

That is the strongest reason this project fits the hackathon well.

## The Key Angle For Judges

Many World Cup-themed crypto apps can look interesting but still fail the real user funnel.

Stoppage attacks the hard part:

- how to get a normal sports user into an on-chain market
- how to remove wallet/gas friction
- how to package many relevant markets under a single match event
- how to operate a large sports calendar quickly enough to matter during a real tournament

In one sentence:

**Stoppage gives X Layer a Polymarket-style sports surface with better mainstream onboarding and admin tooling designed for tournament-scale market operations.**

## What Is Built

### 1. Public trading product

- event discovery and market browsing
- market detail pages
- buy / sell flows
- liquidity, quote, orderbook, and recent trade views
- authenticated positions and portfolio views
- comment threads and related market views

### 2. Admin operations product

- create match events with structured sports metadata
- generate catalog-driven child markets in one request
- update matchup status, scores, and team imagery
- publish event shells and child markets
- set prices and bootstrap liquidity
- batch-operate markets across a sports event

### 3. Rust backend

- public market APIs
- authenticated user APIs
- admin APIs
- pricing and liquidity services
- trading services
- portfolio and order history
- account abstraction integration
- image upload flow for sports matchup assets

### 4. Solidity contract system

- market factory
- AMM exchange
- orderbook exchange
- liquidity manager
- redemption flow
- negative-risk adapter
- outcome token vault
- prediction price book
- ERC-4337 smart account and paymaster support
- Uniswap v4-oriented wiring for advanced market infra

## Why The UX Matters

This is the most important product point in the repo.

Most football fans do not want to:

- install a wallet before understanding the product
- bridge funds before seeing a market
- learn gas mechanics before placing a trade
- think about signatures, approvals, and chain UX on first use

Stoppage reduces that friction with:

- **Google / wallet auth paths**
- **managed smart accounts**
- **sponsored transaction flow**
- **consumer-style sports market cards**

That means the product is not only "deployed on X Layer." It is designed to **convert attention into actual on-chain interactions**.

For this hackathon, that is a major strategic advantage.

## World Cup Focus

Stoppage is built specifically around the **2026 FIFA World Cup** format.

- match-event architecture is sports-specific
- market templates are sports-specific
- admin tooling is sports-specific
- imagery and matchup metadata are sports-specific
- the tournament fixture data model covers the full **104-match** World Cup structure

For testnet operations and demo flow, the platform prioritizes **group-stage match creation and market loading**, while supporting the full tournament schedule structure.

## Hybrid Market Design

The project supports a stronger market design than a flat yes/no prediction app:

- **AMM-style liquidity** for immediate participation
- **orderbook settlement paths** for more advanced price discovery
- **sports event bundles** so one fixture can host many related markets
- **negative-risk infrastructure** for grouped event logic

This matters because sports users do not think in isolated binary prompts. They think in **match cards** and **market menus**.

## On-Chain Footprint On X Layer

Contracts are deployed on **X Layer testnet (Chain ID 1952)**.

Deployment manifest:

- [`stoppagecontract/deployments/xlayer-testnet-full.json`](./stoppagecontract/deployments/xlayer-testnet-full.json)

Important deployed components include:

- `MarketFactory`
- `LiquidityManager`
- `Exchange`
- `OrderbookExchange`
- `Redemption`
- `NegRiskAdapter`
- `PredictionPriceBook`
- `OutcomeTokenVault`
- `PredictionMarketHook`
- `SimpleAccountFactory`
- `VerifyingPaymaster`

That deployment file provides the exact contract addresses used by the system.

## Repository Structure

```text
.
├── stoppagefrontend/        Public trading frontend
├── stoppageadminfrontend/   Admin operations frontend
├── stoppagebackend/         Rust API, trading, liquidity, auth, portfolio, admin services
└── stoppagecontract/        Solidity contracts, tests, deploy scripts, deployment manifests
```

### Public frontend

The public app includes:

- market browsing
- event pages
- market detail views
- orderbook / trade / liquidity panels
- authenticated portfolio views

### Admin frontend

The admin app includes:

- sports match bundle creation
- market template selection
- image upload and matchup updates
- price setting
- market and event liquidity bootstrap
- resolution and operations workflows

### Backend

The backend exposes:

- public browsing routes
- authenticated trading and portfolio routes
- admin sports event and market routes
- liquidity and order services
- account abstraction support

Relevant code entry points:

- [`stoppagebackend/src/module/market/route.rs`](./stoppagebackend/src/module/market/route.rs)
- [`stoppagebackend/src/module/order/route.rs`](./stoppagebackend/src/module/order/route.rs)
- [`stoppagebackend/src/module/admin/route.rs`](./stoppagebackend/src/module/admin/route.rs)

### Contracts

Relevant contract and deployment references:

- [`stoppagecontract/src/market/MarketFactory.sol`](./stoppagecontract/src/market/MarketFactory.sol)
- [`stoppagecontract/src/exchange/ExchangeV2.sol`](./stoppagecontract/src/exchange/ExchangeV2.sol)
- [`stoppagecontract/src/liquidity/LiquidityManager.sol`](./stoppagecontract/src/liquidity/LiquidityManager.sol)
- [`stoppagecontract/src/negrisk/NegRiskAdapter.sol`](./stoppagecontract/src/negrisk/NegRiskAdapter.sol)
- [`stoppagecontract/src/v4/PredictionPriceBook.sol`](./stoppagecontract/src/v4/PredictionPriceBook.sol)
- [`stoppagecontract/src/v4/OutcomeTokenVault.sol`](./stoppagecontract/src/v4/OutcomeTokenVault.sol)
- [`stoppagecontract/V4_WIRING.md`](./stoppagecontract/V4_WIRING.md)

## What Judges Can Verify Quickly

### Product completeness

- public frontend repo exists
- admin frontend repo exists
- backend repo exists
- contract repo exists

### X Layer deployment

- deployed contract addresses are committed in the repo
- X Layer chain ID and infra are wired in the deployment manifest

### Sports-specific product depth

- sports event bundles exist
- matchup metadata exists
- fixed market templates exist
- liquidity bootstrap flows exist
- portfolio and trading flows exist

### Consumer onboarding thesis

- account abstraction and paymaster infra exist in contracts
- backend integrates wallet/account logic
- product flow is built to reduce wallet/gas friction

## Hackathon Alignment

### Innovation

Stoppage is differentiated not because "prediction markets" are new, but because it combines:

- sports-native event bundling
- hybrid exchange structure
- gasless onboarding
- account abstraction
- admin operations for tournament-scale market creation

### Potential market value

The project is directly aligned with the World Cup attention cycle:

- people already understand the market types
- sports markets are naturally event-driven
- football viewership is global
- removing wallet friction makes on-chain trading more reachable

### Completion

This is a multi-repo build with:

- contracts deployed on X Layer testnet
- backend services wired
- public frontend implemented
- admin frontend implemented
- sports event operations implemented

### Demo bonus

The submission includes:

- a live public demo: [stoppagefrontend.vercel.app](https://stoppagefrontend.vercel.app)
- a demo video shared from the project X account
- an active X/Twitter account: [@stoppagex](https://x.com/stoppagex)

## Important Notes

- This repo is optimized for **hackathon demonstration and testnet verification**.
- The strongest current product proof is the **end-to-end World Cup sports market workflow**, not a generic framework claim.
- The README intentionally avoids claiming a fully polished mainnet consumer launch. The value here is a working, testnet-verifiable system with strong product direction and substantial implementation depth.

## Bottom Line

If the hackathon is looking for projects that can turn World Cup attention into **real X Layer transactions**, Stoppage makes a strong case because it solves both sides of the problem:

- **market infrastructure**
- **mainstream user onboarding**

That combination is the heart of the project:

**Web2-feeling UX on top of real on-chain sports markets on X Layer.**

## Submission Shortlinks

- **Demo:** [https://stoppagefrontend.vercel.app](https://stoppagefrontend.vercel.app)
- **X account:** [https://x.com/stoppagex](https://x.com/stoppagex)
- **Contracts deployment manifest:** [stoppagecontract/deployments/xlayer-testnet-full.json](./stoppagecontract/deployments/xlayer-testnet-full.json)
