// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {IPredictionMarketRegistry} from "../src/interfaces/IPredictionMarketRegistry.sol";
import {IPredictionPriceBook} from "../src/interfaces/IPredictionPriceBook.sol";
import {PredictionMarketHook} from "../src/PredictionMarketHook.sol";

interface IHookUpdaterAdmin {
    function setHookUpdater(address updater, bool allowed) external;
}

contract HookCreate2Factory {
    function deploy(bytes32 salt, bytes memory initCode) external returns (address deployed) {
        assembly ("memory-safe") {
            deployed := create2(0, add(initCode, 0x20), mload(initCode), salt)
        }

        require(deployed != address(0), "HookCreate2Factory: deploy failed");
    }
}

library HookSaltMinerLite {
    function find(address deployer, uint160 flags, bytes memory creationCode, bytes memory constructorArgs)
        internal
        pure
        returns (address hookAddress, bytes32 salt)
    {
        bytes32 initCodeHash = keccak256(abi.encodePacked(creationCode, constructorArgs));

        for (uint256 i = 0;; i++) {
            salt = bytes32(i);
            hookAddress = address(
                uint160(uint256(keccak256(abi.encodePacked(bytes1(0xff), deployer, salt, initCodeHash))))
            );

            if ((uint160(hookAddress) & Hooks.ALL_HOOK_MASK) == flags) {
                return (hookAddress, salt);
            }
        }
    }
}

contract DeployPredictionMarketHook is Script {
    function run() external returns (PredictionMarketHook hook) {
        uint256 deployerPrivateKey = vm.envUint("OPERATOR_PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        string memory networkName = vm.envOr("DEPLOYMENT_NETWORK_NAME", string("xlayer-testnet"));
        string memory deploymentStem = vm.envOr("DEPLOYMENT_FILE_STEM", string("xlayer-testnet"));
        string memory outputPath = string.concat("deployments/", deploymentStem, "-prediction-market-hook.json");

        IPoolManager poolManager = IPoolManager(vm.envAddress("POOL_MANAGER"));
        IPredictionMarketRegistry marketRegistry = IPredictionMarketRegistry(vm.envAddress("MARKET_FACTORY"));
        IPredictionPriceBook priceBook = IPredictionPriceBook(vm.envAddress("PREDICTION_PRICE_BOOK"));

        uint160 flags =
            Hooks.BEFORE_ADD_LIQUIDITY_FLAG | Hooks.BEFORE_SWAP_FLAG | Hooks.AFTER_SWAP_FLAG;

        vm.startBroadcast(deployerPrivateKey);

        HookCreate2Factory factory = new HookCreate2Factory();

        bytes memory constructorArgs = abi.encode(poolManager, marketRegistry, priceBook);
        (address expectedAddress, bytes32 salt) =
            HookSaltMinerLite.find(address(factory), flags, type(PredictionMarketHook).creationCode, constructorArgs);

        bytes memory initCode = abi.encodePacked(type(PredictionMarketHook).creationCode, constructorArgs);
        hook = PredictionMarketHook(factory.deploy(salt, initCode));
        IHookUpdaterAdmin(address(priceBook)).setHookUpdater(address(hook), true);

        vm.stopBroadcast();

        require(address(hook) == expectedAddress, "DeployPredictionMarketHook: hook address mismatch");

        console2.log("PredictionMarketHook deployed at:", address(hook));
        console2.log("HookCreate2Factory deployed at:", address(factory));
        console2.log("Deployer:", deployer);
        console2.log("Salt:");
        console2.logBytes32(salt);

        string memory json = string(
            abi.encodePacked(
                "{\n",
                '  "network": "',
                networkName,
                '",\n',
                '  "chainId": "',
                vm.toString(block.chainid),
                '",\n',
                '  "deployer": "',
                vm.toString(deployer),
                '",\n',
                '  "poolManager": "',
                vm.toString(address(poolManager)),
                '",\n',
                '  "marketFactory": "',
                vm.toString(address(marketRegistry)),
                '",\n',
                '  "predictionPriceBook": "',
                vm.toString(address(priceBook)),
                '",\n',
                '  "hookCreate2Factory": "',
                vm.toString(address(factory)),
                '",\n',
                '  "predictionMarketHook": "',
                vm.toString(address(hook)),
                '"\n',
                "}\n"
            )
        );

        vm.writeFile(outputPath, json);
    }
}
