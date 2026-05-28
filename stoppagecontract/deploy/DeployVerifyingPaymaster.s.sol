// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import "forge-std/Script.sol";
import "@account-abstraction/contracts/core/EntryPoint.sol";
import "../src/paymaster/VerifyingPaymaster.sol";

contract DeployVerifyingPaymaster is Script {
    address constant ENTRY_POINT = 0x0000000071727De22E5E9d8BAf0edAc6f37da032;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        uint256 depositAmount = vm.envOr("PAYMASTER_DEPOSIT_WEI", uint256(0.1 ether));

        console.log("Deploying paymaster with account:", deployer);
        console.log("Account balance:", deployer.balance);

        vm.startBroadcast(deployerPrivateKey);

        IEntryPoint entryPoint = IEntryPoint(ENTRY_POINT);
        VerifyingPaymaster paymaster = new VerifyingPaymaster(entryPoint, deployer);
        console.log("VerifyingPaymaster deployed at:", address(paymaster));
        console.log("Verifying signer:", deployer);

        if (depositAmount > 0) {
            paymaster.addDeposit{value: depositAmount}();
            console.log("Deposited to paymaster:", depositAmount);
            console.log("Paymaster balance:", paymaster.getDeposit());
        }

        vm.stopBroadcast();

        string memory deploymentJson = string(
            abi.encodePacked(
                "{\n",
                '  "entryPoint": "', vm.toString(ENTRY_POINT), '",\n',
                '  "verifyingPaymaster": "', vm.toString(address(paymaster)), '",\n',
                '  "verifyingSigner": "', vm.toString(deployer), '",\n',
                '  "network": "xlayer-testnet",\n',
                '  "chainId": ', vm.toString(block.chainid), "\n",
                "}\n"
            )
        );

        string memory deploymentPath = string(
            abi.encodePacked("deployments/xlayer-testnet-", vm.toString(block.chainid), "-paymaster.json")
        );
        vm.writeFile(deploymentPath, deploymentJson);
        console.log("Saved to:", deploymentPath);
    }
}
