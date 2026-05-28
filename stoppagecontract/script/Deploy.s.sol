// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Script.sol";
import "../src/interfaces/IERC20Minimal.sol";
import "../src/market/MarketFactory.sol";
import "../src/liquidity/LiquidityManager.sol";
import "../src/exchange/Exchange.sol";
import "../src/exchange/ExchangeV2.sol";
import "../src/negrisk/NegRiskAdapter.sol";
import "../src/redemption/Redemption.sol";

/**
 * @title Deploy
 * @notice Deployment script for all contracts
 * @dev Run: forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast --verify
 */
contract Deploy is Script {
    // Gnosis CTF address (needs to be deployed first or use existing)
    address public conditionalTokens;

    // USDC address on Monad testnet
    address public usdc;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console.log("Deploying contracts with account:", deployer);
        console.log("Account balance:", deployer.balance);

        vm.startBroadcast(deployerPrivateKey);

        // TODO: Set these addresses for Monad testnet
        // conditionalTokens = 0x...; // Gnosis CTF address
        // usdc = 0x...; // USDC address

        // For now, deploy mock USDC if needed
        if (usdc == address(0)) {
            console.log("Deploying Mock USDC...");
            usdc = address(new MockUSDC());
            console.log("Mock USDC deployed at:", usdc);
        }

        // Deploy Gnosis CTF if not available
        if (conditionalTokens == address(0)) {
            console.log("Deploying Conditional Tokens...");
            conditionalTokens = deployConditionalTokens();
            console.log("Conditional Tokens deployed at:", conditionalTokens);
        }

        // 1. Deploy MarketFactory
        console.log("\n1. Deploying MarketFactory...");
        MarketFactory marketFactory = new MarketFactory(conditionalTokens, usdc);
        console.log("MarketFactory deployed at:", address(marketFactory));

        // 2. Deploy LiquidityManager
        console.log("\n2. Deploying LiquidityManager...");
        LiquidityManager liquidityManager = new LiquidityManager(conditionalTokens, usdc);
        console.log("LiquidityManager deployed at:", address(liquidityManager));

        // 3. Deploy pool Exchange
        console.log("\n3. Deploying pool Exchange...");
        Exchange exchange = new Exchange(conditionalTokens, usdc);
        console.log("Pool Exchange deployed at:", address(exchange));

        // 4. Deploy orderbook ExchangeV2
        console.log("\n4. Deploying orderbook ExchangeV2...");
        ExchangeV2 orderbookExchange = new ExchangeV2(conditionalTokens, usdc);
        console.log("Orderbook ExchangeV2 deployed at:", address(orderbookExchange));

        // 5. Deploy Redemption
        console.log("\n5. Deploying Redemption...");
        Redemption redemption = new Redemption(conditionalTokens, usdc, address(marketFactory));
        console.log("Redemption deployed at:", address(redemption));

        // 6. Deploy NegRiskAdapter
        console.log("\n6. Deploying NegRiskAdapter...");
        NegRiskAdapter negRiskAdapter = new NegRiskAdapter(conditionalTokens, usdc, address(marketFactory));
        console.log("NegRiskAdapter deployed at:", address(negRiskAdapter));

        // 7. Setup: keep pool liquidity on Exchange and point ExchangeV2 at the same market registry.
        console.log("\n7. Setting up contracts...");
        liquidityManager.setExchange(address(exchange));
        console.log("LiquidityManager.exchange set to:", address(exchange));
        liquidityManager.setMarketFactory(address(marketFactory));
        console.log("LiquidityManager.marketFactory set to:", address(marketFactory));
        exchange.setMarketFactory(address(marketFactory));
        console.log("Exchange.marketFactory set to:", address(marketFactory));
        exchange.setLiquidityManager(address(liquidityManager));
        console.log("Exchange.liquidityManager set to:", address(liquidityManager));
        orderbookExchange.setMarketFactory(address(marketFactory));
        console.log("Orderbook ExchangeV2.marketFactory set to:", address(marketFactory));

        // 8. Grant roles
        console.log("\n8. Granting roles...");

        // Grant MARKET_MAKER_ROLE to deployer for liquidity operations
        liquidityManager.grantRole(liquidityManager.MARKET_MAKER_ROLE(), deployer);
        exchange.grantRole(exchange.MARKET_MAKER_ROLE(), deployer);
        exchange.grantRole(exchange.MARKET_MAKER_ROLE(), address(liquidityManager));
        console.log("MARKET_MAKER_ROLE granted to deployer");

        exchange.grantRole(exchange.OPERATOR_ROLE(), deployer);
        console.log("Exchange OPERATOR_ROLE granted to deployer");
        orderbookExchange.grantRole(orderbookExchange.OPERATOR_ROLE(), deployer);
        console.log("Orderbook ExchangeV2 OPERATOR_ROLE granted to deployer");

        // Grant OPERATOR_ROLE to deployer for market creation
        marketFactory.grantRole(marketFactory.OPERATOR_ROLE(), deployer);
        console.log("OPERATOR_ROLE granted to deployer");

        // Grant ORACLE_ROLE to deployer for market resolution
        marketFactory.grantRole(marketFactory.ORACLE_ROLE(), deployer);
        console.log("ORACLE_ROLE granted to deployer");

        negRiskAdapter.grantRole(negRiskAdapter.OPERATOR_ROLE(), deployer);
        negRiskAdapter.grantRole(negRiskAdapter.MARKET_MAKER_ROLE(), deployer);
        console.log("NegRiskAdapter OPERATOR_ROLE and MARKET_MAKER_ROLE granted to deployer");

        vm.stopBroadcast();

        // Print deployment summary
        console.log("\n========================================");
        console.log("DEPLOYMENT SUMMARY");
        console.log("========================================");
        console.log("Network: Monad Testnet");
        console.log("Deployer:", deployer);
        console.log("\nCore Contracts:");
        console.log("- ConditionalTokens:", conditionalTokens);
        console.log("- USDC:", usdc);
        console.log("- MarketFactory:", address(marketFactory));
        console.log("- LiquidityManager:", address(liquidityManager));
        console.log("- Pool Exchange:", address(exchange));
        console.log("- Orderbook ExchangeV2:", address(orderbookExchange));
        console.log("- Redemption:", address(redemption));
        console.log("- NegRiskAdapter:", address(negRiskAdapter));
        console.log("\nSave these addresses for backend integration!");
        console.log("========================================\n");

        // Write addresses to file for backend
        string memory addresses = string(
            abi.encodePacked(
                "{\n",
                '  "network": "monad-testnet",\n',
                '  "conditionalTokens": "',
                vm.toString(conditionalTokens),
                '",\n',
                '  "usdc": "',
                vm.toString(usdc),
                '",\n',
                '  "marketFactory": "',
                vm.toString(address(marketFactory)),
                '",\n',
                '  "liquidityManager": "',
                vm.toString(address(liquidityManager)),
                '",\n',
                '  "exchange": "',
                vm.toString(address(exchange)),
                '",\n',
                '  "poolExchange": "',
                vm.toString(address(exchange)),
                '",\n',
                '  "orderbookExchange": "',
                vm.toString(address(orderbookExchange)),
                '",\n',
                '  "redemption": "',
                vm.toString(address(redemption)),
                '",\n',
                '  "negRiskAdapter": "',
                vm.toString(address(negRiskAdapter)),
                '"\n',
                "}\n"
            )
        );

        vm.writeFile("deployments/monad-testnet.json", addresses);
        console.log("Addresses saved to: deployments/monad-testnet.json");
    }

    function deployConditionalTokens() internal returns (address) {
        return address(new MockConditionalTokens(address(usdc)));
    }
}

