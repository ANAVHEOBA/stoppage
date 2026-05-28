// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title IMarketFactory
 * @notice Interface for creating and managing prediction markets
 */
interface IMarketFactory {
    struct MarketEvent {
        bytes32 groupId;
        bytes32 seriesId;
        bool negRisk;
        bool exists;
        uint256 marketCount;
        uint256 createdAt;
    }

    // Enums
    enum MarketType {
        Binary,
        MultiOutcome,
        NegRisk
    }
    
    enum MarketStatus {
        Pending,
        Active,
        Closed,
        Resolved,
        Paused
    }
    
    // Structs
    struct Market {
        bytes32 questionId;
        MarketType marketType;
        uint256 endTime;
        address oracle;
        uint256 outcomeCount;
        MarketStatus status;
        bool resolved;
        uint256 winningOutcome;
    }

    struct ResolutionProposal {
        address proposer;
        uint256 winningOutcome;
        uint256 proposedAt;
        uint256 disputeDeadline;
        bool disputed;
        bool finalized;
        bytes32 payoutVectorHash;
    }
    
    // Market creation
    function createBinaryMarket(
        bytes32 questionId,
        uint256 endTime,
        address oracle
    ) external returns (bytes32 conditionId);

    function createBinaryMarketWithMetadata(
        bytes32 questionId,
        uint256 endTime,
        address oracle,
        bytes32 metadataHash
    ) external returns (bytes32 conditionId);

    function createEvent(
        bytes32 eventId,
        bytes32 groupId,
        bytes32 seriesId,
        bool negRisk
    ) external;

    function createBinaryMarketForEvent(
        bytes32 eventId,
        bytes32 questionId,
        uint256 endTime,
        address oracle
    ) external returns (bytes32 conditionId);

    function createBinaryMarketForEventWithMetadata(
        bytes32 eventId,
        bytes32 questionId,
        uint256 endTime,
        address oracle,
        bytes32 metadataHash
    ) external returns (bytes32 conditionId);

    function createEventWithBinaryMarkets(
        bytes32 eventId,
        bytes32 groupId,
        bytes32 seriesId,
        bool negRisk,
        bytes32[] calldata questionIds,
        uint256[] calldata endTimes,
        address[] calldata oracles
    ) external returns (bytes32[] memory conditionIds);

    function createEventWithBinaryMarketsAndMetadata(
        bytes32 eventId,
        bytes32 groupId,
        bytes32 seriesId,
        bool negRisk,
        bytes32[] calldata questionIds,
        uint256[] calldata endTimes,
        address[] calldata oracles,
        bytes32[] calldata metadataHashes
    ) external returns (bytes32[] memory conditionIds);
    
    function createMultiOutcomeMarket(
        bytes32 questionId,
        uint256 endTime,
        address oracle,
        uint256 outcomeCount
    ) external returns (bytes32 conditionId, uint256[] memory tokenIds);

    function createMultiOutcomeMarketWithMetadata(
        bytes32 questionId,
        uint256 endTime,
        address oracle,
        uint256 outcomeCount,
        bytes32 metadataHash
    ) external returns (bytes32 conditionId, uint256[] memory tokenIds);
    
    function createNegRiskMarket(
        bytes32 questionId,
        uint256 endTime,
        address oracle,
        uint256 outcomeCount
    ) external returns (bytes32 conditionId, uint256[] memory tokenIds);

    function createNegRiskMarketWithMetadata(
        bytes32 questionId,
        uint256 endTime,
        address oracle,
        uint256 outcomeCount,
        bytes32 metadataHash
    ) external returns (bytes32 conditionId, uint256[] memory tokenIds);
    
    // Market management
    function pauseMarket(bytes32 conditionId) external;
    function unpauseMarket(bytes32 conditionId) external;
    
