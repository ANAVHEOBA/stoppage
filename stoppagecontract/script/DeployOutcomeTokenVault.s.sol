// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Script.sol";
import "../src/v4/OutcomeTokenVault.sol";

contract DeployOutcomeTokenVault is Script {
    function run() external returns (OutcomeTokenVault vault) {
        uint256 deployerPrivateKey = vm.envUint("OPERATOR_PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        address[] memory admins = vm.envAddress("ADMIN_WALLET_ADDRESSES", ",");
        string memory networkName = vm.envOr("DEPLOYMENT_NETWORK_NAME", string("xlayer-testnet"));
        string memory deploymentStem = vm.envOr("DEPLOYMENT_FILE_STEM", string("xlayer-testnet"));
        string memory outputPath = string.concat("deployments/", deploymentStem, "-outcome-token-vault.json");

        address conditionalTokens = vm.envAddress("CONDITIONAL_TOKENS");
        address collateralToken = vm.envAddress("COLLATERAL_TOKEN");
        address marketFactory = vm.envAddress("MARKET_FACTORY");

        vm.startBroadcast(deployerPrivateKey);

        vault = new OutcomeTokenVault(conditionalTokens, collateralToken, marketFactory);
        vault.grantRole(vault.OPERATOR_ROLE(), deployer);

        for (uint256 i = 0; i < admins.length; i++) {
            vault.grantRole(vault.OPERATOR_ROLE(), admins[i]);
        }

        vm.stopBroadcast();

        console.log("OutcomeTokenVault deployed at:", address(vault));
        console.log("Deployer:", deployer);

        string memory json = string(
            abi.encodePacked(
                "{\n",
                '  "network": "',
                networkName,
                '",\n',
                '  "deployer": "',
                vm.toString(deployer),
                '",\n',
                '  "conditionalTokens": "',
                vm.toString(conditionalTokens),
                '",\n',
                '  "collateralToken": "',
                vm.toString(collateralToken),
                '",\n',
                '  "marketFactory": "',
                vm.toString(marketFactory),
                '",\n',
                '  "outcomeTokenVault": "',
                vm.toString(address(vault)),
                '"\n',
                "}\n"
            )
        );

        vm.writeFile(outputPath, json);
    }
}
