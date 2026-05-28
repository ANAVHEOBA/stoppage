// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

import {IERC20Minimal} from "../src/interfaces/IERC20Minimal.sol";
import {IConditionalTokens} from "../src/interfaces/IConditionalTokens.sol";
import {MarketFactory} from "../src/market/MarketFactory.sol";
import {INegRiskAdapter} from "../src/negrisk/INegRiskAdapter.sol";
import {NegRiskAdapter} from "../src/negrisk/NegRiskAdapter.sol";

contract NegRiskMockCollateralToken is IERC20Minimal {
    function transfer(address, uint256) external pure returns (bool) {
        return true;
    }

    function transferFrom(address, address, uint256) external pure returns (bool) {
        return true;
    }

    function approve(address, uint256) external pure returns (bool) {
        return true;
    }

    function balanceOf(address) external pure returns (uint256) {
        return 0;
    }
}

contract NegRiskMockConditionalTokens is IConditionalTokens {
    mapping(bytes32 => uint256) public preparedOutcomeSlotCounts;
    mapping(uint256 => mapping(address => uint256)) public balances;
    mapping(address => mapping(address => bool)) public approvals;

    function prepareCondition(
        address oracle,
        bytes32 questionId,
        uint256 outcomeSlotCount
    ) external {
        bytes32 conditionId = getConditionId(oracle, questionId, outcomeSlotCount);
        require(preparedOutcomeSlotCounts[conditionId] == 0, "already prepared");
        preparedOutcomeSlotCounts[conditionId] = outcomeSlotCount;
    }

    function reportPayouts(bytes32, uint256[] calldata) external pure {}

    function splitPosition(
        IERC20Minimal,
        bytes32,
        bytes32,
        uint256[] calldata,
        uint256
    ) external pure {}

    function mergePositions(
        IERC20Minimal,
        bytes32,
        bytes32,
        uint256[] calldata,
        uint256
    ) external pure {}

    function redeemPositions(
        IERC20Minimal,
        bytes32,
        bytes32,
        uint256[] calldata
    ) external pure {}

    function safeTransferFrom(
        address from,
        address to,
        uint256 id,
        uint256 amount,
        bytes calldata
    ) external {
        require(from == msg.sender || approvals[from][msg.sender], "not approved");
        balances[id][from] -= amount;
        balances[id][to] += amount;
    }

    function setApprovalForAll(address operator, bool approved) external {
        approvals[msg.sender][operator] = approved;
    }

    function balanceOf(address account, uint256 id) external view returns (uint256) {
        return balances[id][account];
    }

    function getConditionId(
        address oracle,
        bytes32 questionId,
        uint256 outcomeSlotCount
    ) public pure returns (bytes32) {
        return keccak256(abi.encodePacked(oracle, questionId, outcomeSlotCount));
    }

    function getCollectionId(
        bytes32 parentCollectionId,
        bytes32 conditionId,
        uint256 indexSet
    ) external pure returns (bytes32) {
        return keccak256(abi.encode(parentCollectionId, conditionId, indexSet));
    }

    function getPositionId(
        IERC20Minimal collateralToken,
        bytes32 collectionId
    ) external pure returns (uint256) {
        return uint256(keccak256(abi.encode(address(collateralToken), collectionId)));
    }

    function mintForTest(address to, uint256 id, uint256 amount) external {
        balances[id][to] += amount;
    }
}

