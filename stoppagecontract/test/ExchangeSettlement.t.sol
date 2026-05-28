// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

import {Exchange} from "../src/exchange/Exchange.sol";
import {IExchange} from "../src/exchange/IExchange.sol";
import {IERC20Minimal} from "../src/interfaces/IERC20Minimal.sol";
import {IConditionalTokens} from "../src/interfaces/IConditionalTokens.sol";
import {MarketFactory} from "../src/market/MarketFactory.sol";

contract SettlementMockCollateralToken is IERC20Minimal {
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

contract SettlementMockConditionalTokens is IConditionalTokens {
    SettlementMockCollateralToken internal immutable collateralTokenContract;

    mapping(bytes32 => uint256) public preparedOutcomeSlotCounts;
    mapping(uint256 => mapping(address => uint256)) public balances;
    mapping(address => mapping(address => bool)) public approvals;

    constructor(address collateralToken) {
        collateralTokenContract = SettlementMockCollateralToken(collateralToken);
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
        require(partition.length == 2, "bad partition");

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
        require(partition.length == 2, "bad partition");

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

contract ExchangeSettlementTest is Test {
    SettlementMockCollateralToken internal collateralToken;
    SettlementMockConditionalTokens internal conditionalTokens;
    MarketFactory internal marketFactory;
    Exchange internal exchange;

    address internal buyer = address(0xB001);
    address internal seller = address(0x5E11);
    address internal yesBuyer = address(0xA11CE);
    address internal noBuyer = address(0xB0B);
    address internal yesSeller = address(0xCAFE);
    address internal noSeller = address(0xD00D);

    bytes32 internal conditionId;

    function setUp() public {
        collateralToken = new SettlementMockCollateralToken();
        conditionalTokens = new SettlementMockConditionalTokens(address(collateralToken));
        marketFactory = new MarketFactory(
            address(conditionalTokens),
            address(collateralToken)
        );
        exchange = new Exchange(
            address(conditionalTokens),
            address(collateralToken)
        );

        marketFactory.grantRole(marketFactory.OPERATOR_ROLE(), address(this));
        exchange.grantRole(exchange.OPERATOR_ROLE(), address(this));
        exchange.setMarketFactory(address(marketFactory));

        conditionId = marketFactory.createBinaryMarket(
            keccak256("will-team-a-win"),
            block.timestamp + 7 days,
            address(0xBEEF)
        );
    }

    function testPreviewBinaryMatchClassifiesDirectMintAndMerge() public view {
        IExchange.MatchLeg memory buyYes = IExchange.MatchLeg({
            side: IExchange.MatchSide.Buy,
            outcomeIndex: 0,
            price: 6_100,
            amount: 10e6
        });
        IExchange.MatchLeg memory sellYes = IExchange.MatchLeg({
            side: IExchange.MatchSide.Sell,
            outcomeIndex: 0,
            price: 6_000,
            amount: 8e6
        });
        IExchange.MatchLeg memory sellYesFull = IExchange.MatchLeg({
            side: IExchange.MatchSide.Sell,
            outcomeIndex: 0,
            price: 6_000,
            amount: 10e6
        });
        IExchange.MatchLeg memory buyNo = IExchange.MatchLeg({
            side: IExchange.MatchSide.Buy,
            outcomeIndex: 1,
            price: 4_200,
            amount: 10e6
        });
        IExchange.MatchLeg memory sellNo = IExchange.MatchLeg({
            side: IExchange.MatchSide.Sell,
            outcomeIndex: 1,
            price: 3_900,
            amount: 10e6
        });

        (IExchange.MatchType directType, uint256 directAmount, uint256 directCollateral) =
            exchange.previewBinaryMatch(conditionId, buyYes, sellYes);
        assertEq(uint256(directType), uint256(IExchange.MatchType.DirectSwap));
        assertEq(directAmount, 8e6);
        assertEq(directCollateral, 0);

        (IExchange.MatchType mintType, uint256 mintAmount, uint256 mintCollateral) =
            exchange.previewBinaryMatch(conditionId, buyYes, buyNo);
        assertEq(uint256(mintType), uint256(IExchange.MatchType.Mint));
        assertEq(mintAmount, 10e6);
        assertEq(mintCollateral, 10e6);

        (IExchange.MatchType mergeType, uint256 mergeAmount, uint256 mergeCollateral) =
            exchange.previewBinaryMatch(conditionId, sellYesFull, sellNo);
        assertEq(uint256(mergeType), uint256(IExchange.MatchType.Merge));
        assertEq(mergeAmount, 10e6);
        assertEq(mergeCollateral, 10e6);
    }

    function testMatchDirectSwapTransfersUsdAndOutcomeTokens() public {
        collateralToken.mint(buyer, 20e6);
        vm.prank(buyer);
        collateralToken.approve(address(exchange), 20e6);

        uint256 yesTokenId = _getTokenId(conditionId, 0);
        conditionalTokens.mintForTest(seller, yesTokenId, 15e6);
        vm.prank(seller);
        conditionalTokens.setApprovalForAll(address(exchange), true);

        exchange.matchDirectSwap(conditionId, 0, buyer, seller, 10e6, 6e6);

        assertEq(collateralToken.balanceOf(buyer), 14e6);
        assertEq(collateralToken.balanceOf(seller), 6e6);
        assertEq(conditionalTokens.balanceOf(buyer, yesTokenId), 10e6);
        assertEq(conditionalTokens.balanceOf(seller, yesTokenId), 5e6);
    }

    function testMatchMintSplitsFreshCollateralIntoYesAndNo() public {
        collateralToken.mint(yesBuyer, 12e6);
        collateralToken.mint(noBuyer, 12e6);

        vm.prank(yesBuyer);
        collateralToken.approve(address(exchange), 12e6);
        vm.prank(noBuyer);
        collateralToken.approve(address(exchange), 12e6);

        exchange.matchMint(conditionId, yesBuyer, 6e6, noBuyer, 4e6, 10e6);

        uint256 yesTokenId = _getTokenId(conditionId, 0);
        uint256 noTokenId = _getTokenId(conditionId, 1);

        assertEq(collateralToken.balanceOf(yesBuyer), 6e6);
        assertEq(collateralToken.balanceOf(noBuyer), 8e6);
        assertEq(collateralToken.balanceOf(address(exchange)), 0);
        assertEq(collateralToken.balanceOf(address(conditionalTokens)), 10e6);
        assertEq(conditionalTokens.balanceOf(yesBuyer, yesTokenId), 10e6);
        assertEq(conditionalTokens.balanceOf(noBuyer, noTokenId), 10e6);
    }

    function testMatchMergeMergesComplementaryTokensBackIntoCollateral() public {
        collateralToken.mint(address(conditionalTokens), 10e6);

        uint256 yesTokenId = _getTokenId(conditionId, 0);
        uint256 noTokenId = _getTokenId(conditionId, 1);

        conditionalTokens.mintForTest(yesSeller, yesTokenId, 10e6);
        conditionalTokens.mintForTest(noSeller, noTokenId, 10e6);

        vm.prank(yesSeller);
        conditionalTokens.setApprovalForAll(address(exchange), true);
        vm.prank(noSeller);
        conditionalTokens.setApprovalForAll(address(exchange), true);

        exchange.matchMerge(conditionId, yesSeller, 6e6, noSeller, 4e6, 10e6);

        assertEq(conditionalTokens.balanceOf(yesSeller, yesTokenId), 0);
        assertEq(conditionalTokens.balanceOf(noSeller, noTokenId), 0);
        assertEq(collateralToken.balanceOf(yesSeller), 6e6);
        assertEq(collateralToken.balanceOf(noSeller), 4e6);
        assertEq(collateralToken.balanceOf(address(exchange)), 0);
        assertEq(collateralToken.balanceOf(address(conditionalTokens)), 0);
    }

    function testMatchDirectSwapSupportsMultiOutcomeMarkets() public {
        (bytes32 multiConditionId,) = marketFactory.createMultiOutcomeMarket(
            keccak256("which-team-wins-group"),
            block.timestamp + 7 days,
            address(0xBEEF),
            4
        );

        collateralToken.mint(buyer, 20e6);
        vm.prank(buyer);
        collateralToken.approve(address(exchange), 20e6);

        uint256 outcomeTwoTokenId = _getTokenId(multiConditionId, 2);
        conditionalTokens.mintForTest(seller, outcomeTwoTokenId, 15e6);
        vm.prank(seller);
        conditionalTokens.setApprovalForAll(address(exchange), true);

        exchange.matchDirectSwap(multiConditionId, 2, buyer, seller, 10e6, 6e6);

        assertEq(collateralToken.balanceOf(buyer), 14e6);
        assertEq(collateralToken.balanceOf(seller), 6e6);
        assertEq(conditionalTokens.balanceOf(buyer, outcomeTwoTokenId), 10e6);
        assertEq(conditionalTokens.balanceOf(seller, outcomeTwoTokenId), 5e6);
    }

    function _getTokenId(bytes32 marketConditionId, uint256 outcomeIndex)
        internal
        view
        returns (uint256)
    {
        bytes32 collectionId = conditionalTokens.getCollectionId(
            bytes32(0),
            marketConditionId,
            uint256(1) << outcomeIndex
        );
        return conditionalTokens.getPositionId(collateralToken, collectionId);
    }
}