// Mock USDC for testing
contract MockUSDC {
    string public name = "USD Coin";
    string public symbol = "USDC";
    uint8 public decimals = 6;
    uint256 public totalSupply;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
        totalSupply += amount;
        emit Transfer(address(0), to, amount);
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        emit Transfer(msg.sender, to, amount);
        return true;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        allowance[from][msg.sender] -= amount;
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
        return true;
    }
}

contract MockConditionalTokens {
    MockUSDC internal immutable collateralTokenContract;

    mapping(bytes32 => uint256) public preparedOutcomeSlotCounts;
    mapping(bytes32 => uint256) public payoutLengths;
    mapping(bytes32 => mapping(uint256 => uint256)) public reportedPayouts;
    mapping(uint256 => mapping(address => uint256)) public balances;
    mapping(address => mapping(address => bool)) public approvals;

    constructor(address collateralToken) {
        collateralTokenContract = MockUSDC(collateralToken);
    }

    function prepareCondition(address oracle, bytes32 questionId, uint256 outcomeSlotCount) external {
        preparedOutcomeSlotCounts[getConditionId(oracle, questionId, outcomeSlotCount)] = outcomeSlotCount;
    }

    function reportPayouts(bytes32 questionId, uint256[] calldata payouts) external {
        bytes32 conditionId = getConditionId(msg.sender, questionId, payouts.length);
        payoutLengths[conditionId] = payouts.length;

        for (uint256 i = 0; i < payouts.length; i++) {
            reportedPayouts[conditionId][i] = payouts[i];
        }
    }

    function splitPosition(
        IERC20Minimal collateralToken,
        bytes32,
        bytes32 conditionId,
        uint256[] calldata partition,
        uint256 amount
    ) external {
        require(address(collateralToken) == address(collateralTokenContract), "bad collateral");
        require(collateralTokenContract.transferFrom(msg.sender, address(this), amount), "collateral transfer failed");

        for (uint256 i = 0; i < partition.length; i++) {
            uint256 tokenId = getPositionId(collateralToken, getCollectionId(bytes32(0), conditionId, partition[i]));
            balances[tokenId][msg.sender] += amount;
        }
    }

    function mergePositions(
        IERC20Minimal collateralToken,
        bytes32,
        bytes32 conditionId,
        uint256[] calldata partition,
        uint256 amount
    ) external {
        require(address(collateralToken) == address(collateralTokenContract), "bad collateral");

        for (uint256 i = 0; i < partition.length; i++) {
            uint256 tokenId = getPositionId(collateralToken, getCollectionId(bytes32(0), conditionId, partition[i]));
            balances[tokenId][msg.sender] -= amount;
        }

        require(collateralTokenContract.transfer(msg.sender, amount), "collateral payout failed");
    }

    function redeemPositions(IERC20Minimal collateralToken, bytes32, bytes32 conditionId, uint256[] calldata indexSets)
        external
    {
        require(address(collateralToken) == address(collateralTokenContract), "bad collateral");

        uint256 payoutAmount = 0;
        for (uint256 i = 0; i < indexSets.length; i++) {
            uint256 outcomeIndex = _indexSetToOutcomeIndex(indexSets[i]);
            uint256 tokenId = getPositionId(collateralToken, getCollectionId(bytes32(0), conditionId, indexSets[i]));
            uint256 balance = balances[tokenId][msg.sender];
            if (balance == 0) {
                continue;
            }

            balances[tokenId][msg.sender] = 0;
            payoutAmount += balance * reportedPayouts[conditionId][outcomeIndex];
        }

        if (payoutAmount > 0) {
            require(collateralTokenContract.transfer(msg.sender, payoutAmount), "redeem payout failed");
        }
    }

    function safeTransferFrom(address from, address to, uint256 id, uint256 amount, bytes calldata) external {
        require(from == msg.sender || approvals[from][msg.sender], "not approved");
        balances[id][from] -= amount;
        balances[id][to] += amount;
    }

    function setApprovalForAll(address operator, bool approved) external {
        approvals[msg.sender][operator] = approved;
    }

    function balanceOf(address account, uint256 id) external view returns (uint256) {
        return balances[id][account];
    }

    function getConditionId(address oracle, bytes32 questionId, uint256 outcomeSlotCount)
        public
        pure
        returns (bytes32)
    {
        return keccak256(abi.encodePacked(oracle, questionId, outcomeSlotCount));
    }

    function getCollectionId(bytes32 parentCollectionId, bytes32 conditionId, uint256 indexSet)
        public
        pure
        returns (bytes32)
    {
        return keccak256(abi.encode(parentCollectionId, conditionId, indexSet));
    }

    function getPositionId(IERC20Minimal collateralToken, bytes32 collectionId) public pure returns (uint256) {
        return uint256(keccak256(abi.encode(address(collateralToken), collectionId)));
    }

    function mintForTest(address to, uint256 id, uint256 amount) external {
        balances[id][to] += amount;
    }

    function _indexSetToOutcomeIndex(uint256 indexSet) internal pure returns (uint256 outcomeIndex) {
        require(indexSet != 0 && (indexSet & (indexSet - 1)) == 0, "invalid index set");

        while (indexSet > 1) {
            indexSet >>= 1;
            outcomeIndex += 1;
        }
    }
}
