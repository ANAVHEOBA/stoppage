// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

import {IERC20Minimal} from "../src/interfaces/IERC20Minimal.sol";
import {IConditionalTokens} from "../src/interfaces/IConditionalTokens.sol";
import {MarketFactory} from "../src/market/MarketFactory.sol";
import {IMarketFactory} from "../src/market/IMarketFactory.sol";

contract MockCollateralToken is IERC20Minimal {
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

contract MockConditionalTokens is IConditionalTokens {
    address public lastPrepareOracle;
    bytes32 public lastPrepareQuestionId;
    uint256 public lastPrepareOutcomeSlotCount;

    bytes32 public lastReportQuestionId;
    uint256[] public lastReportedPayouts;

    mapping(bytes32 => uint256) public preparedOutcomeSlotCounts;

    function prepareCondition(
        address oracle,
        bytes32 questionId,
        uint256 outcomeSlotCount
    ) external {
        bytes32 conditionId = getConditionId(oracle, questionId, outcomeSlotCount);
        require(preparedOutcomeSlotCounts[conditionId] == 0, "already prepared");

        lastPrepareOracle = oracle;
        lastPrepareQuestionId = questionId;
        lastPrepareOutcomeSlotCount = outcomeSlotCount;
        preparedOutcomeSlotCounts[conditionId] = outcomeSlotCount;
    }

    function reportPayouts(bytes32 questionId, uint256[] calldata payouts) external {
        bytes32 conditionId = getConditionId(msg.sender, questionId, payouts.length);
        require(preparedOutcomeSlotCounts[conditionId] == payouts.length, "not prepared");

        lastReportQuestionId = questionId;
        delete lastReportedPayouts;
        for (uint256 i = 0; i < payouts.length; i++) {
            lastReportedPayouts.push(payouts[i]);
        }
    }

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
        address,
        address,
        uint256,
        uint256,
        bytes calldata
    ) external pure {}

    function setApprovalForAll(address, bool) external pure {}

    function balanceOf(address, uint256) external pure returns (uint256) {
        return 0;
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
}

contract MarketFactoryTest is Test {
    MockConditionalTokens internal conditionalTokens;
    MockCollateralToken internal collateralToken;
    MarketFactory internal marketFactory;

    function setUp() public {
        conditionalTokens = new MockConditionalTokens();
        collateralToken = new MockCollateralToken();
        marketFactory = new MarketFactory(
            address(conditionalTokens),
            address(collateralToken)
        );

        marketFactory.grantRole(marketFactory.OPERATOR_ROLE(), address(this));
        marketFactory.grantRole(marketFactory.ORACLE_ROLE(), address(this));
    }

    function testCreateBinaryMarketPreparesConditionAndStoresCanonicalTokenIds() public {
        bytes32 questionId = keccak256("will-super-eagles-qualify");
        uint256 endTime = block.timestamp + 7 days;
        address resolver = address(0xBEEF);

        bytes32 conditionId = marketFactory.createBinaryMarket(
            questionId,
            endTime,
            resolver
        );

        assertEq(
            conditionId,
            conditionalTokens.getConditionId(address(marketFactory), questionId, 2)
        );
        assertEq(conditionalTokens.lastPrepareOracle(), address(marketFactory));
        assertEq(conditionalTokens.lastPrepareQuestionId(), questionId);
        assertEq(conditionalTokens.lastPrepareOutcomeSlotCount(), 2);

        IMarketFactory.Market memory market = marketFactory.getMarket(conditionId);
        assertEq(market.questionId, questionId);
        assertEq(uint256(market.marketType), uint256(IMarketFactory.MarketType.Binary));
        assertEq(market.endTime, endTime);
        assertEq(market.oracle, resolver);
        assertEq(market.outcomeCount, 2);
        assertEq(uint256(market.status), uint256(IMarketFactory.MarketStatus.Active));
        assertFalse(market.resolved);

        uint256[] memory tokenIds = marketFactory.getTokenIds(conditionId);
        assertEq(tokenIds.length, 2);

        bytes32 yesCollectionId = conditionalTokens.getCollectionId(bytes32(0), conditionId, 1);
        bytes32 noCollectionId = conditionalTokens.getCollectionId(bytes32(0), conditionId, 2);

        assertEq(
            tokenIds[0],
            conditionalTokens.getPositionId(collateralToken, yesCollectionId)
        );
        assertEq(
            tokenIds[1],
            conditionalTokens.getPositionId(collateralToken, noCollectionId)
        );
    }

    function testCreateBinaryMarketWithMetadataAnchorsHash() public {
        bytes32 questionId = keccak256("btc-up-or-down");
        bytes32 metadataHash = keccak256("btc-up-or-down-metadata");

        bytes32 conditionId = marketFactory.createBinaryMarketWithMetadata(
            questionId,
            block.timestamp + 7 days,
            address(0xBEEF),
            metadataHash
        );

        assertEq(marketFactory.getMarketMetadataHash(conditionId), metadataHash);
    }

    function testCreateMultiOutcomeMarketPreparesConditionAndTokenIds() public {
        bytes32 questionId = keccak256("who-wins-bbnaija");
        uint256 endTime = block.timestamp + 14 days;
        address resolver = address(0xC0FFEE);

        (bytes32 conditionId, uint256[] memory tokenIds) = marketFactory.createMultiOutcomeMarket(
            questionId,
            endTime,
            resolver,
            4
        );

        assertEq(
            conditionId,
            conditionalTokens.getConditionId(address(marketFactory), questionId, 4)
        );
        assertEq(conditionalTokens.lastPrepareOutcomeSlotCount(), 4);
        assertEq(tokenIds.length, 4);

        IMarketFactory.Market memory market = marketFactory.getMarket(conditionId);
        assertEq(uint256(market.marketType), uint256(IMarketFactory.MarketType.MultiOutcome));
        assertEq(market.outcomeCount, 4);
        assertEq(market.oracle, resolver);
    }

    function testCreateNegRiskMarketWithMetadataAnchorsHash() public {
        bytes32 questionId = keccak256("who-wins-afcon");
        bytes32 metadataHash = keccak256("afcon-metadata");

        (bytes32 conditionId, uint256[] memory tokenIds) = marketFactory.createNegRiskMarketWithMetadata(
            questionId,
            block.timestamp + 21 days,
            address(0xABCD),
            5,
            metadataHash
        );

        assertEq(tokenIds.length, 5);
        assertEq(marketFactory.getMarketMetadataHash(conditionId), metadataHash);
        assertEq(
            uint256(marketFactory.getMarket(conditionId).marketType),
            uint256(IMarketFactory.MarketType.NegRisk)
        );
    }

    function testResolveMarketReportsPayoutsToCtf() public {
        bytes32 questionId = keccak256("bbnaija-winner");
        uint256 endTime = block.timestamp + 1 days;

        bytes32 conditionId = marketFactory.createBinaryMarket(
            questionId,
            endTime,
            address(0xCAFE)
        );

        vm.warp(endTime);
        marketFactory.resolveMarket(conditionId, 1);

        assertEq(conditionalTokens.lastReportQuestionId(), questionId);
        assertEq(conditionalTokens.lastReportedPayouts(0), 0);
        assertEq(conditionalTokens.lastReportedPayouts(1), 1);

        IMarketFactory.Market memory market = marketFactory.getMarket(conditionId);
        assertTrue(market.resolved);
        assertEq(market.winningOutcome, 1);
        assertEq(uint256(market.status), uint256(IMarketFactory.MarketStatus.Resolved));
    }

    function testProposeAndFinalizeResolutionAfterDisputeWindow() public {
        bytes32 questionId = keccak256("who-wins-afcon");
        uint256 endTime = block.timestamp + 2 days;

        bytes32 conditionId = marketFactory.createBinaryMarket(
            questionId,
            endTime,
            address(0xABCD)
        );

        vm.warp(endTime);
        marketFactory.proposeResolution(conditionId, 0);

        IMarketFactory.ResolutionProposal memory proposal =
            marketFactory.getResolutionProposal(conditionId);
        assertEq(proposal.proposer, address(this));
        assertEq(proposal.winningOutcome, 0);
        assertFalse(proposal.disputed);
        assertFalse(proposal.finalized);
        assertEq(
            uint256(marketFactory.getMarket(conditionId).status),
            uint256(IMarketFactory.MarketStatus.Closed)
        );

        vm.expectRevert("MarketFactory: dispute window active");
        marketFactory.finalizeResolution(conditionId);

        vm.warp(proposal.disputeDeadline);
        marketFactory.finalizeResolution(conditionId);

        assertTrue(marketFactory.isMarketResolved(conditionId));
        assertEq(conditionalTokens.lastReportQuestionId(), questionId);
        assertEq(conditionalTokens.lastReportedPayouts(0), 1);
        assertEq(conditionalTokens.lastReportedPayouts(1), 0);
    }

    function testDisputeBlocksFinalizationUntilReproposal() public {
        address disputer = address(0xD15E);
        marketFactory.grantRole(marketFactory.OPERATOR_ROLE(), disputer);

        bytes32 conditionId = marketFactory.createBinaryMarket(
            keccak256("bbnaija-finale"),
            block.timestamp + 1 days,
            address(0xFACE)
        );

        vm.warp(block.timestamp + 1 days);
        marketFactory.proposeResolution(conditionId, 1);

        vm.prank(disputer);
        marketFactory.disputeResolution(conditionId);

        IMarketFactory.ResolutionProposal memory proposal =
            marketFactory.getResolutionProposal(conditionId);
        assertTrue(proposal.disputed);

        vm.warp(proposal.disputeDeadline);
        vm.expectRevert("MarketFactory: proposal disputed");
        marketFactory.finalizeResolution(conditionId);

        marketFactory.proposeResolution(conditionId, 0);
        proposal = marketFactory.getResolutionProposal(conditionId);
        assertFalse(proposal.disputed);
        assertEq(proposal.winningOutcome, 0);

        vm.warp(proposal.disputeDeadline);
        marketFactory.finalizeResolution(conditionId);

        IMarketFactory.Market memory market = marketFactory.getMarket(conditionId);
        assertTrue(market.resolved);
        assertEq(market.winningOutcome, 0);
    }

    function testOnlyAdminCanEmergencyResolveMarket() public {
        bytes32 conditionId = marketFactory.createBinaryMarket(
            keccak256("eagles-vs-falcons"),
            block.timestamp + 1 days,
            address(0x1234)
        );

        vm.warp(block.timestamp + 1 days);
        vm.prank(address(0x9999));
        vm.expectRevert("AccessControl: caller is not admin");
        marketFactory.resolveMarket(conditionId, 1);
    }

    function testCreateEventAndGroupedBinaryMarkets() public {
        bytes32 eventId = keccak256("2026-ncaa-tournament-winner");
        bytes32 groupId = keccak256("sports-ncaa");
        bytes32 seriesId = keccak256("march-madness-2026");

        marketFactory.createEvent(eventId, groupId, seriesId, false);
        assertTrue(marketFactory.eventExists(eventId));

        bytes32 michiganQuestionId = keccak256("will-michigan-win-2026-ncaa");
        bytes32 arizonaQuestionId = keccak256("will-arizona-win-2026-ncaa");

        bytes32 michiganConditionId = marketFactory.createBinaryMarketForEvent(
            eventId,
            michiganQuestionId,
            block.timestamp + 10 days,
            address(0x1111)
        );

        bytes32 arizonaConditionId = marketFactory.createBinaryMarketForEvent(
            eventId,
            arizonaQuestionId,
            block.timestamp + 10 days,
            address(0x2222)
        );

        IMarketFactory.MarketEvent memory marketEvent = marketFactory.getEvent(eventId);
        assertEq(marketEvent.groupId, groupId);
        assertEq(marketEvent.seriesId, seriesId);
        assertFalse(marketEvent.negRisk);
        assertTrue(marketEvent.exists);
        assertEq(marketEvent.marketCount, 2);

        bytes32[] memory eventMarkets = marketFactory.getEventMarkets(eventId);
        assertEq(eventMarkets.length, 2);
        assertEq(eventMarkets[0], michiganConditionId);
        assertEq(eventMarkets[1], arizonaConditionId);

        assertEq(marketFactory.getMarketEvent(michiganConditionId), eventId);
        assertEq(marketFactory.getMarketEvent(arizonaConditionId), eventId);
        assertEq(
            uint256(marketFactory.getMarket(michiganConditionId).marketType),
            uint256(IMarketFactory.MarketType.Binary)
        );
    }

    function testCreateEventWithBinaryMarketsBatchCreatesAndLinksMarkets() public {
        bytes32 eventId = keccak256("us-iran-ceasefire-by");
        bytes32[] memory questionIds = new bytes32[](3);
        uint256[] memory endTimes = new uint256[](3);
        address[] memory oracles = new address[](3);

        questionIds[0] = keccak256("us-iran-ceasefire-by-march-31");
        questionIds[1] = keccak256("us-iran-ceasefire-by-april-7");
        questionIds[2] = keccak256("us-iran-ceasefire-by-april-15");

        endTimes[0] = block.timestamp + 1 days;
        endTimes[1] = block.timestamp + 8 days;
        endTimes[2] = block.timestamp + 16 days;

        oracles[0] = address(0xAAA1);
        oracles[1] = address(0xAAA2);
        oracles[2] = address(0xAAA3);

        bytes32[] memory conditionIds = marketFactory.createEventWithBinaryMarkets(
            eventId,
            keccak256("geopolitics-iran"),
            keccak256("ceasefire-series"),
            true,
            questionIds,
            endTimes,
            oracles
        );

        assertEq(conditionIds.length, 3);
        assertTrue(marketFactory.eventExists(eventId));
        assertEq(marketFactory.getEvent(eventId).marketCount, 3);

        bytes32[] memory linkedMarkets = marketFactory.getEventMarkets(eventId);
        assertEq(linkedMarkets.length, 3);
        assertEq(linkedMarkets[0], conditionIds[0]);
        assertEq(linkedMarkets[1], conditionIds[1]);
        assertEq(linkedMarkets[2], conditionIds[2]);

        for (uint256 i = 0; i < conditionIds.length; i++) {
            assertEq(marketFactory.getMarketEvent(conditionIds[i]), eventId);
        }
    }
}
