// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

import {Exchange} from "../src/exchange/Exchange.sol";
import {IERC20Minimal} from "../src/interfaces/IERC20Minimal.sol";
import {IConditionalTokens} from "../src/interfaces/IConditionalTokens.sol";
import {LiquidityManager} from "../src/liquidity/LiquidityManager.sol";
import {ILiquidityManager} from "../src/liquidity/ILiquidityManager.sol";
import {MarketFactory} from "../src/market/MarketFactory.sol";

contract LiquidityMockCollateralToken is IERC20Minimal {
    mapping(address => uint256) public balances;
    mapping(address => mapping(address => uint256)) public allowances;

    function mint(address to, uint256 amount) external {
        balances[to] += amount;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        balances[msg.sender] -= amount;
        balances[to] += amount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowances[from][msg.sender];
        require(allowed >= amount, "insufficient allowance");

        allowances[from][msg.sender] = allowed - amount;
        balances[from] -= amount;
        balances[to] += amount;
        return true;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowances[msg.sender][spender] = amount;
        return true;
    }

    function balanceOf(address account) external view returns (uint256) {
        return balances[account];
    }
}

contract LiquidityMockConditionalTokens is IConditionalTokens {
    LiquidityMockCollateralToken internal immutable collateralTokenContract;

    mapping(bytes32 => uint256) public preparedOutcomeSlotCounts;
    mapping(uint256 => mapping(address => uint256)) public balances;
    mapping(address => mapping(address => bool)) public approvals;

    constructor(address collateralToken) {
        collateralTokenContract = LiquidityMockCollateralToken(collateralToken);
    }

    function prepareCondition(
        address oracle,
        bytes32 questionId,
        uint256 outcomeSlotCount
    ) external {
        preparedOutcomeSlotCounts[getConditionId(oracle, questionId, outcomeSlotCount)] = outcomeSlotCount;
    }

    function reportPayouts(bytes32, uint256[] calldata) external pure {}

    function splitPosition(
        IERC20Minimal collateralToken,
        bytes32,
        bytes32 conditionId,
        uint256[] calldata partition,
        uint256 amount
    ) external {
        require(address(collateralToken) == address(collateralTokenContract), "bad collateral");
        require(
            collateralTokenContract.transferFrom(msg.sender, address(this), amount),
            "collateral transfer failed"
        );

        for (uint256 i = 0; i < partition.length; i++) {
            uint256 tokenId = getPositionId(
                collateralToken,
                getCollectionId(bytes32(0), conditionId, partition[i])
            );
            balances[tokenId][msg.sender] += amount;
        }
    }

    function mergePositions(
        IERC20Minimal collateralToken,
        bytes32,
        bytes32 conditionId,
        uint256[] calldata partition,
        uint256 amount
    ) external {
        require(address(collateralToken) == address(collateralTokenContract), "bad collateral");

        for (uint256 i = 0; i < partition.length; i++) {
            uint256 tokenId = getPositionId(
                collateralToken,
                getCollectionId(bytes32(0), conditionId, partition[i])
            );
            balances[tokenId][msg.sender] -= amount;
        }

        require(collateralTokenContract.transfer(msg.sender, amount), "collateral payout failed");
    }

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
    ) public pure returns (bytes32) {
        return keccak256(abi.encode(parentCollectionId, conditionId, indexSet));
    }

    function getPositionId(
        IERC20Minimal collateralToken,
        bytes32 collectionId
    ) public pure returns (uint256) {
        return uint256(keccak256(abi.encode(address(collateralToken), collectionId)));
    }

    function mintForTest(address to, uint256 id, uint256 amount) external {
        balances[id][to] += amount;
    }
}

