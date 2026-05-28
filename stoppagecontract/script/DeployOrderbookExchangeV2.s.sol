// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Script.sol";
import "forge-std/StdJson.sol";
import "../src/exchange/ExchangeV2.sol";

contract DeployOrderbookExchangeV2 is Script {
    using stdJson for string;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        string memory path = "deployments/monad-testnet.json";
        string memory json = vm.readFile(path);

        address conditionalTokens = json.readAddress(".conditionalTokens");
        address usdc = json.readAddress(".usdc");
        address marketFactory = json.readAddress(".marketFactory");
        address liquidityManager = json.readAddress(".liquidityManager");
        address exchange = json.readAddress(".exchange");
        address redemption = json.readAddress(".redemption");
        address negRiskAdapter = json.readAddress(".negRiskAdapter");

        console.log("Deploying orderbook ExchangeV2 with account:", deployer);
        console.log("Existing pool Exchange:", exchange);
        console.log("Existing MarketFactory:", marketFactory);

        vm.startBroadcast(deployerPrivateKey);

        ExchangeV2 orderbookExchange = new ExchangeV2(conditionalTokens, usdc);
        orderbookExchange.setMarketFactory(marketFactory);
        orderbookExchange.grantRole(orderbookExchange.OPERATOR_ROLE(), deployer);

        vm.stopBroadcast();

        console.log("Orderbook ExchangeV2 deployed at:", address(orderbookExchange));
        console.log("Orderbook ExchangeV2.marketFactory set to:", marketFactory);
        console.log("Orderbook ExchangeV2 OPERATOR_ROLE granted to:", deployer);
        console.log("LiquidityManager.exchange remains on pool Exchange:", exchange);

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
                vm.toString(marketFactory),
                '",\n',
                '  "liquidityManager": "',
                vm.toString(liquidityManager),
                '",\n',
                '  "exchange": "',
                vm.toString(exchange),
                '",\n',
                '  "poolExchange": "',
                vm.toString(exchange),
                '",\n',
                '  "orderbookExchange": "',
                vm.toString(address(orderbookExchange)),
                '",\n',
                '  "redemption": "',
                vm.toString(redemption),
                '",\n',
                '  "negRiskAdapter": "',
                vm.toString(negRiskAdapter),
                '"\n',
                "}\n"
            )
        );

        vm.writeFile(path, addresses);
        console.log("Addresses saved to:", path);
    }
}
