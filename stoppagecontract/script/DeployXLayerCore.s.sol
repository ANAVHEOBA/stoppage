// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Script.sol";
import {stdJson} from "forge-std/StdJson.sol";
import "./Deploy.s.sol";
import "../src/market/MarketFactory.sol";
import "../src/liquidity/LiquidityManager.sol";
import "../src/exchange/Exchange.sol";
import "../src/exchange/ExchangeV2.sol";
import "../src/negrisk/NegRiskAdapter.sol";
import "../src/redemption/Redemption.sol";
import "../src/v4/PredictionPriceBook.sol";
import "../src/v4/OutcomeTokenVault.sol";

contract DeployXLayerCore is Script {
    using stdJson for string;

    struct CoreDeploymentConfig {
        string networkName;
        string outputPath;
        address deployer;
        address[] admins;
        address usdc;
        address conditionalTokens;
        address marketFactory;
        address liquidityManager;
        address exchange;
        address orderbookExchange;
        address redemption;
        address negRiskAdapter;
        address predictionPriceBook;
        address outcomeTokenVault;
        bool mockCollateralDeployed;
        bool mockConditionalTokensDeployed;
    }

    function run() external returns (
        address usdc,
        address conditionalTokens,
        address marketFactory,
        address liquidityManager,
        address exchange,
        address orderbookExchange,
        address redemption,
        address negRiskAdapter,
        address predictionPriceBook,
        address outcomeTokenVault
    ) {
        uint256 deployerPrivateKey = vm.envUint("OPERATOR_PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        address[] memory admins = vm.envAddress("ADMIN_WALLET_ADDRESSES", ",");
        string memory networkName = vm.envOr("DEPLOYMENT_NETWORK_NAME", string("xlayer-testnet"));
        string memory deploymentStem = vm.envOr("DEPLOYMENT_FILE_STEM", string("xlayer-testnet"));
        string memory outputPath = string.concat("deployments/", deploymentStem, "-core.json");
        address configuredUsdc = vm.envOr("COLLATERAL_TOKEN", address(0));
        address configuredConditionalTokens = vm.envOr("CONDITIONAL_TOKENS", address(0));

        usdc = configuredUsdc;
        conditionalTokens = configuredConditionalTokens;

        vm.startBroadcast(deployerPrivateKey);

        if (usdc == address(0)) {
            usdc = address(new MockUSDC());
        }

        if (conditionalTokens == address(0)) {
            conditionalTokens = address(new MockConditionalTokens(usdc));
        }

        MarketFactory marketFactoryContract = new MarketFactory(conditionalTokens, usdc);
        LiquidityManager liquidityManagerContract = new LiquidityManager(conditionalTokens, usdc);
        Exchange exchangeContract = new Exchange(conditionalTokens, usdc);
        ExchangeV2 orderbookExchangeContract = new ExchangeV2(conditionalTokens, usdc);
        Redemption redemptionContract = new Redemption(conditionalTokens, usdc, address(marketFactoryContract));
        NegRiskAdapter negRiskAdapterContract =
            new NegRiskAdapter(conditionalTokens, usdc, address(marketFactoryContract));
        PredictionPriceBook priceBookContract = new PredictionPriceBook();
        OutcomeTokenVault vaultContract = new OutcomeTokenVault(
            conditionalTokens,
            usdc,
            address(marketFactoryContract)
        );

        liquidityManagerContract.setExchange(address(exchangeContract));
        liquidityManagerContract.setMarketFactory(address(marketFactoryContract));
        exchangeContract.setMarketFactory(address(marketFactoryContract));
        exchangeContract.setLiquidityManager(address(liquidityManagerContract));
        orderbookExchangeContract.setMarketFactory(address(marketFactoryContract));

        liquidityManagerContract.grantRole(liquidityManagerContract.MARKET_MAKER_ROLE(), deployer);
        exchangeContract.grantRole(exchangeContract.MARKET_MAKER_ROLE(), deployer);
        exchangeContract.grantRole(exchangeContract.MARKET_MAKER_ROLE(), address(liquidityManagerContract));
        exchangeContract.grantRole(exchangeContract.OPERATOR_ROLE(), deployer);
        orderbookExchangeContract.grantRole(orderbookExchangeContract.OPERATOR_ROLE(), deployer);
        marketFactoryContract.grantRole(marketFactoryContract.OPERATOR_ROLE(), deployer);
        marketFactoryContract.grantRole(marketFactoryContract.ORACLE_ROLE(), deployer);
        negRiskAdapterContract.grantRole(negRiskAdapterContract.OPERATOR_ROLE(), deployer);
        negRiskAdapterContract.grantRole(negRiskAdapterContract.MARKET_MAKER_ROLE(), deployer);
        vaultContract.grantRole(vaultContract.OPERATOR_ROLE(), deployer);
        priceBookContract.setOrderbookUpdater(deployer, true);

        for (uint256 i = 0; i < admins.length; i++) {
            address admin = admins[i];
            if (admin == deployer) {
                continue;
            }

            liquidityManagerContract.grantRole(liquidityManagerContract.MARKET_MAKER_ROLE(), admin);
            exchangeContract.grantRole(exchangeContract.MARKET_MAKER_ROLE(), admin);
            exchangeContract.grantRole(exchangeContract.OPERATOR_ROLE(), admin);
            orderbookExchangeContract.grantRole(orderbookExchangeContract.OPERATOR_ROLE(), admin);
            marketFactoryContract.grantRole(marketFactoryContract.OPERATOR_ROLE(), admin);
            marketFactoryContract.grantRole(marketFactoryContract.ORACLE_ROLE(), admin);
            negRiskAdapterContract.grantRole(negRiskAdapterContract.OPERATOR_ROLE(), admin);
            negRiskAdapterContract.grantRole(negRiskAdapterContract.MARKET_MAKER_ROLE(), admin);
            vaultContract.grantRole(vaultContract.OPERATOR_ROLE(), admin);
            priceBookContract.setOrderbookUpdater(admin, true);
        }

        vm.stopBroadcast();

        marketFactory = address(marketFactoryContract);
        liquidityManager = address(liquidityManagerContract);
        exchange = address(exchangeContract);
        orderbookExchange = address(orderbookExchangeContract);
        redemption = address(redemptionContract);
        negRiskAdapter = address(negRiskAdapterContract);
        predictionPriceBook = address(priceBookContract);
        outcomeTokenVault = address(vaultContract);
        CoreDeploymentConfig memory deployment = CoreDeploymentConfig({
            networkName: networkName,
            outputPath: outputPath,
            deployer: deployer,
            admins: admins,
            usdc: usdc,
            conditionalTokens: conditionalTokens,
            marketFactory: marketFactory,
            liquidityManager: liquidityManager,
            exchange: exchange,
            orderbookExchange: orderbookExchange,
            redemption: redemption,
            negRiskAdapter: negRiskAdapter,
            predictionPriceBook: predictionPriceBook,
            outcomeTokenVault: outcomeTokenVault,
            mockCollateralDeployed: configuredUsdc == address(0),
            mockConditionalTokensDeployed: configuredConditionalTokens == address(0)
        });

        _writeDeploymentJson(deployment);
    }

    function _writeDeploymentJson(CoreDeploymentConfig memory deployment) internal {
        string memory contractsJsonKey = "core_contracts";
        contractsJsonKey.serialize("collateralToken", deployment.usdc);
        contractsJsonKey.serialize("conditionalTokens", deployment.conditionalTokens);
        contractsJsonKey.serialize("marketFactory", deployment.marketFactory);
        contractsJsonKey.serialize("liquidityManager", deployment.liquidityManager);
        contractsJsonKey.serialize("exchange", deployment.exchange);
        contractsJsonKey.serialize("orderbookExchange", deployment.orderbookExchange);
        contractsJsonKey.serialize("redemption", deployment.redemption);
        contractsJsonKey.serialize("negRiskAdapter", deployment.negRiskAdapter);
        contractsJsonKey.serialize("predictionPriceBook", deployment.predictionPriceBook);
        string memory contractsJson = contractsJsonKey.serialize("outcomeTokenVault", deployment.outcomeTokenVault);

        string memory configJsonKey = "core_config";
        configJsonKey.serialize("mockCollateralDeployed", deployment.mockCollateralDeployed);
        string memory configJson =
            configJsonKey.serialize("mockConditionalTokensDeployed", deployment.mockConditionalTokensDeployed);

        string memory rootJsonKey = "core_root";
        rootJsonKey.serialize("network", deployment.networkName);
        rootJsonKey.serialize("chainId", vm.toString(block.chainid));
        rootJsonKey.serialize("deployer", vm.toString(deployment.deployer));
        rootJsonKey.serialize("admins", deployment.admins);
        rootJsonKey.serialize("contracts", contractsJson);
        string memory json = rootJsonKey.serialize("config", configJson);

        json.write(deployment.outputPath);
    }

    function _joinAddresses(address[] memory addrs) internal view returns (string memory result) {
        for (uint256 i = 0; i < addrs.length; i++) {
            result = string(
                abi.encodePacked(
                    result,
                    i == 0 ? "" : '", "',
                    _toHexString(addrs[i])
                )
            );
        }
    }

    function _toHexString(address account) internal view returns (string memory) {
        return vm.toString(account);
    }
}
