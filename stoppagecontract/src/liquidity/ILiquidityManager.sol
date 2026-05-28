// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title ILiquidityManager
 * @notice Interface for managing liquidity provision and withdrawal
 */
interface ILiquidityManager {
    struct OutcomeLiquidity {
        uint256 idleAmount;
        uint256 postedAmount;
    }

    // Structs
    struct LiquidityPosition {
        uint256 yesAmount;
        uint256 noAmount;
        uint256 idleYesAmount;
        uint256 idleNoAmount;
        uint256 collateralAmount;
        uint256 claimableCollateralAmount;
        uint256 timestamp;
        bool active;
    }

    struct LiquidityTotals {
        uint256 idleYesTotal;
        uint256 idleNoTotal;
        uint256 postedYesTotal;
        uint256 postedNoTotal;
        uint256 claimableCollateralTotal;
    }
    
    // Liquidity provision
    function splitPosition(
        bytes32 conditionId,
        uint256 amount
    ) external returns (uint256 yesAmount, uint256 noAmount);
    
    function addLiquidity(
        bytes32 conditionId,
        uint256 yesAmount,
        uint256 noAmount
    ) external;

    function depositInventory(
        bytes32 conditionId,
        uint256 yesAmount,
        uint256 noAmount
    ) external;

    function depositCollateral(
        bytes32 conditionId,
        uint256 amount
    ) external;

    function splitPositionMultiOutcome(
        bytes32 conditionId,
        uint256 amount
    ) external;

    function splitAndAddLiquidityMultiOutcome(
        bytes32 conditionId,
        uint256 amount
    ) external;

    function depositOutcomeInventory(
        bytes32 conditionId,
        uint256 outcomeIndex,
        uint256 amount
    ) external;

    function addOutcomeLiquidity(
        bytes32 conditionId,
        uint256 outcomeIndex,
        uint256 amount
    ) external;

    function removeOutcomeLiquidity(
        bytes32 conditionId,
        uint256 outcomeIndex,
        uint256 amount
    ) external;

    function withdrawOutcomeInventory(
        bytes32 conditionId,
        uint256 outcomeIndex,
        uint256 amount,
        address recipient
    ) external;
    
    function splitAndAddLiquidity(
        bytes32 conditionId,
        uint256 usdcAmount
    ) external;
    
    // Liquidity withdrawal
    function removeLiquidity(
        bytes32 conditionId,
        uint256 yesAmount,
        uint256 noAmount
    ) external;

    function withdrawInventory(
        bytes32 conditionId,
        uint256 yesAmount,
        uint256 noAmount,
        address recipient
    ) external;

    function withdrawCollateral(
        bytes32 conditionId,
        uint256 amount,
        address recipient
    ) external;
    
    function mergePositions(
        bytes32 conditionId,
        uint256 amount
    ) external returns (uint256 usdcAmount);
    
    function removeAndMergeLiquidity(
        bytes32 conditionId,
        uint256 amount
    ) external returns (uint256 usdcAmount);
    
    // Queries
    function getLiquidityPosition(
        bytes32 conditionId,
        address provider
    ) external view returns (LiquidityPosition memory);
    
    function getTotalLiquidity(
        bytes32 conditionId
    ) external view returns (uint256 yesTotal, uint256 noTotal);

    function getMarketLiquidity(
        bytes32 conditionId
    ) external view returns (LiquidityTotals memory);

    function getEventLiquidity(
        bytes32 eventId
    ) external view returns (LiquidityTotals memory);

    function getOutcomePosition(
        bytes32 conditionId,
        address provider,
        uint256 outcomeIndex
    ) external view returns (OutcomeLiquidity memory);

    function getOutcomeLiquidity(
        bytes32 conditionId,
        uint256 outcomeIndex
    ) external view returns (OutcomeLiquidity memory);

    function batchAddLiquidity(
        bytes32 eventId,
        bytes32[] calldata conditionIds,
        uint256[] calldata yesAmounts,
        uint256[] calldata noAmounts
    ) external;

