// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../access/AccessControl.sol";
import "../guards/SecurityGuards.sol";
import "../interfaces/IConditionalTokens.sol";
import "../interfaces/IERC20Minimal.sol";
import "../market/IMarketFactory.sol";
import "../utils/ERC1155Holder.sol";
import "./INegRiskAdapter.sol";

contract NegRiskAdapter is
    AccessControl,
    SecurityGuards,
    ERC1155Holder,
    INegRiskAdapter
{
    address public immutable conditionalTokens;
    address public immutable collateralToken;
    address public immutable marketFactory;

    mapping(bytes32 => NegRiskEventConfig) private _eventConfigs;
    mapping(bytes32 => bool) private _placeholderMarkets;

    constructor(
        address _conditionalTokens,
        address _collateralToken,
        address _marketFactory
    ) {
        require(_conditionalTokens != address(0), "NegRiskAdapter: invalid CTF");
        require(_collateralToken != address(0), "NegRiskAdapter: invalid collateral");
        require(_marketFactory != address(0), "NegRiskAdapter: invalid factory");

        conditionalTokens = _conditionalTokens;
        collateralToken = _collateralToken;
        marketFactory = _marketFactory;
    }

    function registerNegRiskEvent(bytes32 eventId, bytes32 otherMarket)
        external
        override
        onlyRole(OPERATOR_ROLE)
        whenNotPaused
        nonReentrant
    {
        require(eventId != bytes32(0), "NegRiskAdapter: empty event");
        require(IMarketFactory(marketFactory).eventExists(eventId), "NegRiskAdapter: event does not exist");

        IMarketFactory.MarketEvent memory marketEvent = IMarketFactory(marketFactory).getEvent(eventId);
        require(marketEvent.negRisk, "NegRiskAdapter: event not neg risk");
        require(!_eventConfigs[eventId].registered, "NegRiskAdapter: event already registered");

        if (otherMarket != bytes32(0)) {
            require(
                IMarketFactory(marketFactory).getMarketEvent(otherMarket) == eventId,
                "NegRiskAdapter: other market not in event"
            );
        }

        _eventConfigs[eventId] = NegRiskEventConfig({
            registered: true,
            hasOther: otherMarket != bytes32(0),
            otherMarket: otherMarket
        });

        emit NegRiskEventRegistered(eventId, otherMarket);
        emit NegRiskEventRegisteredDetailed(
            eventId,
            marketEvent.groupId,
            marketEvent.seriesId,
            marketEvent.marketCount,
            otherMarket != bytes32(0),
            otherMarket
        );
    }

    function setOtherMarket(bytes32 eventId, bytes32 otherMarket)
        external
        override
        onlyRole(OPERATOR_ROLE)
        whenNotPaused
    {
        require(_eventConfigs[eventId].registered, "NegRiskAdapter: event not registered");
        require(otherMarket != bytes32(0), "NegRiskAdapter: invalid other market");
        require(
            IMarketFactory(marketFactory).getMarketEvent(otherMarket) == eventId,
            "NegRiskAdapter: other market not in event"
        );

        _eventConfigs[eventId].hasOther = true;
        _eventConfigs[eventId].otherMarket = otherMarket;

        emit OtherMarketConfigured(eventId, otherMarket);
    }

    function setPlaceholderMarket(bytes32 conditionId, bool isPlaceholder)
        external
        override
        onlyRole(OPERATOR_ROLE)
        whenNotPaused
    {
        require(IMarketFactory(marketFactory).marketExists(conditionId), "NegRiskAdapter: market does not exist");
        _placeholderMarkets[conditionId] = isPlaceholder;
        emit PlaceholderMarketConfigured(conditionId, isPlaceholder);
    }

    function depositYesInventory(bytes32 conditionId, uint256 amount)
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
        nonZeroAmount(amount)
    {
        bytes32 eventId = IMarketFactory(marketFactory).getMarketEvent(conditionId);
        require(_eventConfigs[eventId].registered, "NegRiskAdapter: event not registered");

        uint256 yesTokenId = _getOutcomeTokenId(conditionId, true);
        IConditionalTokens(conditionalTokens).safeTransferFrom(
            msg.sender,
            address(this),
            yesTokenId,
            amount,
            ""
        );

        emit YesInventoryDeposited(msg.sender, conditionId, amount);
        emit NegRiskInventoryIndexed(
            eventId,
            conditionId,
            yesTokenId,
            IConditionalTokens(conditionalTokens).balanceOf(address(this), yesTokenId)
        );
    }

    function withdrawYesInventory(
        bytes32 conditionId,
        uint256 amount,
        address recipient
    )
        external
        override
        onlyAdmin
        whenNotPaused
        nonReentrant
        nonZeroAmount(amount)
        nonZeroAddress(recipient)
    {
        uint256 yesTokenId = _getOutcomeTokenId(conditionId, true);
        require(
            IConditionalTokens(conditionalTokens).balanceOf(address(this), yesTokenId) >= amount,
            "NegRiskAdapter: insufficient inventory"
        );

        IConditionalTokens(conditionalTokens).safeTransferFrom(
            address(this),
            recipient,
            yesTokenId,
            amount,
            ""
        );

        emit YesInventoryWithdrawn(msg.sender, conditionId, recipient, amount);
        emit NegRiskInventoryIndexed(
            IMarketFactory(marketFactory).getMarketEvent(conditionId),
            conditionId,
            yesTokenId,
            IConditionalTokens(conditionalTokens).balanceOf(address(this), yesTokenId)
        );
    }

    function previewNoToYesSet(bytes32 sourceConditionId, uint256 amount)
        external
        view
        override
        returns (
            bytes32 eventId,
            bytes32[] memory targetConditionIds,
            uint256[] memory targetYesTokenIds,
            uint256[] memory targetAmounts
        )
    {
        return _previewNoToYesSet(sourceConditionId, amount);
    }

    function convertNoToYesSet(bytes32 sourceConditionId, uint256 amount)
        external
        override
        whenNotPaused
        nonReentrant
        nonZeroAmount(amount)
    {
        (
            bytes32 eventId,
            bytes32[] memory targetConditionIds,
            uint256[] memory targetYesTokenIds,
            uint256[] memory targetAmounts
        ) = _previewNoToYesSet(sourceConditionId, amount);

        uint256 sourceNoTokenId = _getOutcomeTokenId(sourceConditionId, false);

        IConditionalTokens(conditionalTokens).safeTransferFrom(
            msg.sender,
            address(this),
            sourceNoTokenId,
            amount,
            ""
        );

        for (uint256 i = 0; i < targetYesTokenIds.length; i++) {
            require(
                IConditionalTokens(conditionalTokens).balanceOf(address(this), targetYesTokenIds[i]) >= targetAmounts[i],
                "NegRiskAdapter: insufficient yes inventory"
            );

            IConditionalTokens(conditionalTokens).safeTransferFrom(
                address(this),
                msg.sender,
                targetYesTokenIds[i],
                targetAmounts[i],
                ""
            );

            emit NegRiskInventoryIndexed(
                eventId,
                targetConditionIds[i],
                targetYesTokenIds[i],
                IConditionalTokens(conditionalTokens).balanceOf(address(this), targetYesTokenIds[i])
            );
        }

        emit NoPositionConverted(msg.sender, eventId, sourceConditionId, amount, targetConditionIds);
    }

    function getEventConfig(bytes32 eventId)
        external
        view
        override
        returns (NegRiskEventConfig memory)
    {
        return _eventConfigs[eventId];
    }

    function isNegRiskMarket(bytes32 conditionId)
        external
        view
        override
        returns (bool)
    {
        bytes32 eventId = IMarketFactory(marketFactory).getMarketEvent(conditionId);
        if (eventId == bytes32(0) || !_eventConfigs[eventId].registered) {
            return false;
        }

        return IMarketFactory(marketFactory).getEvent(eventId).negRisk;
    }

    function isPlaceholderMarket(bytes32 conditionId)
        external
        view
        override
        returns (bool)
    {
        return _placeholderMarkets[conditionId];
    }

    function _previewNoToYesSet(bytes32 sourceConditionId, uint256 amount)
        internal
        view
        returns (
            bytes32 eventId,
            bytes32[] memory targetConditionIds,
            uint256[] memory targetYesTokenIds,
            uint256[] memory targetAmounts
        )
    {
        require(IMarketFactory(marketFactory).marketExists(sourceConditionId), "NegRiskAdapter: source market does not exist");

        eventId = IMarketFactory(marketFactory).getMarketEvent(sourceConditionId);
        require(eventId != bytes32(0), "NegRiskAdapter: market not linked to event");
        require(_eventConfigs[eventId].registered, "NegRiskAdapter: event not registered");

        IMarketFactory.MarketEvent memory marketEvent = IMarketFactory(marketFactory).getEvent(eventId);
        require(marketEvent.negRisk, "NegRiskAdapter: event not neg risk");

        IMarketFactory.Market memory sourceMarket = IMarketFactory(marketFactory).getMarket(sourceConditionId);
        require(sourceMarket.marketType == IMarketFactory.MarketType.Binary, "NegRiskAdapter: source market not binary");
        require(sourceMarket.outcomeCount == 2, "NegRiskAdapter: invalid source outcome count");

        bytes32[] memory eventMarkets = IMarketFactory(marketFactory).getEventMarkets(eventId);
        require(eventMarkets.length > 1, "NegRiskAdapter: event must contain multiple markets");

        uint256 targetCount = eventMarkets.length - 1;
        targetConditionIds = new bytes32[](targetCount);
        targetYesTokenIds = new uint256[](targetCount);
        targetAmounts = new uint256[](targetCount);

        uint256 targetIndex = 0;
        for (uint256 i = 0; i < eventMarkets.length; i++) {
            bytes32 targetConditionId = eventMarkets[i];
            if (targetConditionId == sourceConditionId) {
                continue;
            }

            IMarketFactory.Market memory targetMarket = IMarketFactory(marketFactory).getMarket(targetConditionId);
            require(targetMarket.marketType == IMarketFactory.MarketType.Binary, "NegRiskAdapter: target market not binary");
            require(targetMarket.outcomeCount == 2, "NegRiskAdapter: invalid target outcome count");

            targetConditionIds[targetIndex] = targetConditionId;
            targetYesTokenIds[targetIndex] = _getOutcomeTokenId(targetConditionId, true);
            targetAmounts[targetIndex] = amount;
            targetIndex += 1;
        }
    }

    function _getOutcomeTokenId(bytes32 conditionId, bool yes)
        internal
        view
        returns (uint256)
    {
        uint256 indexSet = yes ? uint256(1) : uint256(2);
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
