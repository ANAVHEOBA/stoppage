// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Script.sol";
import "../src/v4/PredictionPriceBook.sol";

contract DeployPredictionPriceBook is Script {
    function run() external returns (PredictionPriceBook priceBook) {
        uint256 deployerPrivateKey = vm.envUint("OPERATOR_PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        address[] memory admins = vm.envAddress("ADMIN_WALLET_ADDRESSES", ",");
        string memory networkName = vm.envOr("DEPLOYMENT_NETWORK_NAME", string("xlayer-testnet"));
        string memory deploymentStem = vm.envOr("DEPLOYMENT_FILE_STEM", string("xlayer-testnet"));
        string memory outputPath = string.concat("deployments/", deploymentStem, "-price-book.json");

        vm.startBroadcast(deployerPrivateKey);

        priceBook = new PredictionPriceBook();

        for (uint256 i = 0; i < admins.length; i++) {
            priceBook.setOrderbookUpdater(admins[i], true);
        }

        vm.stopBroadcast();

        console.log("PredictionPriceBook deployed at:", address(priceBook));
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
                '  "predictionPriceBook": "',
                vm.toString(address(priceBook)),
                '"\n',
                "}\n"
            )
        );

        vm.writeFile(outputPath, json);
    }
}