    function batchRemoveLiquidity(
        bytes32 eventId,
        bytes32[] calldata conditionIds,
        uint256[] calldata yesAmounts,
        uint256[] calldata noAmounts
    ) external;

    function recordTrade(
        bytes32 conditionId,
        uint256 outcomeIndex,
        uint256 tokenAmount,
        uint256 collateralAmount,
        bool makerSoldInventory
    ) external;
    
    // Events
    event PositionSplit(
        address indexed provider,
        bytes32 indexed conditionId,
        uint256 usdcAmount,
        uint256 yesAmount,
        uint256 noAmount
    );
    
    event LiquidityAdded(
        address indexed provider,
        bytes32 indexed conditionId,
        uint256 yesAmount,
        uint256 noAmount
    );
    
    event LiquidityRemoved(
        address indexed provider,
        bytes32 indexed conditionId,
        uint256 yesAmount,
        uint256 noAmount
    );
    
    event PositionMerged(
        address indexed provider,
        bytes32 indexed conditionId,
        uint256 yesAmount,
        uint256 noAmount,
        uint256 usdcAmount
    );

    event ExchangeConfigured(address indexed exchange);

    event MarketFactoryConfigured(address indexed marketFactory);

    event InventoryDeposited(
        address indexed provider,
        bytes32 indexed conditionId,
        bytes32 indexed eventId,
        uint256 yesAmount,
        uint256 noAmount,
        uint256 idleYesBalance,
        uint256 idleNoBalance
    );

    event CollateralDeposited(
        address indexed provider,
        bytes32 indexed conditionId,
        bytes32 indexed eventId,
        uint256 amount,
        uint256 claimableCollateralBalance
    );

    event InventoryWithdrawn(
        address indexed provider,
        bytes32 indexed conditionId,
        bytes32 indexed eventId,
        address recipient,
        uint256 yesAmount,
        uint256 noAmount
    );

    event CollateralWithdrawn(
        address indexed provider,
        bytes32 indexed conditionId,
        bytes32 indexed eventId,
        address recipient,
        uint256 amount
    );

    event PoolTradeRecorded(
        address indexed provider,
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        bool makerSoldInventory,
        uint256 tokenAmount,
        uint256 collateralAmount,
        uint256 postedYesBalance,
        uint256 postedNoBalance,
        uint256 claimableCollateralBalance
    );

    event MarketLiquidityIndexed(
        bytes32 indexed conditionId,
        bytes32 indexed eventId,
        uint256 idleYesTotal,
        uint256 idleNoTotal,
        uint256 postedYesTotal,
        uint256 postedNoTotal,
        uint256 claimableCollateralTotal
    );

    event EventLiquidityIndexed(
        bytes32 indexed eventId,
        bool negRisk,
        uint256 idleYesTotal,
        uint256 idleNoTotal,
        uint256 postedYesTotal,
        uint256 postedNoTotal,
        uint256 claimableCollateralTotal,
        uint256 marketCount
    );

    event MultiOutcomePositionSplit(
        address indexed provider,
        bytes32 indexed conditionId,
        uint256 usdcAmount,
        uint256 outcomeCount
    );

    event OutcomeInventoryDeposited(
        address indexed provider,
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        uint256 amount,
        uint256 idleBalance
    );

    event OutcomeInventoryWithdrawn(
        address indexed provider,
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        address recipient,
        uint256 amount,
        uint256 idleBalance
    );

    event OutcomeLiquidityAdded(
        address indexed provider,
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        uint256 amount,
        uint256 postedBalance
    );

    event OutcomeLiquidityRemoved(
        address indexed provider,
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        uint256 amount,
        uint256 postedBalance
    );

    event OutcomePoolTradeRecorded(
        address indexed provider,
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        bool makerSoldInventory,
        uint256 tokenAmount,
        uint256 collateralAmount,
        uint256 postedOutcomeBalance,
        uint256 claimableCollateralBalance
    );

    event OutcomeLiquidityIndexed(
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        uint256 idleTotal,
        uint256 postedTotal
    );
}
