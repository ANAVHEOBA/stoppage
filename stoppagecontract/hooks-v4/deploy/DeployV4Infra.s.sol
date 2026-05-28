// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {Permit2Deployer} from "hookmate/artifacts/Permit2.sol";
import {V4PoolManagerDeployer} from "hookmate/artifacts/V4PoolManager.sol";
import {V4PositionManagerDeployer} from "hookmate/artifacts/V4PositionManager.sol";
import {V4RouterDeployer} from "hookmate/artifacts/V4Router.sol";

contract DeployV4Infra is Script {
    function run() external returns (address permit2, address poolManager, address positionManager, address swapRouter) {
        uint256 deployerPrivateKey = vm.envUint("OPERATOR_PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        string memory networkName = vm.envOr("DEPLOYMENT_NETWORK_NAME", string("xlayer-testnet"));
        string memory deploymentStem = vm.envOr("DEPLOYMENT_FILE_STEM", string("xlayer-testnet"));
        string memory outputPath = string.concat("deployments/", deploymentStem, "-v4-infra.json");

        vm.startBroadcast(deployerPrivateKey);

        permit2 = Permit2Deployer.deploy();
        poolManager = V4PoolManagerDeployer.deploy(deployer);
        positionManager = V4PositionManagerDeployer.deploy(poolManager, permit2, 300_000, address(0), address(0));
        swapRouter = V4RouterDeployer.deploy(poolManager, permit2);

        vm.stopBroadcast();

        console2.log("Permit2:", permit2);
        console2.log("PoolManager:", poolManager);
        console2.log("PositionManager:", positionManager);
        console2.log("SwapRouter:", swapRouter);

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
                '  "contracts": {\n',
                '    "permit2": "',
                vm.toString(permit2),
                '",\n',
                '    "poolManager": "',
                vm.toString(poolManager),
                '",\n',
                '    "positionManager": "',
                vm.toString(positionManager),
                '",\n',
                '    "swapRouter": "',
                vm.toString(swapRouter),
                '"\n',
                "  }\n",
                "}\n"
            )
        );

        vm.writeFile(outputPath, json);
    }
}