contract NegRiskAdapterTest is Test {
    NegRiskMockConditionalTokens internal conditionalTokens;
    NegRiskMockCollateralToken internal collateralToken;
    MarketFactory internal marketFactory;
    NegRiskAdapter internal negRiskAdapter;

    address internal alice = address(0xA11CE);

    function setUp() public {
        conditionalTokens = new NegRiskMockConditionalTokens();
        collateralToken = new NegRiskMockCollateralToken();
        marketFactory = new MarketFactory(
            address(conditionalTokens),
            address(collateralToken)
        );
        negRiskAdapter = new NegRiskAdapter(
            address(conditionalTokens),
            address(collateralToken),
            address(marketFactory)
        );

        marketFactory.grantRole(marketFactory.OPERATOR_ROLE(), address(this));
        marketFactory.grantRole(marketFactory.ORACLE_ROLE(), address(this));

        negRiskAdapter.grantRole(negRiskAdapter.OPERATOR_ROLE(), address(this));
        negRiskAdapter.grantRole(negRiskAdapter.MARKET_MAKER_ROLE(), address(this));
    }

    function testPreviewAndConvertNoToYesSetAcrossNegRiskEvent() public {
        (
            bytes32 eventId,
            bytes32[] memory conditionIds
        ) = _createNegRiskEventWithThreeMarkets();

        negRiskAdapter.registerNegRiskEvent(eventId, bytes32(0));

        _seedYesInventory(conditionIds[1], 100e6);
        _seedYesInventory(conditionIds[2], 100e6);

        uint256 sourceNoTokenId = _getOutcomeTokenId(conditionIds[0], false);
        conditionalTokens.mintForTest(alice, sourceNoTokenId, 25e6);

        vm.prank(alice);
        conditionalTokens.setApprovalForAll(address(negRiskAdapter), true);

        (
            bytes32 previewEventId,
            bytes32[] memory targetConditionIds,
            uint256[] memory targetYesTokenIds,
            uint256[] memory targetAmounts
        ) = negRiskAdapter.previewNoToYesSet(conditionIds[0], 25e6);

        assertEq(previewEventId, eventId);
        assertEq(targetConditionIds.length, 2);
        assertEq(targetConditionIds[0], conditionIds[1]);
        assertEq(targetConditionIds[1], conditionIds[2]);
        assertEq(targetAmounts[0], 25e6);
        assertEq(targetAmounts[1], 25e6);

        vm.prank(alice);
        negRiskAdapter.convertNoToYesSet(conditionIds[0], 25e6);

        assertEq(conditionalTokens.balanceOf(alice, sourceNoTokenId), 0);
        assertEq(conditionalTokens.balanceOf(address(negRiskAdapter), sourceNoTokenId), 25e6);
        assertEq(conditionalTokens.balanceOf(alice, targetYesTokenIds[0]), 25e6);
        assertEq(conditionalTokens.balanceOf(alice, targetYesTokenIds[1]), 25e6);
    }

    function testRegisterEventSupportsOtherAndPlaceholderMetadata() public {
        (
            bytes32 eventId,
            bytes32[] memory conditionIds
        ) = _createNegRiskEventWithThreeMarkets();

        negRiskAdapter.registerNegRiskEvent(eventId, conditionIds[2]);
        negRiskAdapter.setPlaceholderMarket(conditionIds[2], true);

        INegRiskAdapter.NegRiskEventConfig memory config = negRiskAdapter.getEventConfig(eventId);
        assertTrue(config.registered);
        assertTrue(config.hasOther);
        assertEq(config.otherMarket, conditionIds[2]);
        assertTrue(negRiskAdapter.isPlaceholderMarket(conditionIds[2]));
        assertTrue(negRiskAdapter.isNegRiskMarket(conditionIds[0]));
    }

    function _createNegRiskEventWithThreeMarkets()
        internal
        returns (bytes32 eventId, bytes32[] memory conditionIds)
    {
        eventId = keccak256("bbnaija-season-10-winner");

        bytes32[] memory questionIds = new bytes32[](3);
        uint256[] memory endTimes = new uint256[](3);
        address[] memory oracles = new address[](3);

        questionIds[0] = keccak256("housemate-a-wins");
        questionIds[1] = keccak256("housemate-b-wins");
        questionIds[2] = keccak256("other-wins");

        endTimes[0] = block.timestamp + 10 days;
        endTimes[1] = block.timestamp + 10 days;
        endTimes[2] = block.timestamp + 10 days;

        oracles[0] = address(0x1001);
        oracles[1] = address(0x1002);
        oracles[2] = address(0x1003);

        conditionIds = marketFactory.createEventWithBinaryMarkets(
            eventId,
            keccak256("entertainment-bbnaija"),
            keccak256("season-10"),
            true,
            questionIds,
            endTimes,
            oracles
        );
    }

    function _seedYesInventory(bytes32 conditionId, uint256 amount) internal {
        uint256 yesTokenId = _getOutcomeTokenId(conditionId, true);
        conditionalTokens.mintForTest(address(this), yesTokenId, amount);
        conditionalTokens.setApprovalForAll(address(negRiskAdapter), true);
        negRiskAdapter.depositYesInventory(conditionId, amount);
    }

    function _getOutcomeTokenId(bytes32 conditionId, bool yes) internal view returns (uint256) {
        uint256 indexSet = yes ? uint256(1) : uint256(2);
        bytes32 collectionId = conditionalTokens.getCollectionId(bytes32(0), conditionId, indexSet);
        return conditionalTokens.getPositionId(collateralToken, collectionId);
    }
}
