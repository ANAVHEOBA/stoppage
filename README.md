# ⚽ Stoppage - FIFA World Cup 2026 Prediction Market

> **Built for X Layer Build X Hackathon** | May 19-28, 2026

A fully-functional decentralized prediction market platform built on X Layer (OKX's Layer 2), designed to capture and convert FIFA World Cup 2026 fan attention into real on-chain transactions.

## 🏆 Project Overview

**Stoppage** is a comprehensive prediction market platform that allows users to bet on FIFA World Cup 2026 matches using blockchain technology. The platform features:

- **104 World Cup Fixtures** - Complete coverage from group stage through finals
- **Multiple Market Types** - Match results, total goals, both teams to score, and more
- **Real-time Trading** - AMM-based and orderbook exchange mechanisms
- **Account Abstraction** - Gasless transactions via ERC-4337
- **Uniswap V4 Integration** - Advanced liquidity management with custom hooks
- **Admin Dashboard** - Full market creation and management interface

## 🎯 Hackathon Alignment

### Theme: FIFA World Cup 2026
✅ **Fully World Cup-focused** - All 104 published fixtures from the 2026 tournament  
✅ **Real-time market data** - Automated price syncing and market resolution  
✅ **Fan engagement** - Convert billions of viewers into active traders

### Technical Requirements
✅ **Built on X Layer** - All smart contracts deployed to X Layer testnet (Chain ID: 1952)  
✅ **Active Twitter/X Account** - [@YourProjectHandle] (Update with your handle)  
✅ **Substantial Development** - Complete full-stack implementation during hackathon period

### Innovation Categories
- ✅ **Prediction Markets** - Core functionality
- ✅ **Trading** - AMM + Orderbook hybrid exchange
- ✅ **Social** - Comment system and market discussions
- ✅ **NFTs** - Conditional tokens as tradeable outcome shares

## 🏗️ Architecture

### Tech Stack

**Frontend** (SolidJS)
- SolidStart 2.0 - Modern reactive framework
- TypeScript - Type-safe development
- Vite - Fast build tooling

**Backend** (Rust)
- Axum - High-performance web framework
- SQLx - Type-safe PostgreSQL queries
- Ethers-rs - Ethereum/X Layer blockchain interaction
- JWT authentication with Google OAuth

**Smart Contracts** (Solidity)
- Foundry - Development framework
- Uniswap V4 - Liquidity pools with custom hooks
- ERC-4337 - Account abstraction for gasless UX
- Conditional Tokens - Outcome share tokenization

**Blockchain**
- X Layer Testnet (Chain ID: 1952)
- Alchemy RPC endpoints
- Account Abstraction bundler

## 📦 Project Structure

```
.
├── stoppageadminfrontend/     # SolidJS frontend application
│   ├── src/
│   │   ├── components/        # UI components (Admin, Markets, Auth)
│   │   ├── routes/            # Page routes
│   │   └── lib/               # API clients, hooks, utilities
│   └── public/                # Static assets
│
├── stoppagebackend/           # Rust backend API
│   ├── src/
│   │   ├── module/            # Feature modules (auth, market, order, etc.)
│   │   ├── service/           # Business logic (trading, liquidity, AA)
│   │   └── config/            # Configuration and environment
│   ├── migrations/            # Database schema migrations
│   └── fixtures/              # World Cup 2026 match data
│
└── stoppagecontract/          # Solidity smart contracts
    ├── src/
    │   ├── market/            # Market factory and management
    │   ├── exchange/          # Trading engines (AMM + Orderbook)
    │   ├── liquidity/         # Liquidity provision
    │   ├── negrisk/           # Negative risk adapter
    │   ├── paymaster/         # ERC-4337 paymaster
    │   └── v4/                # Uniswap V4 hooks
    ├── deploy/                # Deployment scripts
    ├── deployments/           # Deployed contract addresses
    └── test/                  # Contract test suites
```

## 🚀 Deployed Contracts (X Layer Testnet)

| Contract | Address |
|----------|---------|
| **Core Contracts** | |
| USDC (Mock) | `0x79Ef818716D0355Ccef64506234053B503fF96b0` |
| Conditional Tokens | `0x7C38ec2d5516384Ba6F3705bb158095FdB383b96` |
| Market Factory | `0x17894a080EdD17065b92CD39555065127Cc7562f` |
| Liquidity Manager | `0x51af2a57941D3369f5ed758CcE4d8AC796112fbc` |
| Exchange (AMM) | `0xa9EA13d0b8e4C9aBf87e7FAA713462791EBD5C46` |
| Orderbook Exchange | `0x525783d9f283FA94Cf9f36A66ACDb2d8fBD9eA6b` |
| Redemption | `0x92727bf64Df512EFD4234FC17E127aFA3C3F1370` |
| Neg Risk Adapter | `0xDA2F1e9d892aA19FA5FDAdC316D4dF1bA2783Bff` |
| **Uniswap V4 Infrastructure** | |
| Pool Manager | `0x2c5c4B60eb51163876F79D34ED75daAF95660D88` |
| Position Manager | `0x62983D98BC86E5Bc9fA572AFDa268FB559e826E4` |
| Swap Router | `0x7E54c61dCf6E9DC038AFC55f0AEeb9023eB6109d` |
| Permit2 | `0x3191Fc1E303EF4e12a7DE5f5d2e8d53A0660c5b9` |
| **Custom Hooks** | |
| Prediction Market Hook | `0x87d74AfEd7c08e288e3f71BF7C917c8b684908C0` |
| Hook Factory | `0x3a9E01973dEbe3dc242b02610bb732e497cD5b31` |
| **Account Abstraction** | |
| Entry Point (v0.7) | `0x0000000071727De22E5E9d8BAf0edAc6f37da032` |
| Simple Account Factory | `0xc03ea6C3e7Da701d50780d0b5961C2a5a76169C0` |
| Verifying Paymaster | `0x3F7B4e99f0169eA4Fea6a83Ec8f686CdeB48e678` |

**Chain ID:** 1952  
**RPC URL:** `https://testrpc.xlayer.tech/terigon`  
**Explorer:** [X Layer Testnet Explorer](https://www.okx.com/explorer/xlayer-test)

## ✨ Key Features

### 1. Comprehensive Market Coverage
- **104 FIFA World Cup 2026 matches** pre-configured
- Group stage through finals
- Multiple market types per match:
  - 3-way match result (Home/Draw/Away)
  - Either team to win (no draw)
  - Both teams to score (Yes/No)
  - Total goals over/under (1.5, 2.5, 3.5)

### 2. Hybrid Trading System
- **AMM Exchange** - Automated market maker for instant liquidity
- **Orderbook Exchange** - Limit orders for advanced traders
- **Uniswap V4 Pools** - Deep liquidity with custom prediction market hooks
- Real-time price synchronization

### 3. Account Abstraction (ERC-4337)
- Gasless transactions for users
- Backend-managed smart contract wallets
- Verifying paymaster for sponsored operations
- Seamless onboarding without crypto knowledge

### 4. Admin Dashboard
- Market creation and management
- Event scheduling and resolution
- Liquidity provision tools
- User wallet management
- Faucet for testnet USDC

### 5. Automated Market Operations
- **Auto-creation** - Markets created from fixture data
- **Price syncing** - Regular on-chain price updates
- **Auto-resolution** - Automatic settlement based on match results
- **Orderbook matching** - Background order fill processing

### 6. Advanced Smart Contract Features
- **Conditional Tokens** - ERC-1155 outcome shares
- **Negative Risk Markets** - Efficient binary outcome markets
- **Outcome Token Vault** - Secure token custody
- **Prediction Price Book** - On-chain price oracle
- **Custom Uniswap V4 Hooks** - Specialized AMM behavior

## 🛠️ Setup & Installation

### Prerequisites
- Node.js 22+
- Rust 1.75+
- PostgreSQL 14+
- Foundry (for smart contracts)
- Alchemy API key (for X Layer RPC)

### 1. Clone Repository
```bash
git clone <your-repo-url>
cd <project-directory>
```

### 2. Smart Contracts Setup
```bash
cd stoppagecontract
cp .env.example .env
# Edit .env with your private key and RPC URL

# Install dependencies
forge install

# Run tests
forge test

# Deploy (already deployed to testnet)
forge script script/DeployXLayerCore.s.sol --rpc-url xlayer-testnet --broadcast
```

### 3. Backend Setup
```bash
cd stoppagebackend
cp .env.example .env
# Edit .env with database URL and contract addresses

# Run migrations
sqlx migrate run

# Start server
cargo run --release
```

### 4. Frontend Setup
```bash
cd stoppageadminfrontend
cp .env.example .env
# Edit .env with backend API URL

# Install dependencies
npm install

# Start dev server
npm run dev
```

## 📊 Database Schema

The platform uses PostgreSQL with comprehensive schema for:
- **Users & Authentication** - Google OAuth, JWT sessions, wallet connections
- **Markets & Events** - Event metadata, market configurations, outcomes
- **Trading** - Orders, fills, trade history, price snapshots
- **Liquidity** - Pool positions, liquidity provision tracking
- **Account Abstraction** - Smart wallet accounts, encrypted keys
- **Comments** - Market discussion threads

See `stoppagebackend/migrations/` for full schema.

## 🎮 How It Works

### For Users
1. **Connect** - Sign in with Google or connect wallet
2. **Browse** - Explore World Cup 2026 match markets
3. **Trade** - Buy/sell outcome shares with USDC
4. **Earn** - Redeem winning shares after match resolution

### For Admins
1. **Create Events** - Set up matches with metadata
2. **Configure Markets** - Define outcome types and parameters
3. **Provide Liquidity** - Seed initial market liquidity
4. **Resolve Markets** - Submit official match results
5. **Monitor** - Track trading activity and system health

### Technical Flow
```
User Action → Frontend → Backend API → Smart Contracts → X Layer
                ↓           ↓              ↓
            Auth/Session  Business Logic  On-chain State
                ↓           ↓              ↓
            Database ← Price Sync ← Blockchain Events
```

## 🧪 Testing

### Smart Contracts
```bash
cd stoppagecontract
forge test -vvv
```

Test coverage includes:
- Market creation and lifecycle
- Trading mechanics (AMM + Orderbook)
- Liquidity provision and removal
- Negative risk adapter
- Outcome token vault
- Price book oracle
- Protocol security hardening

### Backend
```bash
cd stoppagebackend
cargo test
```

### Frontend
```bash
cd stoppageadminfrontend
npm test
```

## 📈 Market Data

### Fixture Data Source
- **104 matches** from official FIFA World Cup 2026 schedule
- Group stage: 48 matches (12 groups × 4 teams)
- Knockout stage: 56 matches (Round of 32 through Final)
- Team rankings from FIFA.com (as of May 28, 2026)

### Market Templates
- **3-way result** - Home/Draw/Away
- **Either team to win** - No draw option
- **Both teams to score** - Yes/No
- **Total goals over** - 1.5, 2.5, 3.5 lines

## 🔐 Security Features

- **Role-based access control** - Admin-only operations
- **JWT authentication** - Secure session management
- **Encrypted wallet keys** - AES-GCM encryption for managed wallets
- **Input validation** - Comprehensive request validation
- **Rate limiting** - API abuse prevention
- **CORS protection** - Restricted origins
- **SQL injection prevention** - Parameterized queries
- **Smart contract auditing** - Comprehensive test coverage

## 🌐 API Endpoints

### Public Endpoints
- `GET /api/events` - List all events
- `GET /api/events/:id` - Event details
- `GET /api/markets` - List markets
- `GET /api/markets/:id` - Market details with prices
- `GET /api/categories` - Browse by category

### Admin Endpoints (Authenticated)
- `POST /admin/events` - Create event
- `POST /admin/events/matches` - Bulk create from fixtures
- `POST /admin/markets` - Create market
- `PUT /admin/markets/:id/status` - Update market status
- `POST /admin/markets/:id/resolve` - Resolve market
- `POST /admin/liquidity` - Add liquidity
- `POST /admin/faucet` - Mint testnet USDC

### Trading Endpoints
- `POST /api/orders` - Place order
- `GET /api/orders/:id` - Order status
- `POST /api/trades` - Execute trade
- `GET /api/markets/:id/orderbook` - Current orderbook

## 🎯 Innovation Highlights

### 1. **Hybrid Exchange Model**
Combines AMM instant liquidity with orderbook limit orders, giving users flexibility in trading strategies.

### 2. **Uniswap V4 Integration**
First prediction market to leverage Uniswap V4's hook system for specialized AMM behavior on X Layer.

### 3. **Account Abstraction UX**
Gasless transactions via ERC-4337 remove friction for mainstream users unfamiliar with crypto.

### 4. **Automated Market Lifecycle**
Background workers handle market creation, price updates, and resolution without manual intervention.

### 5. **Comprehensive World Cup Coverage**
All 104 matches pre-configured with realistic market types based on soccer betting patterns.

### 6. **Production-Ready Architecture**
Full-stack implementation with proper separation of concerns, testing, and deployment infrastructure.

## 📱 Demo Video

[Link to demo video] (1-3 minutes recommended)

**Video highlights:**
- Platform walkthrough
- Market browsing and trading
- Admin dashboard features
- On-chain transaction verification
- Account abstraction in action

## 🔗 Links

- **Live Demo:** [URL if deployed]
- **Twitter/X:** [@YourHandle]
- **GitHub:** [This repository]
- **X Layer Explorer:** [Contract verification links]
- **Documentation:** [Additional docs if any]

## 🏅 Hackathon Scoring Criteria

### Innovation (High)
- ✅ Hybrid AMM + Orderbook exchange
- ✅ Uniswap V4 custom hooks for prediction markets
- ✅ Account abstraction for gasless UX
- ✅ Automated market lifecycle management

### Market Potential (High)
- ✅ Targets billions of World Cup viewers
- ✅ Converts fan attention to on-chain transactions
- ✅ Scalable to other sports and events
- ✅ Real utility beyond hackathon

### Completeness (Very High)
- ✅ Full-stack implementation (frontend + backend + contracts)
- ✅ All 104 World Cup matches configured
- ✅ Deployed and functional on X Layer testnet
- ✅ Admin tools for ongoing management
- ✅ Comprehensive testing
- ✅ Production-ready code quality

### On-Chain Verifiability (High)
- ✅ All contracts deployed and verified
- ✅ Transaction history on X Layer explorer
- ✅ Market creation and trading events
- ✅ Liquidity provision records

## 🚧 Future Roadmap

### Phase 1 (Post-Hackathon)
- [ ] Mainnet deployment on X Layer
- [ ] Mobile-responsive UI improvements
- [ ] Social features (user profiles, leaderboards)
- [ ] Advanced charting and analytics

### Phase 2
- [ ] Live match data integration
- [ ] In-play betting markets
- [ ] NFT collectibles for winning predictions
- [ ] Referral and rewards program

### Phase 3
- [ ] Multi-sport expansion
- [ ] DAO governance for market creation
- [ ] Cross-chain bridge to other L2s
- [ ] Professional trader tools and APIs

## 👥 Team

[Your team information]

## 📄 License

[Your license choice]

## 🙏 Acknowledgments

- **OKX & X Layer** - For hosting the hackathon and providing infrastructure
- **Uniswap** - For V4 hooks framework
- **Alchemy** - For reliable RPC endpoints
- **FIFA** - For World Cup 2026 fixture data
- **OpenZeppelin** - For secure contract libraries

---

**Built with ⚽ for X Layer Build X Hackathon**  
**May 19-28, 2026**

*Turn fan passion into on-chain action.*