    // Resolution
    function proposeResolution(bytes32 conditionId, uint256 winningOutcome) external;
    function disputeResolution(bytes32 conditionId) external;
    function finalizeResolution(bytes32 conditionId) external;
    function resolveMarket(bytes32 conditionId, uint256 winningOutcome) external;
    function getResolutionProposal(bytes32 conditionId) external view returns (ResolutionProposal memory);
    function resolutionDisputeWindow() external view returns (uint256);
    function setResolutionDisputeWindow(uint256 newWindow) external;
    
    // Queries
    function getMarket(bytes32 conditionId) external view returns (Market memory);
    function getMarketMetadataHash(bytes32 conditionId) external view returns (bytes32);
    function getEvent(bytes32 eventId) external view returns (MarketEvent memory);
    function getEventMarkets(bytes32 eventId) external view returns (bytes32[] memory);
    function getMarketEvent(bytes32 conditionId) external view returns (bytes32 eventId);
    function getTokenIds(bytes32 conditionId) external view returns (uint256[] memory);
    function isMarketActive(bytes32 conditionId) external view returns (bool);
    function eventExists(bytes32 eventId) external view returns (bool);
    function marketExists(bytes32 conditionId) external view returns (bool);
    function isMarketResolved(bytes32 conditionId) external view returns (bool);
    function hasMarketEnded(bytes32 conditionId) external view returns (bool);
    
    // Events
    event MarketCreated(
        bytes32 indexed conditionId,
        bytes32 indexed questionId,
        MarketType marketType,
        uint256 outcomeCount,
        uint256 endTime
    );

    event EventCreated(
        bytes32 indexed eventId,
        bytes32 indexed groupId,
        bytes32 indexed seriesId,
        bool negRisk
    );

    event MarketLinkedToEvent(
        bytes32 indexed eventId,
        bytes32 indexed conditionId
    );

    event EventCreatedDetailed(
        bytes32 indexed eventId,
        bytes32 indexed groupId,
        bytes32 indexed seriesId,
        bool negRisk,
        uint256 createdAt
    );

    event MarketCreatedDetailed(
        bytes32 indexed conditionId,
        bytes32 indexed questionId,
        bytes32 indexed eventId,
        address oracle,
        MarketType marketType,
        uint256 outcomeCount,
        uint256 endTime,
        address collateralToken,
        uint256[] tokenIds
    );

    event MarketMetadataAnchored(bytes32 indexed conditionId, bytes32 indexed metadataHash);

    event MarketLinkedDetailed(
        bytes32 indexed eventId,
        bytes32 indexed conditionId,
        bytes32 indexed questionId,
        uint256 marketIndex,
        bool negRisk
    );
    
    event MarketResolved(
        bytes32 indexed conditionId,
        uint256 winningOutcome
    );

    event MarketResolutionProposed(
        bytes32 indexed conditionId,
        bytes32 indexed questionId,
        address indexed proposer,
        uint256 winningOutcome,
        uint256 disputeDeadline,
        bytes32 payoutVectorHash
    );

    event MarketResolutionDisputed(
        bytes32 indexed conditionId,
        bytes32 indexed questionId,
        address indexed disputer,
        uint256 disputedAt
    );

    event MarketResolutionSubmitted(
        bytes32 indexed conditionId,
        bytes32 indexed questionId,
        address indexed resolver,
        uint256 winningOutcome,
        bytes32 payoutVectorHash
    );

    event MarketResolutionFinalized(
        bytes32 indexed conditionId,
        bytes32 indexed questionId,
        uint256 winningOutcome,
        uint256 finalizedAt
    );

    event MarketStatusChanged(
        bytes32 indexed conditionId,
        MarketStatus previousStatus,
        MarketStatus newStatus,
        address indexed operator
    );

    event ResolutionDisputeWindowUpdated(uint256 oldWindow, uint256 newWindow);
    
    event MarketPaused(bytes32 indexed conditionId);
    event MarketUnpaused(bytes32 indexed conditionId);
}