contract LiquidityManagerTest is Test {
    LiquidityMockCollateralToken internal collateralToken;
    LiquidityMockConditionalTokens internal conditionalTokens;
    MarketFactory internal marketFactory;
    Exchange internal exchange;
    LiquidityManager internal liquidityManager;

    bytes32 internal eventId;
    bytes32 internal marketA;
    bytes32 internal marketB;
    bytes32 internal ladderMarket;

    function setUp() public {
        collateralToken = new LiquidityMockCollateralToken();
        conditionalTokens = new LiquidityMockConditionalTokens(address(collateralToken));
        marketFactory = new MarketFactory(
            address(conditionalTokens),
            address(collateralToken)
        );
        exchange = new Exchange(
            address(conditionalTokens),
            address(collateralToken)
        );
        liquidityManager = new LiquidityManager(
            address(conditionalTokens),
            address(collateralToken)
        );

        marketFactory.grantRole(marketFactory.OPERATOR_ROLE(), address(this));
        liquidityManager.grantRole(liquidityManager.MARKET_MAKER_ROLE(), address(this));

        liquidityManager.setExchange(address(exchange));
        liquidityManager.setMarketFactory(address(marketFactory));
        exchange.setMarketFactory(address(marketFactory));
        exchange.setLiquidityManager(address(liquidityManager));

        eventId = keccak256("afcon-2026-winner");

        bytes32[] memory questionIds = new bytes32[](2);
        uint256[] memory endTimes = new uint256[](2);
        address[] memory oracles = new address[](2);

        questionIds[0] = keccak256("will-nigeria-win-afcon-2026");
        questionIds[1] = keccak256("will-senegal-win-afcon-2026");
        endTimes[0] = block.timestamp + 10 days;
        endTimes[1] = block.timestamp + 10 days;
        oracles[0] = address(0x101);
        oracles[1] = address(0x202);

        bytes32[] memory markets = marketFactory.createEventWithBinaryMarkets(
            eventId,
            keccak256("sports-football"),
            keccak256("afcon-2026"),
            true,
            questionIds,
            endTimes,
            oracles
        );

        marketA = markets[0];
        marketB = markets[1];
        (ladderMarket,) = marketFactory.createMultiOutcomeMarket(
            keccak256("which-team-wins-group-stage"),
            block.timestamp + 14 days,
            address(0x303),
            4
        );
    }

    function testSplitAndAddLiquidityPostsMakerInventoryToExchange() public {
        collateralToken.mint(address(this), 20e6);
        collateralToken.approve(address(liquidityManager), 20e6);

        liquidityManager.splitAndAddLiquidity(marketA, 10e6);

        ILiquidityManager.LiquidityPosition memory position =
            liquidityManager.getLiquidityPosition(marketA, address(this));
        assertEq(position.yesAmount, 10e6);
        assertEq(position.noAmount, 10e6);
        assertEq(position.idleYesAmount, 0);
        assertEq(position.idleNoAmount, 0);
        assertEq(position.collateralAmount, 10e6);

        assertEq(exchange.getAvailableLiquidity(marketA, 0), 10e6);
        assertEq(exchange.getAvailableLiquidity(marketA, 1), 10e6);

        ILiquidityManager.LiquidityTotals memory marketTotals =
            liquidityManager.getMarketLiquidity(marketA);
        assertEq(marketTotals.postedYesTotal, 10e6);
        assertEq(marketTotals.postedNoTotal, 10e6);
        assertEq(marketTotals.idleYesTotal, 0);
        assertEq(marketTotals.idleNoTotal, 0);

        ILiquidityManager.LiquidityTotals memory eventTotals =
            liquidityManager.getEventLiquidity(eventId);
        assertEq(eventTotals.postedYesTotal, 10e6);
        assertEq(eventTotals.postedNoTotal, 10e6);
    }

    function testBatchAddAndRemoveLiquidityAcrossGroupedMarkets() public {
        collateralToken.mint(address(this), 30e6);
        collateralToken.approve(address(liquidityManager), 30e6);

        liquidityManager.splitPosition(marketA, 8e6);
        liquidityManager.splitPosition(marketB, 6e6);

        bytes32[] memory conditionIds = new bytes32[](2);
        uint256[] memory yesAmounts = new uint256[](2);
        uint256[] memory noAmounts = new uint256[](2);

        conditionIds[0] = marketA;
        conditionIds[1] = marketB;
        yesAmounts[0] = 8e6;
        yesAmounts[1] = 6e6;
        noAmounts[0] = 8e6;
        noAmounts[1] = 6e6;

        liquidityManager.batchAddLiquidity(eventId, conditionIds, yesAmounts, noAmounts);

        ILiquidityManager.LiquidityTotals memory eventTotals =
            liquidityManager.getEventLiquidity(eventId);
        assertEq(eventTotals.postedYesTotal, 14e6);
        assertEq(eventTotals.postedNoTotal, 14e6);
        assertEq(eventTotals.idleYesTotal, 0);
        assertEq(eventTotals.idleNoTotal, 0);

        yesAmounts[0] = 3e6;
        yesAmounts[1] = 2e6;
        noAmounts[0] = 3e6;
        noAmounts[1] = 2e6;

        liquidityManager.batchRemoveLiquidity(eventId, conditionIds, yesAmounts, noAmounts);

        eventTotals = liquidityManager.getEventLiquidity(eventId);
        assertEq(eventTotals.postedYesTotal, 9e6);
        assertEq(eventTotals.postedNoTotal, 9e6);
        assertEq(eventTotals.idleYesTotal, 5e6);
        assertEq(eventTotals.idleNoTotal, 5e6);

        ILiquidityManager.LiquidityPosition memory positionA =
            liquidityManager.getLiquidityPosition(marketA, address(this));
        assertEq(positionA.yesAmount, 5e6);
        assertEq(positionA.noAmount, 5e6);
        assertEq(positionA.idleYesAmount, 3e6);
        assertEq(positionA.idleNoAmount, 3e6);
    }

    function testRemoveAndMergeLiquidityReturnsCollateralToMaker() public {
        collateralToken.mint(address(this), 20e6);
        collateralToken.approve(address(liquidityManager), 20e6);

        liquidityManager.splitAndAddLiquidity(marketA, 10e6);
        liquidityManager.removeAndMergeLiquidity(marketA, 10e6);

        ILiquidityManager.LiquidityPosition memory position =
            liquidityManager.getLiquidityPosition(marketA, address(this));
        assertEq(position.yesAmount, 0);
        assertEq(position.noAmount, 0);
        assertEq(position.idleYesAmount, 0);
        assertEq(position.idleNoAmount, 0);
        assertEq(position.collateralAmount, 0);
        assertFalse(position.active);

        assertEq(exchange.getAvailableLiquidity(marketA, 0), 0);
        assertEq(exchange.getAvailableLiquidity(marketA, 1), 0);
        assertEq(collateralToken.balanceOf(address(this)), 20e6);
    }

    function testSplitAndAddLiquidityMultiOutcomeTracksOutcomeBalances() public {
        collateralToken.mint(address(this), 10e6);
        collateralToken.approve(address(liquidityManager), 10e6);

        liquidityManager.splitAndAddLiquidityMultiOutcome(ladderMarket, 5e6);

        for (uint256 i = 0; i < 4; i++) {
            ILiquidityManager.OutcomeLiquidity memory makerLiquidity =
                liquidityManager.getOutcomePosition(ladderMarket, address(this), i);
            ILiquidityManager.OutcomeLiquidity memory marketLiquidity =
                liquidityManager.getOutcomeLiquidity(ladderMarket, i);

            assertEq(makerLiquidity.idleAmount, 0);
            assertEq(makerLiquidity.postedAmount, 5e6);
            assertEq(marketLiquidity.idleAmount, 0);
            assertEq(marketLiquidity.postedAmount, 5e6);
            assertEq(exchange.getAvailableLiquidity(ladderMarket, i), 5e6);
        }

        liquidityManager.removeOutcomeLiquidity(ladderMarket, 2, 2e6);

        ILiquidityManager.OutcomeLiquidity memory outcomeTwoLiquidity =
            liquidityManager.getOutcomePosition(ladderMarket, address(this), 2);
        assertEq(outcomeTwoLiquidity.idleAmount, 2e6);
        assertEq(outcomeTwoLiquidity.postedAmount, 3e6);
        assertEq(exchange.getAvailableLiquidity(ladderMarket, 2), 3e6);
    }
}
