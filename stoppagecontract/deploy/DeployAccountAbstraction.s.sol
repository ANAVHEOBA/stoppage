// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import "forge-std/Script.sol";
import "@account-abstraction/contracts/core/EntryPoint.sol";
import "@account-abstraction/contracts/samples/SimpleAccountFactory.sol";
import "../src/paymaster/VerifyingPaymaster.sol";

contract DeployAccountAbstraction is Script {
    // EntryPoint v0.7 address (already deployed on X Layer testnet 1952)
    address constant ENTRY_POINT = 0x0000000071727De22E5E9d8BAf0edAc6f37da032;
    
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("Deploying with account:", deployer);
        console.log("Account balance:", deployer.balance);
        
        vm.startBroadcast(deployerPrivateKey);
        
        // 1. Deploy SimpleAccountFactory
        console.log("\n=== Deploying SimpleAccountFactory ===");
        IEntryPoint entryPoint = IEntryPoint(ENTRY_POINT);
        SimpleAccountFactory accountFactory = new SimpleAccountFactory(entryPoint);
        console.log("SimpleAccountFactory deployed at:", address(accountFactory));
        
        // 2. Deploy VerifyingPaymaster
        console.log("\n=== Deploying VerifyingPaymaster ===");
        // Use deployer as initial signer (you can change this later)
        VerifyingPaymaster paymaster = new VerifyingPaymaster(entryPoint, deployer);
        console.log("VerifyingPaymaster deployed at:", address(paymaster));
        console.log("Verifying signer:", deployer);
        
        // 3. Fund the paymaster (deposit 0.1 OKB)
        console.log("\n=== Funding Paymaster ===");
        uint256 depositAmount = 0.1 ether;
        paymaster.addDeposit{value: depositAmount}();
        console.log("Deposited to paymaster:", depositAmount);
        console.log("Paymaster balance:", paymaster.getDeposit());
        
        vm.stopBroadcast();
        
        // Save deployment addresses
        string memory deploymentJson = string(
            abi.encodePacked(
                '{\n',
                '  "entryPoint": "', vm.toString(ENTRY_POINT), '",\n',
                '  "simpleAccountFactory": "', vm.toString(address(accountFactory)), '",\n',
                '  "verifyingPaymaster": "', vm.toString(address(paymaster)), '",\n',
                '  "verifyingSigner": "', vm.toString(deployer), '",\n',
                '  "network": "xlayer-testnet",\n',
                '  "chainId": ', vm.toString(block.chainid), '\n',
                '}'
            )
        );
        
        string memory deploymentPath = string(
            abi.encodePacked("deployments/xlayer-testnet-", vm.toString(block.chainid), "-aa.json")
        );
        vm.writeFile(deploymentPath, deploymentJson);
        console.log("\n=== Deployment Complete ===");
        console.log("Saved to:", deploymentPath);
    }
}
