// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title IExchange
 * @notice Interface for trading outcome tokens
 */
interface IExchange {
    enum MatchSide {
        Buy,
        Sell
    }

    enum MatchType {
        Invalid,
        DirectSwap,
        Mint,
        Merge
    }

    // Structs
    struct PriceInfo {
        uint256 price;
        uint256 available;
        uint256 timestamp;
    }

    struct MatchLeg {
        MatchSide side;
        uint256 outcomeIndex;
        uint256 price;
        uint256 amount;
    }

    struct Order {
        address maker;
        bytes32 conditionId;
        uint256 outcomeIndex;
        MatchSide side;
        uint256 price;
        uint256 amount;
        uint256 expiry;
        uint256 salt;
    }
    
    // Trading functions
    function buyOutcome(
        bytes32 conditionId,
        uint256 outcomeIndex,
        uint256 usdcAmount
    ) external returns (uint256 tokensReceived);
    
    function sellOutcome(
        bytes32 conditionId,
        uint256 outcomeIndex,
        uint256 tokenAmount
    ) external returns (uint256 usdcReceived);

    function configureAutoPricing(
        bytes32 conditionId,
        bool enabled,
        uint256 virtualLiquidity
    ) external;

    function previewBinaryMatch(
        bytes32 conditionId,
        MatchLeg calldata firstLeg,
        MatchLeg calldata secondLeg
    )
        external
        view
        returns (
            MatchType matchType,
            uint256 matchedAmount,
            uint256 collateralAmount
        );

    function matchDirectSwap(
        bytes32 conditionId,
        uint256 outcomeIndex,
        address buyer,
        address seller,
        uint256 tokenAmount,
        uint256 usdcAmount
    ) external;

    function matchMint(
        bytes32 conditionId,
        address yesBuyer,
        uint256 yesCost,
        address noBuyer,
        uint256 noCost,
        uint256 tokenAmount
    ) external;

    function matchMerge(
        bytes32 conditionId,
        address yesSeller,
        uint256 yesPayout,
        address noSeller,
        uint256 noPayout,
        uint256 tokenAmount
    ) external;

    function addLiquidityTracking(
        bytes32 conditionId,
        uint256 outcomeIndex,
        uint256 amount
    ) external;

    function removeLiquidityTracking(
        bytes32 conditionId,
        uint256 outcomeIndex,
        uint256 amount
    ) external;

    function fillDirectOrderPair(
        Order calldata buyOrder,
        bytes calldata buySignature,
        Order calldata sellOrder,
        bytes calldata sellSignature,
        uint256 fillAmount,
        uint256 settlementPrice
    ) external;

    function fillComplementaryBuyOrders(
        Order calldata yesBuyOrder,
        bytes calldata yesBuySignature,
        Order calldata noBuyOrder,
        bytes calldata noBuySignature,
        uint256 fillAmount,
        uint256 yesSettlementPrice,
        uint256 noSettlementPrice
    ) external;

    function fillComplementarySellOrders(
        Order calldata yesSellOrder,
        bytes calldata yesSellSignature,
        Order calldata noSellOrder,
        bytes calldata noSellSignature,
        uint256 fillAmount,
        uint256 yesSettlementPrice,
        uint256 noSettlementPrice
    ) external;

    function cancelOrder(Order calldata order) external;

    function getOrderHash(Order calldata order) external view returns (bytes32);

    function getOrderDigest(Order calldata order) external view returns (bytes32);

    function getRemainingAmount(bytes32 orderHash, uint256 totalAmount) external view returns (uint256);

    function filledAmounts(bytes32 orderHash) external view returns (uint256);

    function cancelledOrders(bytes32 orderHash) external view returns (bool);
    
    // Query functions
    function getPrice(
        bytes32 conditionId,
        uint256 outcomeIndex
    ) external view returns (uint256 price);

    function getPriceInfo(
        bytes32 conditionId,
        uint256 outcomeIndex
    ) external view returns (PriceInfo memory info);

    function getLastTradePrice(
        bytes32 conditionId,
        uint256 outcomeIndex
    ) external view returns (uint256 price, uint256 timestamp);
    
    function getAvailableLiquidity(
        bytes32 conditionId,
        uint256 outcomeIndex
    ) external view returns (uint256 available);

    function marketFactory() external view returns (address);

    function liquidityManager() external view returns (address);

    function isAutoPricingEnabled(bytes32 conditionId) external view returns (bool);

    function getAutoPricingVirtualLiquidity(bytes32 conditionId) external view returns (uint256);

    function releaseLiquidity(
        bytes32 conditionId,
        uint256 outcomeIndex,
        uint256 amount,
        address recipient
    ) external;

    function releaseCollateral(
        bytes32 conditionId,
        uint256 amount,
        address recipient
    ) external;
    
    // Events
    event OutcomePurchased(
        address indexed buyer,
        bytes32 indexed conditionId,
        uint256 outcomeIndex,
        uint256 tokensReceived,
        uint256 usdcSpent
    );
    
    event OutcomeSold(
        address indexed seller,
        bytes32 indexed conditionId,
        uint256 outcomeIndex,
        uint256 tokensSold,
        uint256 usdcReceived
    );
    
    event PriceUpdated(
        bytes32 indexed conditionId,
        uint256 outcomeIndex,
        uint256 newPrice
    );

    event AutoPricingConfigured(
        bytes32 indexed conditionId,
        bool enabled,
        uint256 virtualLiquidity
    );

    event LastTradeRecorded(
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        uint256 tradePrice,
        uint256 tokenAmount,
        uint256 collateralAmount
    );

    event MarketFactoryUpdated(address indexed marketFactory);

    event LiquidityManagerUpdated(address indexed liquidityManager);

    event LiquidityReleased(
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        address indexed recipient,
        uint256 amount,
        uint256 remainingAvailable
    );

    event LiquidityTrackingUpdated(
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        uint256 delta,
        uint256 newAvailable,
        bool added
    );

    event CollateralReleased(
        bytes32 indexed conditionId,
        address indexed recipient,
        uint256 amount,
        uint256 remainingCollateral
    );

    event DirectSwapMatched(
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        address indexed buyer,
        address seller,
        uint256 tokenAmount,
        uint256 usdcAmount
    );

    event MintMatched(
        bytes32 indexed conditionId,
        address indexed yesBuyer,
        address indexed noBuyer,
        uint256 tokenAmount,
        uint256 collateralAmount
    );

    event MergeMatched(
        bytes32 indexed conditionId,
        address indexed yesSeller,
        address indexed noSeller,
        uint256 tokenAmount,
        uint256 collateralAmount
    );

    event OrderCancelled(
        bytes32 indexed orderHash,
        address indexed maker,
        bytes32 indexed conditionId,
        uint256 outcomeIndex,
        MatchSide side
    );

    event OrderFilled(
        bytes32 indexed orderHash,
        address indexed maker,
        bytes32 indexed conditionId,
        uint256 outcomeIndex,
        MatchSide side,
        MatchType matchType,
        uint256 fillAmount,
        uint256 executedPrice,
        uint256 cumulativeFilled,
        bytes32 matchId
    );

    event OrdersMatched(
        bytes32 indexed matchId,
        MatchType indexed matchType,
        bytes32 indexed primaryOrderHash,
        bytes32 secondaryOrderHash,
        uint256 fillAmount
    );
}
