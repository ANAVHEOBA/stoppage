// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Script.sol";
import "forge-std/StdJson.sol";
import "../src/exchange/Exchange.sol";
import "../src/negrisk/NegRiskAdapter.sol";

contract DeployNegRiskAdapter is Script {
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

        console.log("Upgrading Monad testnet deployment with account:", deployer);
        console.log("Existing MarketFactory:", marketFactory);
        console.log("Existing Exchange:", exchange);

        vm.startBroadcast(deployerPrivateKey);

        NegRiskAdapter negRiskAdapter = new NegRiskAdapter(
            conditionalTokens,
            usdc,
            marketFactory
        );

        negRiskAdapter.grantRole(negRiskAdapter.OPERATOR_ROLE(), deployer);
        negRiskAdapter.grantRole(negRiskAdapter.MARKET_MAKER_ROLE(), deployer);
        Exchange(exchange).grantRole(Exchange(exchange).OPERATOR_ROLE(), deployer);

        vm.stopBroadcast();

        console.log("NegRiskAdapter deployed at:", address(negRiskAdapter));
        console.log("NegRiskAdapter OPERATOR_ROLE granted to:", deployer);
        console.log("NegRiskAdapter MARKET_MAKER_ROLE granted to:", deployer);
        console.log("Exchange OPERATOR_ROLE granted to:", deployer);

        string memory addresses = string(
            abi.encodePacked(
                '{\n',
                '  "network": "monad-testnet",\n',
                '  "conditionalTokens": "', vm.toString(conditionalTokens), '",\n',
                '  "usdc": "', vm.toString(usdc), '",\n',
                '  "marketFactory": "', vm.toString(marketFactory), '",\n',
                '  "liquidityManager": "', vm.toString(liquidityManager), '",\n',
                '  "exchange": "', vm.toString(exchange), '",\n',
                '  "redemption": "', vm.toString(redemption), '",\n',
                '  "negRiskAdapter": "', vm.toString(address(negRiskAdapter)), '"\n',
                '}\n'
            )
        );

        vm.writeFile(path, addresses);
        console.log("Addresses saved to:", path);
    }
}
