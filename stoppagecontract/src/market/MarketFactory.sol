// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../access/AccessControl.sol";
import "../guards/MarketGuards.sol";
import "../guards/SecurityGuards.sol";
import "../interfaces/IConditionalTokens.sol";
import "../interfaces/IERC20Minimal.sol";
import "./IMarketFactory.sol";

/**
 * @title MarketFactory
 * @notice Creates and manages prediction markets using Gnosis CTF
 * @dev This contract acts as the CTF oracle adapter and market registry.
 */
contract MarketFactory is 
    AccessControl, 
    MarketGuards, 
    SecurityGuards, 
    IMarketFactory 
{
    // Event storage: eventId => MarketEvent
    mapping(bytes32 => MarketEvent) private _events;

    // Event markets: eventId => conditionIds[]
    mapping(bytes32 => bytes32[]) private _eventMarkets;

    // Market to event linkage: conditionId => eventId
    mapping(bytes32 => bytes32) private _marketToEvent;

    // Gnosis Conditional Tokens contract
    address public immutable conditionalTokens;
    
    // Collateral token (USDC)
    address public immutable collateralToken;
    
    // Market storage: conditionId => Market
    mapping(bytes32 => Market) public markets;

    // Resolution proposal storage: conditionId => proposal
    mapping(bytes32 => ResolutionProposal) private _resolutionProposals;
    
    // Token IDs storage: conditionId => tokenIds[]
    mapping(bytes32 => uint256[]) private _tokenIds;

    // Optional immutable hash of off-chain market metadata.
    mapping(bytes32 => bytes32) private _marketMetadataHashes;

    // Default dispute window for oracle proposals
    uint256 public override resolutionDisputeWindow = 1 days;
    
    constructor(
        address _conditionalTokens,
        address _collateralToken
    ) {
        require(_conditionalTokens != address(0), "Invalid CTF address");
        require(_collateralToken != address(0), "Invalid collateral address");
        
        conditionalTokens = _conditionalTokens;
        collateralToken = _collateralToken;
    }
    
    /**
     * @notice Create a binary market (YES/NO)
     * @param questionId Unique identifier for the question
     * @param endTime Timestamp when market closes
     * @param oracle Address that will resolve the market
     * @return conditionId The unique condition ID for this market
     */
    function createBinaryMarket(
        bytes32 questionId,
        uint256 endTime,
        address oracle
    ) 
        external 
        override
        onlyRole(OPERATOR_ROLE)
        whenNotPaused
        nonReentrant
        nonEmptyBytes32(questionId)
        nonZeroAddress(oracle)
        returns (bytes32 conditionId) 
    {
        return _createBinaryMarket(questionId, endTime, oracle);
    }

    function createBinaryMarketWithMetadata(
        bytes32 questionId,
        uint256 endTime,
        address oracle,
        bytes32 metadataHash
    )
        external
        override
        onlyRole(OPERATOR_ROLE)
        whenNotPaused
        nonReentrant
        nonEmptyBytes32(questionId)
        nonZeroAddress(oracle)
        returns (bytes32 conditionId)
    {
        conditionId = _createBinaryMarket(questionId, endTime, oracle);
        _anchorMarketMetadata(conditionId, metadataHash);
    }

    function createEvent(
        bytes32 eventId,
        bytes32 groupId,
        bytes32 seriesId,
        bool negRisk
    )
        external
        override
        onlyRole(OPERATOR_ROLE)
        whenNotPaused
        nonReentrant
        nonEmptyBytes32(eventId)
    {
        _createEvent(eventId, groupId, seriesId, negRisk);
    }

    function createBinaryMarketForEvent(
        bytes32 eventId,
        bytes32 questionId,
        uint256 endTime,
        address oracle
    )
        external
        override
        onlyRole(OPERATOR_ROLE)
        whenNotPaused
        nonReentrant
        nonEmptyBytes32(eventId)
        nonEmptyBytes32(questionId)
        nonZeroAddress(oracle)
        returns (bytes32 conditionId)
    {
        require(eventExists(eventId), "MarketFactory: event does not exist");

        conditionId = _createBinaryMarket(questionId, endTime, oracle);
        _linkMarketToEvent(eventId, conditionId);
    }

    function createBinaryMarketForEventWithMetadata(
        bytes32 eventId,
        bytes32 questionId,
        uint256 endTime,
        address oracle,
        bytes32 metadataHash
    )
        external
        override
        onlyRole(OPERATOR_ROLE)
        whenNotPaused
        nonReentrant
        nonEmptyBytes32(eventId)
        nonEmptyBytes32(questionId)
        nonZeroAddress(oracle)
        returns (bytes32 conditionId)
    {
        require(eventExists(eventId), "MarketFactory: event does not exist");

        conditionId = _createBinaryMarket(questionId, endTime, oracle);
        _linkMarketToEvent(eventId, conditionId);
        _anchorMarketMetadata(conditionId, metadataHash);
    }

    function createEventWithBinaryMarkets(
        bytes32 eventId,
        bytes32 groupId,
        bytes32 seriesId,
        bool negRisk,
        bytes32[] calldata questionIds,
        uint256[] calldata endTimes,
        address[] calldata oracles
    )
        external
        override
        onlyRole(OPERATOR_ROLE)
        whenNotPaused
        nonReentrant
        nonEmptyBytes32(eventId)
        returns (bytes32[] memory conditionIds)
    {
        uint256 marketCount = questionIds.length;

        require(marketCount > 0, "MarketFactory: no markets provided");
        require(endTimes.length == marketCount, "MarketFactory: end times length mismatch");
        require(oracles.length == marketCount, "MarketFactory: oracles length mismatch");

        _createEvent(eventId, groupId, seriesId, negRisk);

        conditionIds = new bytes32[](marketCount);
        for (uint256 i = 0; i < marketCount; i++) {
            require(questionIds[i] != bytes32(0), "MarketFactory: empty question id");
            require(oracles[i] != address(0), "MarketFactory: invalid oracle");

            conditionIds[i] = _createBinaryMarket(questionIds[i], endTimes[i], oracles[i]);
            _linkMarketToEvent(eventId, conditionIds[i]);
        }
    }

    function createEventWithBinaryMarketsAndMetadata(
        bytes32 eventId,
        bytes32 groupId,
        bytes32 seriesId,
        bool negRisk,
        bytes32[] calldata questionIds,
        uint256[] calldata endTimes,
        address[] calldata oracles,
        bytes32[] calldata metadataHashes
    )
        external
        override
        onlyRole(OPERATOR_ROLE)
        whenNotPaused
        nonReentrant
        nonEmptyBytes32(eventId)
        returns (bytes32[] memory conditionIds)
    {
        uint256 marketCount = questionIds.length;

        require(marketCount > 0, "MarketFactory: no markets provided");
        require(endTimes.length == marketCount, "MarketFactory: end times length mismatch");
        require(oracles.length == marketCount, "MarketFactory: oracles length mismatch");
        require(metadataHashes.length == marketCount, "MarketFactory: metadata length mismatch");

        _createEvent(eventId, groupId, seriesId, negRisk);

        conditionIds = new bytes32[](marketCount);
        for (uint256 i = 0; i < marketCount; i++) {
            require(questionIds[i] != bytes32(0), "MarketFactory: empty question id");
            require(oracles[i] != address(0), "MarketFactory: invalid oracle");

            conditionIds[i] = _createBinaryMarket(questionIds[i], endTimes[i], oracles[i]);
            _linkMarketToEvent(eventId, conditionIds[i]);
            _anchorMarketMetadata(conditionIds[i], metadataHashes[i]);
        }
    }
    
    /**
     * @notice Create a multi-outcome market (3-256 outcomes)
     * @param questionId Unique identifier for the question
     * @param endTime Timestamp when market closes
     * @param oracle Address that will resolve the market
     * @param outcomeCount Number of possible outcomes (3-256)
     * @return conditionId The unique condition ID for this market
     * @return tokenIds Array of token IDs for each outcome
     */
    function createMultiOutcomeMarket(
        bytes32 questionId,
        uint256 endTime,
        address oracle,
        uint256 outcomeCount
    )
        external
        override
        onlyRole(OPERATOR_ROLE)
        whenNotPaused
        nonReentrant
        nonEmptyBytes32(questionId)
        nonZeroAddress(oracle)
        returns (bytes32, uint256[] memory)
    {
        return _createOutcomeMarket(
            questionId,
            endTime,
            oracle,
            outcomeCount,
            MarketType.MultiOutcome
        );
    }

    function createMultiOutcomeMarketWithMetadata(
        bytes32 questionId,
        uint256 endTime,
        address oracle,
        uint256 outcomeCount,
        bytes32 metadataHash
    )
        external
        override
        onlyRole(OPERATOR_ROLE)
        whenNotPaused
        nonReentrant
        nonEmptyBytes32(questionId)
        nonZeroAddress(oracle)
        returns (bytes32 conditionId, uint256[] memory tokenIds)
    {
        (conditionId, tokenIds) = _createOutcomeMarket(
            questionId,
            endTime,
            oracle,
            outcomeCount,
            MarketType.MultiOutcome
        );
        _anchorMarketMetadata(conditionId, metadataHash);
    }
    
    /**
     * @notice Create a negative risk market (linked multi-outcome)
     * @dev Used for markets where only ONE outcome can win (e.g., NCAA tournament)
     * @param questionId Unique identifier for the question
     * @param endTime Timestamp when market closes
     * @param oracle Address that will resolve the market
     * @param outcomeCount Number of possible outcomes (3-256)
     * @return conditionId The unique condition ID for this market
     * @return tokenIds Array of token IDs for each outcome
     */
    function createNegRiskMarket(
        bytes32 questionId,
        uint256 endTime,
        address oracle,
        uint256 outcomeCount
    )
        external
        override
        onlyRole(OPERATOR_ROLE)
        whenNotPaused
        nonReentrant
        nonEmptyBytes32(questionId)
        nonZeroAddress(oracle)
        returns (bytes32, uint256[] memory)
    {
        return _createOutcomeMarket(
            questionId,
            endTime,
            oracle,
            outcomeCount,
            MarketType.NegRisk
        );
    }

    function createNegRiskMarketWithMetadata(
        bytes32 questionId,
        uint256 endTime,
        address oracle,
        uint256 outcomeCount,
        bytes32 metadataHash
    )
        external
        override
        onlyRole(OPERATOR_ROLE)
        whenNotPaused
        nonReentrant
        nonEmptyBytes32(questionId)
        nonZeroAddress(oracle)
        returns (bytes32 conditionId, uint256[] memory tokenIds)
    {
        (conditionId, tokenIds) = _createOutcomeMarket(
            questionId,
            endTime,
            oracle,
            outcomeCount,
            MarketType.NegRisk
        );
        _anchorMarketMetadata(conditionId, metadataHash);
    }
    
    /**
     * @notice Pause a market (emergency)
     * @param conditionId The condition ID to pause
     */
    function pauseMarket(bytes32 conditionId) 
        external 
        override 
        onlyAdmin 
        onlyExistingMarket(conditionId)
    {
        MarketStatus previousStatus = markets[conditionId].status;
        markets[conditionId].status = MarketStatus.Paused;
        emit MarketStatusChanged(conditionId, previousStatus, MarketStatus.Paused, msg.sender);
        emit MarketPaused(conditionId);
    }
    
    /**
     * @notice Unpause a market
     * @param conditionId The condition ID to unpause
     */
    function unpauseMarket(bytes32 conditionId) 
        external 
        override 
        onlyAdmin 
        onlyExistingMarket(conditionId)
    {
        MarketStatus previousStatus = markets[conditionId].status;
        markets[conditionId].status = MarketStatus.Active;
        emit MarketStatusChanged(conditionId, previousStatus, MarketStatus.Active, msg.sender);
        emit MarketUnpaused(conditionId);
    }
    
    /**
     * @notice Resolve a market with winning outcome
     * @param conditionId The condition ID to resolve
     * @param winningOutcome The index of the winning outcome
     */
    function proposeResolution(bytes32 conditionId, uint256 winningOutcome)
        external
        override
        onlyExistingMarket(conditionId)
        marketNotResolved(conditionId)
    {
        Market storage market = markets[conditionId];

        _requireAuthorizedResolver(market);
        _requireResolutionInput(market, winningOutcome);

        ResolutionProposal storage proposal = _resolutionProposals[conditionId];
        require(
            proposal.proposer == address(0) || proposal.finalized || proposal.disputed,
            "MarketFactory: active proposal exists"
        );

        bytes32 payoutVectorHash = keccak256(
            abi.encode(_buildPayoutVector(market.outcomeCount, winningOutcome))
        );

        _resolutionProposals[conditionId] = ResolutionProposal({
            proposer: msg.sender,
            winningOutcome: winningOutcome,
            proposedAt: block.timestamp,
            disputeDeadline: block.timestamp + resolutionDisputeWindow,
            disputed: false,
            finalized: false,
            payoutVectorHash: payoutVectorHash
        });

        if (market.status != MarketStatus.Closed) {
            MarketStatus previousStatus = market.status;
            market.status = MarketStatus.Closed;
            emit MarketStatusChanged(conditionId, previousStatus, MarketStatus.Closed, msg.sender);
        }

        emit MarketResolutionProposed(
            conditionId,
            market.questionId,
            msg.sender,
            winningOutcome,
            block.timestamp + resolutionDisputeWindow,
            payoutVectorHash
        );
    }

    function disputeResolution(bytes32 conditionId)
        external
        override
        onlyExistingMarket(conditionId)
        marketNotResolved(conditionId)
    {
        require(
            hasRole(OPERATOR_ROLE, msg.sender) || hasRole(ADMIN_ROLE, msg.sender),
            "MarketFactory: unauthorized disputer"
        );

        ResolutionProposal storage proposal = _resolutionProposals[conditionId];
        require(proposal.proposer != address(0), "MarketFactory: no proposal");
        require(!proposal.finalized, "MarketFactory: proposal finalized");
        require(!proposal.disputed, "MarketFactory: proposal disputed");
        require(block.timestamp < proposal.disputeDeadline, "MarketFactory: dispute window elapsed");

        proposal.disputed = true;

        emit MarketResolutionDisputed(
            conditionId,
            markets[conditionId].questionId,
            msg.sender,
            block.timestamp
        );
    }

    function finalizeResolution(bytes32 conditionId)
        external
        override
        onlyExistingMarket(conditionId)
        marketNotResolved(conditionId)
    {
        ResolutionProposal storage proposal = _resolutionProposals[conditionId];
        require(proposal.proposer != address(0), "MarketFactory: no proposal");
        require(!proposal.finalized, "MarketFactory: proposal finalized");
        require(!proposal.disputed, "MarketFactory: proposal disputed");
        require(block.timestamp >= proposal.disputeDeadline, "MarketFactory: dispute window active");

        proposal.finalized = true;
        _finalizeResolution(conditionId, proposal.winningOutcome, proposal.proposer);
    }

    function resolveMarket(bytes32 conditionId, uint256 winningOutcome)
        external
        override
        onlyAdmin
        onlyExistingMarket(conditionId)
        marketNotResolved(conditionId)
    {
        Market storage market = markets[conditionId];
        _requireResolutionInput(market, winningOutcome);

        _resolutionProposals[conditionId] = ResolutionProposal({
            proposer: msg.sender,
            winningOutcome: winningOutcome,
            proposedAt: block.timestamp,
            disputeDeadline: block.timestamp,
            disputed: false,
            finalized: true,
            payoutVectorHash: keccak256(abi.encode(_buildPayoutVector(market.outcomeCount, winningOutcome)))
        });

        _finalizeResolution(conditionId, winningOutcome, msg.sender);
    }
    
    /**
     * @notice Get market details
     * @param conditionId The condition ID
     * @return Market struct
     */
    function getMarket(bytes32 conditionId) 
        external 
        view 
        override 
        returns (Market memory) 
    {
        return markets[conditionId];
    }

    function getMarketMetadataHash(bytes32 conditionId)
        external
        view
        override
        returns (bytes32)
    {
        return _marketMetadataHashes[conditionId];
    }

    function getEvent(bytes32 eventId)
        external
        view
        override
        returns (MarketEvent memory)
    {
        return _events[eventId];
    }

    function getEventMarkets(bytes32 eventId)
        external
        view
        override
        returns (bytes32[] memory)
    {
        return _eventMarkets[eventId];
    }

    function getMarketEvent(bytes32 conditionId)
        external
        view
        override
        returns (bytes32 eventId)
    {
        return _marketToEvent[conditionId];
    }

    function getResolutionProposal(bytes32 conditionId)
        external
        view
        override
        returns (ResolutionProposal memory)
    {
        return _resolutionProposals[conditionId];
    }
    
    /**
     * @notice Get token IDs for a market
     * @param conditionId The condition ID
     * @return Array of token IDs
     */
    function getTokenIds(bytes32 conditionId) 
        external 
        view 
        override 
        returns (uint256[] memory) 
    {
        return _tokenIds[conditionId];
    }
    
    /**
     * @notice Check if market is active
     * @param conditionId The condition ID
     * @return bool True if active
     */
    function isMarketActive(bytes32 conditionId) 
        public 
        view 
        override(IMarketFactory, MarketGuards)
        returns (bool) 
    {
        Market memory market = markets[conditionId];
        return market.status == MarketStatus.Active &&
               block.timestamp < market.endTime &&
               !market.resolved;
    }

    function eventExists(bytes32 eventId)
        public
        view
        override
        returns (bool)
    {
        return _events[eventId].exists;
    }
    
    /**
     * @notice Check if market exists
     * @param conditionId The condition ID
     * @return bool True if exists
     */
    function marketExists(bytes32 conditionId) 
        public 
        view 
        override(IMarketFactory, MarketGuards)
        returns (bool) 
    {
        return markets[conditionId].questionId != bytes32(0);
    }
    
    /**
     * @notice Check if market is resolved
     * @param conditionId The condition ID
     * @return bool True if resolved
     */
    function isMarketResolved(bytes32 conditionId) 
        public 
        view 
        override(IMarketFactory, MarketGuards)
        returns (bool) 
    {
        return markets[conditionId].resolved;
    }
    
    /**
     * @notice Check if market has ended
     * @param conditionId The condition ID
     * @return bool True if ended
     */
    function hasMarketEnded(bytes32 conditionId) 
        public 
        view 
        override(IMarketFactory, MarketGuards)
        returns (bool) 
    {
        return block.timestamp >= markets[conditionId].endTime;
    }
    
    function _getConditionId(
        bytes32 questionId,
        uint256 outcomeSlotCount
    ) internal view returns (bytes32) {
        return IConditionalTokens(conditionalTokens).getConditionId(
            address(this),
            questionId,
            outcomeSlotCount
        );
    }

    function setResolutionDisputeWindow(uint256 newWindow) external override onlyAdmin {
        uint256 oldWindow = resolutionDisputeWindow;
        resolutionDisputeWindow = newWindow;

        emit ResolutionDisputeWindowUpdated(oldWindow, newWindow);
    }

    function _buildPayoutVector(
        uint256 outcomeCount,
        uint256 winningOutcome
    ) internal pure returns (uint256[] memory payouts) {
        payouts = new uint256[](outcomeCount);
        payouts[winningOutcome] = 1;
    }

    function _requireAuthorizedResolver(Market storage market) internal view {
        require(
            msg.sender == market.oracle || hasRole(ORACLE_ROLE, msg.sender),
            "MarketFactory: unauthorized resolver"
        );
    }

    function _requireResolutionInput(Market storage market, uint256 winningOutcome) internal view {
        require(block.timestamp >= market.endTime, "MarketFactory: market not ended");
        require(winningOutcome < market.outcomeCount, "MarketFactory: invalid outcome");
    }

    function _finalizeResolution(
        bytes32 conditionId,
        uint256 winningOutcome,
        address resolver
    ) internal {
        Market storage market = markets[conditionId];
        uint256[] memory payouts = _buildPayoutVector(market.outcomeCount, winningOutcome);
        MarketStatus previousStatus = market.status;

        emit MarketResolutionSubmitted(
            conditionId,
            market.questionId,
            resolver,
            winningOutcome,
            keccak256(abi.encode(payouts))
        );

        IConditionalTokens(conditionalTokens).reportPayouts(market.questionId, payouts);

        market.resolved = true;
        market.winningOutcome = winningOutcome;
        market.status = MarketStatus.Resolved;

        emit MarketResolved(conditionId, winningOutcome);
        emit MarketStatusChanged(conditionId, previousStatus, MarketStatus.Resolved, resolver);
        emit MarketResolutionFinalized(conditionId, market.questionId, winningOutcome, block.timestamp);
    }

    function _createEvent(
        bytes32 eventId,
        bytes32 groupId,
        bytes32 seriesId,
        bool negRisk
    ) internal {
        require(!eventExists(eventId), "MarketFactory: event already exists");

        _events[eventId] = MarketEvent({
            groupId: groupId,
            seriesId: seriesId,
            negRisk: negRisk,
            exists: true,
            marketCount: 0,
            createdAt: block.timestamp
        });

        emit EventCreated(eventId, groupId, seriesId, negRisk);
        emit EventCreatedDetailed(eventId, groupId, seriesId, negRisk, block.timestamp);
    }

    function _createBinaryMarket(
        bytes32 questionId,
        uint256 endTime,
        address oracle
    ) internal returns (bytes32 conditionId) {
        require(endTime > block.timestamp, "MarketFactory: invalid end time");

        conditionId = _getConditionId(questionId, 2);

        require(
            markets[conditionId].questionId == bytes32(0),
            "MarketFactory: market already exists"
        );

        IConditionalTokens(conditionalTokens).prepareCondition(
            address(this),
            questionId,
            2
        );

        markets[conditionId] = Market({
            questionId: questionId,
            marketType: MarketType.Binary,
            endTime: endTime,
            oracle: oracle,
            outcomeCount: 2,
            status: MarketStatus.Active,
            resolved: false,
            winningOutcome: 0
        });

        uint256[] memory tokenIds = new uint256[](2);
        tokenIds[0] = _getPositionId(conditionId, 1);
        tokenIds[1] = _getPositionId(conditionId, 2);
        _tokenIds[conditionId] = tokenIds;

        emit MarketCreated(
            conditionId,
            questionId,
            MarketType.Binary,
            2,
            endTime
        );
        emit MarketCreatedDetailed(
            conditionId,
            questionId,
            bytes32(0),
            oracle,
            MarketType.Binary,
            2,
            endTime,
            collateralToken,
            tokenIds
        );
    }

    function _createOutcomeMarket(
        bytes32 questionId,
        uint256 endTime,
        address oracle,
        uint256 outcomeCount,
        MarketType marketType
    ) internal returns (bytes32 conditionId, uint256[] memory tokenIds) {
        require(endTime > block.timestamp, "MarketFactory: invalid end time");
        require(
            outcomeCount >= 3 && outcomeCount <= 256,
            "MarketFactory: invalid outcome count"
        );

        conditionId = _getConditionId(questionId, outcomeCount);

        require(
            markets[conditionId].questionId == bytes32(0),
            "MarketFactory: market already exists"
        );

        IConditionalTokens(conditionalTokens).prepareCondition(
            address(this),
            questionId,
            outcomeCount
        );

        markets[conditionId] = Market({
            questionId: questionId,
            marketType: marketType,
            endTime: endTime,
            oracle: oracle,
            outcomeCount: outcomeCount,
            status: MarketStatus.Active,
            resolved: false,
            winningOutcome: 0
        });

        tokenIds = new uint256[](outcomeCount);
        for (uint256 i = 0; i < outcomeCount; i++) {
            tokenIds[i] = _getPositionId(conditionId, uint256(1) << i);
        }
        _tokenIds[conditionId] = tokenIds;

        emit MarketCreated(
            conditionId,
            questionId,
            marketType,
            outcomeCount,
            endTime
        );
        emit MarketCreatedDetailed(
            conditionId,
            questionId,
            bytes32(0),
            oracle,
            marketType,
            outcomeCount,
            endTime,
            collateralToken,
            tokenIds
        );
    }

    function _anchorMarketMetadata(bytes32 conditionId, bytes32 metadataHash) internal {
        require(metadataHash != bytes32(0), "MarketFactory: invalid metadata hash");
        require(_marketMetadataHashes[conditionId] == bytes32(0), "MarketFactory: metadata already set");

        _marketMetadataHashes[conditionId] = metadataHash;
        emit MarketMetadataAnchored(conditionId, metadataHash);
    }

    function _linkMarketToEvent(bytes32 eventId, bytes32 conditionId) internal {
        require(eventExists(eventId), "MarketFactory: event does not exist");
        require(marketExists(conditionId), "MarketFactory: market does not exist");
        require(_marketToEvent[conditionId] == bytes32(0), "MarketFactory: market already linked");

        _marketToEvent[conditionId] = eventId;
        _eventMarkets[eventId].push(conditionId);
        _events[eventId].marketCount += 1;

        emit MarketLinkedToEvent(eventId, conditionId);
        emit MarketLinkedDetailed(
            eventId,
            conditionId,
            markets[conditionId].questionId,
            _events[eventId].marketCount,
            _events[eventId].negRisk
        );
        emit MarketCreatedDetailed(
            conditionId,
            markets[conditionId].questionId,
            eventId,
            markets[conditionId].oracle,
            markets[conditionId].marketType,
            markets[conditionId].outcomeCount,
            markets[conditionId].endTime,
            collateralToken,
            _tokenIds[conditionId]
        );
    }

    /**
     * @notice Internal function to calculate position ID (token ID)
     * @dev Delegates to the canonical Gnosis CTF helper functions.
     * @param conditionId The condition ID
     * @param indexSet The index set (bitmask for outcome)
     * @return uint256 The position ID (token ID)
     */
    function _getPositionId(bytes32 conditionId, uint256 indexSet) 
        internal 
        view 
        returns (uint256) 
    {
        bytes32 collectionId = IConditionalTokens(conditionalTokens).getCollectionId(
            bytes32(0),
            conditionId,
            indexSet
        );
        
        return IConditionalTokens(conditionalTokens).getPositionId(
            IERC20Minimal(collateralToken),
            collectionId
        );
    }
}
