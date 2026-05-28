// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface INegRiskAdapter {
    struct NegRiskEventConfig {
        bool registered;
        bool hasOther;
        bytes32 otherMarket;
    }

    function registerNegRiskEvent(bytes32 eventId, bytes32 otherMarket) external;

    function setOtherMarket(bytes32 eventId, bytes32 otherMarket) external;

    function setPlaceholderMarket(bytes32 conditionId, bool isPlaceholder) external;

    function depositYesInventory(bytes32 conditionId, uint256 amount) external;

    function withdrawYesInventory(bytes32 conditionId, uint256 amount, address recipient) external;

    function previewNoToYesSet(
        bytes32 sourceConditionId,
        uint256 amount
    )
        external
        view
        returns (
            bytes32 eventId,
            bytes32[] memory targetConditionIds,
            uint256[] memory targetYesTokenIds,
            uint256[] memory targetAmounts
        );

    function convertNoToYesSet(bytes32 sourceConditionId, uint256 amount) external;

    function getEventConfig(bytes32 eventId) external view returns (NegRiskEventConfig memory);

    function isNegRiskMarket(bytes32 conditionId) external view returns (bool);

    function isPlaceholderMarket(bytes32 conditionId) external view returns (bool);

    event NegRiskEventRegistered(bytes32 indexed eventId, bytes32 indexed otherMarket);
    event NegRiskEventRegisteredDetailed(
        bytes32 indexed eventId,
        bytes32 indexed groupId,
        bytes32 indexed seriesId,
        uint256 marketCount,
        bool hasOther,
        bytes32 otherMarket
    );
    event OtherMarketConfigured(bytes32 indexed eventId, bytes32 indexed otherMarket);
    event PlaceholderMarketConfigured(bytes32 indexed conditionId, bool isPlaceholder);
    event YesInventoryDeposited(address indexed provider, bytes32 indexed conditionId, uint256 amount);
    event YesInventoryWithdrawn(address indexed provider, bytes32 indexed conditionId, address indexed recipient, uint256 amount);
    event NegRiskInventoryIndexed(
        bytes32 indexed eventId,
        bytes32 indexed conditionId,
        uint256 indexed yesTokenId,
        uint256 availableInventory
    );
    event NoPositionConverted(
        address indexed account,
        bytes32 indexed eventId,
        bytes32 indexed sourceConditionId,
        uint256 amount,
        bytes32[] targetConditionIds
    );
}
