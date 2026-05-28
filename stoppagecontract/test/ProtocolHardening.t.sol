// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

import {Exchange} from "../src/exchange/Exchange.sol";
import {IExchange} from "../src/exchange/IExchange.sol";
import {IERC20Minimal} from "../src/interfaces/IERC20Minimal.sol";
import {IConditionalTokens} from "../src/interfaces/IConditionalTokens.sol";
import {LiquidityManager} from "../src/liquidity/LiquidityManager.sol";
import {ILiquidityManager} from "../src/liquidity/ILiquidityManager.sol";
import {MarketFactory} from "../src/market/MarketFactory.sol";
import {IMarketFactory} from "../src/market/IMarketFactory.sol";
import {Redemption} from "../src/redemption/Redemption.sol";

contract HardeningMockCollateralToken is IERC20Minimal {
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

contract HardeningMockConditionalTokens is IConditionalTokens {
    HardeningMockCollateralToken internal immutable collateralTokenContract;

    mapping(bytes32 => uint256) public preparedOutcomeSlotCounts;
    mapping(bytes32 => uint256) public payoutLengths;
    mapping(bytes32 => mapping(uint256 => uint256)) public reportedPayouts;
    mapping(uint256 => mapping(address => uint256)) public balances;
    mapping(address => mapping(address => bool)) public approvals;

    constructor(address collateralToken) {
        collateralTokenContract = HardeningMockCollateralToken(collateralToken);
    }

    function prepareCondition(
        address oracle,
        bytes32 questionId,
        uint256 outcomeSlotCount
    ) external {
        preparedOutcomeSlotCounts[getConditionId(oracle, questionId, outcomeSlotCount)] = outcomeSlotCount;
    }

    function reportPayouts(bytes32 questionId, uint256[] calldata payouts) external {
        bytes32 conditionId = getConditionId(msg.sender, questionId, payouts.length);
        payoutLengths[conditionId] = payouts.length;

        for (uint256 i = 0; i < payouts.length; i++) {
            reportedPayouts[conditionId][i] = payouts[i];
        }
    }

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
        IERC20Minimal collateralToken,
        bytes32,
        bytes32 conditionId,
        uint256[] calldata indexSets
    ) external {
        require(address(collateralToken) == address(collateralTokenContract), "bad collateral");

        uint256 payoutAmount = 0;
        for (uint256 i = 0; i < indexSets.length; i++) {
            uint256 outcomeIndex = _indexSetToOutcomeIndex(indexSets[i]);
            uint256 tokenId = getPositionId(
                collateralToken,
                getCollectionId(bytes32(0), conditionId, indexSets[i])
            );
            uint256 balance = balances[tokenId][msg.sender];
            if (balance == 0) {
                continue;
            }

            balances[tokenId][msg.sender] = 0;
            payoutAmount += balance * reportedPayouts[conditionId][outcomeIndex];
        }

        if (payoutAmount > 0) {
            require(collateralTokenContract.transfer(msg.sender, payoutAmount), "redeem payout failed");
        }
    }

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

    function _indexSetToOutcomeIndex(uint256 indexSet) internal pure returns (uint256 outcomeIndex) {
        require(indexSet != 0 && (indexSet & (indexSet - 1)) == 0, "invalid index set");

        while (indexSet > 1) {
            indexSet >>= 1;
            outcomeIndex += 1;
        }
    }
}

contract ProtocolHardeningTest is Test {
    uint256 internal constant BUYER_PK = 0xA11CE;
    uint256 internal constant SELLER_PK = 0xB0B;
    uint256 internal constant YES_BUYER_PK = 0xCAFE;
    uint256 internal constant NO_BUYER_PK = 0xD00D;
    uint256 internal constant USER_PK = 0xF00D;

    HardeningMockCollateralToken internal collateralToken;
    HardeningMockConditionalTokens internal conditionalTokens;
    MarketFactory internal marketFactory;
    Exchange internal exchange;
    LiquidityManager internal liquidityManager;
    Redemption internal redemption;

    address internal buyer;
    address internal seller;
    address internal yesBuyer;
    address internal noBuyer;
    address internal user;

    function setUp() public {
        buyer = vm.addr(BUYER_PK);
        seller = vm.addr(SELLER_PK);
        yesBuyer = vm.addr(YES_BUYER_PK);
        noBuyer = vm.addr(NO_BUYER_PK);
        user = vm.addr(USER_PK);

        collateralToken = new HardeningMockCollateralToken();
        conditionalTokens = new HardeningMockConditionalTokens(address(collateralToken));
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
        redemption = new Redemption(
            address(conditionalTokens),
            address(collateralToken),
            address(marketFactory)
        );

        marketFactory.grantRole(marketFactory.OPERATOR_ROLE(), address(this));
        marketFactory.grantRole(marketFactory.ORACLE_ROLE(), address(this));
        exchange.grantRole(exchange.OPERATOR_ROLE(), address(this));
        exchange.grantRole(exchange.MARKET_MAKER_ROLE(), address(this));
        liquidityManager.grantRole(liquidityManager.MARKET_MAKER_ROLE(), address(this));

        liquidityManager.setExchange(address(exchange));
        liquidityManager.setMarketFactory(address(marketFactory));
        exchange.setMarketFactory(address(marketFactory));
        exchange.setLiquidityManager(address(liquidityManager));
    }

    function testSignedDirectOrdersSupportPartialFillsAndCancellation() public {
        bytes32 conditionId = _createBinaryMarket(keccak256("will-monad-win"), address(this));
        uint256 yesTokenId = _getOutcomeTokenId(conditionId, 0);

        collateralToken.mint(buyer, 20e6);
        vm.prank(buyer);
        collateralToken.approve(address(exchange), 20e6);

        conditionalTokens.mintForTest(seller, yesTokenId, 10e6);
        vm.prank(seller);
        conditionalTokens.setApprovalForAll(address(exchange), true);

        IExchange.Order memory buyOrder = IExchange.Order({
            maker: buyer,
            conditionId: conditionId,
            outcomeIndex: 0,
            side: IExchange.MatchSide.Buy,
            price: 6_500,
            amount: 10e6,
            expiry: block.timestamp + 1 days,
            salt: 1
        });

        IExchange.Order memory sellOrder = IExchange.Order({
            maker: seller,
            conditionId: conditionId,
            outcomeIndex: 0,
            side: IExchange.MatchSide.Sell,
            price: 6_000,
            amount: 10e6,
            expiry: block.timestamp + 1 days,
            salt: 2
        });

        bytes memory buySignature = _signOrder(BUYER_PK, buyOrder);
        bytes memory sellSignature = _signOrder(SELLER_PK, sellOrder);

        exchange.fillDirectOrderPair(
            buyOrder,
            buySignature,
            sellOrder,
            sellSignature,
            4e6,
            6_250
        );

        bytes32 buyHash = exchange.getOrderHash(buyOrder);
        bytes32 sellHash = exchange.getOrderHash(sellOrder);

        assertEq(exchange.filledAmounts(buyHash), 4e6);
        assertEq(exchange.filledAmounts(sellHash), 4e6);
        assertEq(exchange.getRemainingAmount(buyHash, buyOrder.amount), 6e6);
        assertEq(collateralToken.balanceOf(buyer), 17.5e6);
        assertEq(collateralToken.balanceOf(seller), 2.5e6);
        assertEq(conditionalTokens.balanceOf(buyer, yesTokenId), 4e6);
        assertEq(conditionalTokens.balanceOf(seller, yesTokenId), 6e6);

        vm.prank(seller);
        exchange.cancelOrder(sellOrder);
        assertTrue(exchange.cancelledOrders(sellHash));

        vm.expectRevert("Order cancelled");
        exchange.fillDirectOrderPair(
            buyOrder,
            buySignature,
            sellOrder,
            sellSignature,
            1e6,
            6_250
        );

        address nonOperator = address(0xBAD);
        vm.prank(nonOperator);
        vm.expectRevert("AccessControl: insufficient permissions");
        exchange.fillDirectOrderPair(
            buyOrder,
            buySignature,
            sellOrder,
            sellSignature,
            1e6,
            6_250
        );
    }

    function testSignedComplementaryOrdersMintAndMerge() public {
        bytes32 conditionId = _createBinaryMarket(keccak256("will-sabi-ship"), address(this));
        uint256 yesTokenId = _getOutcomeTokenId(conditionId, 0);
        uint256 noTokenId = _getOutcomeTokenId(conditionId, 1);

        collateralToken.mint(yesBuyer, 20e6);
        collateralToken.mint(noBuyer, 20e6);

        vm.prank(yesBuyer);
        collateralToken.approve(address(exchange), 20e6);
        vm.prank(noBuyer);
        collateralToken.approve(address(exchange), 20e6);

        IExchange.Order memory yesBuyOrder = IExchange.Order({
            maker: yesBuyer,
            conditionId: conditionId,
            outcomeIndex: 0,
            side: IExchange.MatchSide.Buy,
            price: 6_000,
            amount: 10e6,
            expiry: block.timestamp + 1 days,
            salt: 11
        });

        IExchange.Order memory noBuyOrder = IExchange.Order({
            maker: noBuyer,
            conditionId: conditionId,
            outcomeIndex: 1,
            side: IExchange.MatchSide.Buy,
            price: 4_500,
            amount: 10e6,
            expiry: block.timestamp + 1 days,
            salt: 12
        });

        exchange.fillComplementaryBuyOrders(
            yesBuyOrder,
            _signOrder(YES_BUYER_PK, yesBuyOrder),
            noBuyOrder,
            _signOrder(NO_BUYER_PK, noBuyOrder),
            10e6,
            5_500,
            4_500
        );

        assertEq(collateralToken.balanceOf(yesBuyer), 14.5e6);
        assertEq(collateralToken.balanceOf(noBuyer), 15.5e6);
        assertEq(conditionalTokens.balanceOf(yesBuyer, yesTokenId), 10e6);
        assertEq(conditionalTokens.balanceOf(noBuyer, noTokenId), 10e6);

        vm.prank(yesBuyer);
        conditionalTokens.setApprovalForAll(address(exchange), true);
        vm.prank(noBuyer);
        conditionalTokens.setApprovalForAll(address(exchange), true);

        IExchange.Order memory yesSellOrder = IExchange.Order({
            maker: yesBuyer,
            conditionId: conditionId,
            outcomeIndex: 0,
            side: IExchange.MatchSide.Sell,
            price: 5_200,
            amount: 10e6,
            expiry: block.timestamp + 1 days,
            salt: 21
        });

        IExchange.Order memory noSellOrder = IExchange.Order({
            maker: noBuyer,
            conditionId: conditionId,
            outcomeIndex: 1,
            side: IExchange.MatchSide.Sell,
            price: 4_200,
            amount: 10e6,
            expiry: block.timestamp + 1 days,
            salt: 22
        });

        exchange.fillComplementarySellOrders(
            yesSellOrder,
            _signOrder(YES_BUYER_PK, yesSellOrder),
            noSellOrder,
            _signOrder(NO_BUYER_PK, noSellOrder),
            10e6,
            5_500,
            4_500
        );

        assertEq(collateralToken.balanceOf(yesBuyer), 20e6);
        assertEq(collateralToken.balanceOf(noBuyer), 20e6);
        assertEq(conditionalTokens.balanceOf(yesBuyer, yesTokenId), 0);
        assertEq(conditionalTokens.balanceOf(noBuyer, noTokenId), 0);
    }

    function testLifecycleCreateTradeProposeFinalizeAndRedeem() public {
        address oracle = address(0xBEEF);
        uint256 endTime = block.timestamp + 2 days;
        bytes32 conditionId = marketFactory.createBinaryMarket(
            keccak256("will-team-green-win"),
            endTime,
            oracle
        );

        collateralToken.mint(address(this), 20e6);
        collateralToken.approve(address(liquidityManager), 20e6);
        liquidityManager.splitAndAddLiquidity(conditionId, 10e6);
        exchange.setPrice(conditionId, 0, 5_000);

        collateralToken.mint(user, 5e6);
        vm.prank(user);
        collateralToken.approve(address(exchange), 5e6);

        vm.prank(user);
        uint256 tokensReceived = exchange.buyOutcome(conditionId, 0, 5e6);
        assertEq(tokensReceived, 10e6);

        vm.warp(endTime);
        vm.prank(oracle);
        marketFactory.proposeResolution(conditionId, 0);

        IMarketFactory.ResolutionProposal memory proposal =
            marketFactory.getResolutionProposal(conditionId);
        vm.warp(proposal.disputeDeadline);
        marketFactory.finalizeResolution(conditionId);

        uint256 yesTokenId = _getOutcomeTokenId(conditionId, 0);
        vm.prank(user);
        conditionalTokens.setApprovalForAll(address(redemption), true);

        vm.prank(user);
        uint256 payoutAmount = redemption.redeemWinningOutcome(conditionId);

        assertEq(payoutAmount, 10e6);
        assertEq(collateralToken.balanceOf(user), 10e6);
        assertEq(conditionalTokens.balanceOf(user, yesTokenId), 0);
        assertTrue(marketFactory.isMarketResolved(conditionId));
    }

    function testOnlyLiquidityManagerCanMutateExchangeCustody() public {
        bytes32 conditionId = _createBinaryMarket(keccak256("maker-isolation"), address(this));
        address rogueMaker = address(0xBAD);

        collateralToken.mint(address(this), 20e6);
        collateralToken.approve(address(liquidityManager), 20e6);
        liquidityManager.splitAndAddLiquidity(conditionId, 10e6);

        exchange.grantRole(exchange.MARKET_MAKER_ROLE(), rogueMaker);

        vm.prank(rogueMaker);
        vm.expectRevert("AccessControl: insufficient permissions");
        exchange.releaseLiquidity(conditionId, 0, 1e6, rogueMaker);

        vm.prank(rogueMaker);
        vm.expectRevert("AccessControl: insufficient permissions");
        exchange.addLiquidityTracking(conditionId, 0, 1e6);

        vm.prank(rogueMaker);
        vm.expectRevert("AccessControl: insufficient permissions");
        exchange.removeLiquidityTracking(conditionId, 0, 1e6);

        vm.prank(rogueMaker);
        vm.expectRevert("AccessControl: insufficient permissions");
        exchange.releaseCollateral(conditionId, 1e6, rogueMaker);
    }

    function testPausedClosedAndResolvedMarketsCannotTradeSpot() public {
        uint256 endTime = block.timestamp + 2 days;
        bytes32 conditionId = marketFactory.createBinaryMarket(
            keccak256("inactive-spot-trading"),
            endTime,
            address(this)
        );

        collateralToken.mint(address(this), 20e6);
        collateralToken.approve(address(liquidityManager), 20e6);
        liquidityManager.splitAndAddLiquidity(conditionId, 10e6);
        exchange.setPrice(conditionId, 0, 5_000);

        collateralToken.mint(user, 5e6);
        vm.prank(user);
        collateralToken.approve(address(exchange), 5e6);

        marketFactory.pauseMarket(conditionId);

        vm.prank(user);
        vm.expectRevert("Market not active");
        exchange.buyOutcome(conditionId, 0, 1e6);

        marketFactory.unpauseMarket(conditionId);

        vm.prank(user);
        exchange.buyOutcome(conditionId, 0, 1e6);

        vm.prank(user);
        conditionalTokens.setApprovalForAll(address(exchange), true);

        vm.warp(endTime);
        marketFactory.proposeResolution(conditionId, 0);

        vm.prank(user);
        vm.expectRevert("Market not active");
        exchange.sellOutcome(conditionId, 0, 1e6);

        IMarketFactory.ResolutionProposal memory proposal =
            marketFactory.getResolutionProposal(conditionId);
        vm.warp(proposal.disputeDeadline);
        marketFactory.finalizeResolution(conditionId);

        vm.prank(user);
        vm.expectRevert("Market not active");
        exchange.buyOutcome(conditionId, 0, 1e6);
    }

    function testInactiveMarketsCannotFillSignedOrders() public {
        bytes32 conditionId = _createBinaryMarket(keccak256("inactive-order-fill"), address(this));
        uint256 yesTokenId = _getOutcomeTokenId(conditionId, 0);

        collateralToken.mint(buyer, 20e6);
        vm.prank(buyer);
        collateralToken.approve(address(exchange), 20e6);

        conditionalTokens.mintForTest(seller, yesTokenId, 10e6);
        vm.prank(seller);
        conditionalTokens.setApprovalForAll(address(exchange), true);

        IExchange.Order memory buyOrder = IExchange.Order({
            maker: buyer,
            conditionId: conditionId,
            outcomeIndex: 0,
            side: IExchange.MatchSide.Buy,
            price: 6_500,
            amount: 10e6,
            expiry: block.timestamp + 1 days,
            salt: 101
        });

        IExchange.Order memory sellOrder = IExchange.Order({
            maker: seller,
            conditionId: conditionId,
            outcomeIndex: 0,
            side: IExchange.MatchSide.Sell,
            price: 6_000,
            amount: 10e6,
            expiry: block.timestamp + 1 days,
            salt: 202
        });

        bytes memory buySignature = _signOrder(BUYER_PK, buyOrder);
        bytes memory sellSignature = _signOrder(SELLER_PK, sellOrder);

        marketFactory.pauseMarket(conditionId);

        vm.expectRevert("Market not active");
        exchange.fillDirectOrderPair(
            buyOrder,
            buySignature,
            sellOrder,
            sellSignature,
            1e6,
            6_250
        );
    }

    function testPoolTradesAccrueCollateralAndAllowOneSidedExit() public {
        bytes32 conditionId = _createBinaryMarket(keccak256("lp-accounting"), address(this));
        uint256 noTokenId = _getOutcomeTokenId(conditionId, 1);

        collateralToken.mint(address(this), 20e6);
        collateralToken.approve(address(liquidityManager), 20e6);
        liquidityManager.splitAndAddLiquidity(conditionId, 10e6);
        exchange.setPrice(conditionId, 0, 5_000);

        collateralToken.mint(user, 5e6);
        vm.prank(user);
        collateralToken.approve(address(exchange), 5e6);

        vm.prank(user);
        uint256 tokensReceived = exchange.buyOutcome(conditionId, 0, 2.5e6);
        assertEq(tokensReceived, 5e6);

        ILiquidityManager.LiquidityPosition memory position =
            liquidityManager.getLiquidityPosition(conditionId, address(this));
        assertEq(position.yesAmount, 5e6);
        assertEq(position.noAmount, 10e6);
        assertEq(position.claimableCollateralAmount, 2.5e6);

        ILiquidityManager.LiquidityTotals memory marketTotals =
            liquidityManager.getMarketLiquidity(conditionId);
        assertEq(marketTotals.postedYesTotal, 5e6);
        assertEq(marketTotals.postedNoTotal, 10e6);
        assertEq(marketTotals.claimableCollateralTotal, 2.5e6);

        liquidityManager.withdrawCollateral(conditionId, 1.5e6, address(this));

        position = liquidityManager.getLiquidityPosition(conditionId, address(this));
        assertEq(position.claimableCollateralAmount, 1e6);
        assertEq(collateralToken.balanceOf(address(this)), 11.5e6);

        vm.prank(user);
        conditionalTokens.setApprovalForAll(address(exchange), true);

        vm.warp(block.timestamp + 1 seconds);

        vm.prank(user);
        uint256 usdcReceived = exchange.sellOutcome(conditionId, 0, 2e6);
        assertEq(usdcReceived, 1e6);

        position = liquidityManager.getLiquidityPosition(conditionId, address(this));
        assertEq(position.yesAmount, 7e6);
        assertEq(position.noAmount, 10e6);
        assertEq(position.claimableCollateralAmount, 0);

        marketTotals = liquidityManager.getMarketLiquidity(conditionId);
        assertEq(marketTotals.postedYesTotal, 7e6);
        assertEq(marketTotals.postedNoTotal, 10e6);
        assertEq(marketTotals.claimableCollateralTotal, 0);

        liquidityManager.removeLiquidity(conditionId, 0, 10e6);

        position = liquidityManager.getLiquidityPosition(conditionId, address(this));
        assertEq(position.noAmount, 0);
        assertEq(position.idleNoAmount, 10e6);

        liquidityManager.withdrawInventory(conditionId, 0, 10e6, address(this));
        assertEq(conditionalTokens.balanceOf(address(this), noTokenId), 10e6);
    }

    function testAutoPricingRequotesBinaryPoolAfterUserTrade() public {
        bytes32 conditionId = _createBinaryMarket(keccak256("auto-price-binary"), address(this));

        collateralToken.mint(address(this), 20e6);
        collateralToken.approve(address(liquidityManager), 20e6);
        liquidityManager.splitAndAddLiquidity(conditionId, 10e6);

        exchange.configureAutoPricing(conditionId, true, 1);

        assertEq(exchange.getPrice(conditionId, 0), 5_000);
        assertEq(exchange.getPrice(conditionId, 1), 5_000);

        collateralToken.mint(user, 5e6);
        vm.prank(user);
        collateralToken.approve(address(exchange), 5e6);

        vm.prank(user);
        uint256 tokensReceived = exchange.buyOutcome(conditionId, 0, 2.5e6);
        assertEq(tokensReceived, 5e6);

        uint256 yesPrice = exchange.getPrice(conditionId, 0);
        uint256 noPrice = exchange.getPrice(conditionId, 1);
        assertGt(yesPrice, 5_000);
        assertLt(noPrice, 5_000);
        assertEq(yesPrice + noPrice, 10_000);

        (uint256 lastTradePrice, uint256 tradeTimestamp) = exchange.getLastTradePrice(conditionId, 0);
        assertEq(lastTradePrice, 5_000);
        assertGt(tradeTimestamp, 0);

        IExchange.PriceInfo memory yesInfo = exchange.getPriceInfo(conditionId, 0);
        assertEq(yesInfo.price, yesPrice);
        assertEq(yesInfo.available, 5e6);
        assertGt(yesInfo.timestamp, 0);
    }

    function testPoolTradesAreAllocatedAcrossMultipleProviders() public {
        bytes32 conditionId = _createBinaryMarket(keccak256("multi-lp-pool"), address(this));
        address makerTwo = address(0xBEEF2);

        liquidityManager.grantRole(liquidityManager.MARKET_MAKER_ROLE(), makerTwo);

        collateralToken.mint(address(this), 20e6);
        collateralToken.mint(makerTwo, 20e6);

        collateralToken.approve(address(liquidityManager), 20e6);
        vm.prank(makerTwo);
        collateralToken.approve(address(liquidityManager), 20e6);

        liquidityManager.splitAndAddLiquidity(conditionId, 10e6);
        vm.prank(makerTwo);
        liquidityManager.splitAndAddLiquidity(conditionId, 10e6);

        exchange.setPrice(conditionId, 0, 5_000);

        collateralToken.mint(user, 5e6);
        vm.prank(user);
        collateralToken.approve(address(exchange), 5e6);

        vm.prank(user);
        uint256 tokensReceived = exchange.buyOutcome(conditionId, 0, 5e6);
        assertEq(tokensReceived, 10e6);

        ILiquidityManager.LiquidityPosition memory makerOnePosition =
            liquidityManager.getLiquidityPosition(conditionId, address(this));
        ILiquidityManager.LiquidityPosition memory makerTwoPosition =
            liquidityManager.getLiquidityPosition(conditionId, makerTwo);

        assertEq(makerOnePosition.yesAmount, 5e6);
        assertEq(makerTwoPosition.yesAmount, 5e6);
        assertEq(makerOnePosition.noAmount, 10e6);
        assertEq(makerTwoPosition.noAmount, 10e6);
        assertEq(makerOnePosition.claimableCollateralAmount, 2.5e6);
        assertEq(makerTwoPosition.claimableCollateralAmount, 2.5e6);

        vm.prank(user);
        conditionalTokens.setApprovalForAll(address(exchange), true);
        vm.warp(block.timestamp + 1 seconds);

        vm.prank(user);
        uint256 usdcReceived = exchange.sellOutcome(conditionId, 0, 4e6);
        assertEq(usdcReceived, 2e6);

        makerOnePosition = liquidityManager.getLiquidityPosition(conditionId, address(this));
        makerTwoPosition = liquidityManager.getLiquidityPosition(conditionId, makerTwo);

        assertEq(makerOnePosition.yesAmount, 7e6);
        assertEq(makerTwoPosition.yesAmount, 7e6);
        assertEq(makerOnePosition.claimableCollateralAmount, 1.5e6);
        assertEq(makerTwoPosition.claimableCollateralAmount, 1.5e6);
    }

    function testAutoPricingRequotesMultiOutcomePoolAfterUserTrade() public {
        (bytes32 conditionId,) = marketFactory.createMultiOutcomeMarket(
            keccak256("auto-price-group-winner"),
            block.timestamp + 5 days,
            address(this),
            4
        );

        collateralToken.mint(address(this), 20e6);
        collateralToken.approve(address(liquidityManager), 20e6);
        liquidityManager.splitAndAddLiquidityMultiOutcome(conditionId, 10e6);

        exchange.configureAutoPricing(conditionId, true, 1);

        for (uint256 i = 0; i < 4; i++) {
            assertEq(exchange.getPrice(conditionId, i), 2_500);
        }

        collateralToken.mint(user, 2e6);
        vm.prank(user);
        collateralToken.approve(address(exchange), 2e6);

        vm.prank(user);
        uint256 tokensReceived = exchange.buyOutcome(conditionId, 2, 1e6);
        assertEq(tokensReceived, 4e6);

        uint256 boughtOutcomePrice = exchange.getPrice(conditionId, 2);
        assertGt(boughtOutcomePrice, 2_500);
        assertEq(
            exchange.getPrice(conditionId, 0)
                + exchange.getPrice(conditionId, 1)
                + exchange.getPrice(conditionId, 2)
                + exchange.getPrice(conditionId, 3),
            10_000
        );

        (uint256 lastTradePrice, uint256 tradeTimestamp) = exchange.getLastTradePrice(conditionId, 2);
        assertEq(lastTradePrice, 2_500);
        assertGt(tradeTimestamp, 0);
    }

    function testMultiOutcomePoolTradesAccrueCollateralAndSupportOutcomeSpecificExit() public {
        (bytes32 conditionId,) = marketFactory.createMultiOutcomeMarket(
            keccak256("group-winner-ladder"),
            block.timestamp + 5 days,
            address(this),
            4
        );
        uint256 outcomeIndex = 2;
        uint256 outcomeTokenId = _getOutcomeTokenId(conditionId, outcomeIndex);

        collateralToken.mint(address(this), 20e6);
        collateralToken.approve(address(liquidityManager), 20e6);
        liquidityManager.splitAndAddLiquidityMultiOutcome(conditionId, 10e6);

        for (uint256 i = 0; i < 4; i++) {
            ILiquidityManager.OutcomeLiquidity memory outcomeLiquidity =
                liquidityManager.getOutcomeLiquidity(conditionId, i);
            assertEq(outcomeLiquidity.idleAmount, 0);
            assertEq(outcomeLiquidity.postedAmount, 10e6);
            assertEq(exchange.getAvailableLiquidity(conditionId, i), 10e6);
        }

        exchange.setPrice(conditionId, outcomeIndex, 4_000);

        collateralToken.mint(user, 6e6);
        vm.prank(user);
        collateralToken.approve(address(exchange), 6e6);

        vm.prank(user);
        uint256 tokensReceived = exchange.buyOutcome(conditionId, outcomeIndex, 4e6);
        assertEq(tokensReceived, 10e6);

        ILiquidityManager.OutcomeLiquidity memory makerOutcome =
            liquidityManager.getOutcomePosition(conditionId, address(this), outcomeIndex);
        assertEq(makerOutcome.idleAmount, 0);
        assertEq(makerOutcome.postedAmount, 0);
        assertEq(exchange.getAvailableLiquidity(conditionId, outcomeIndex), 0);

        ILiquidityManager.LiquidityPosition memory makerPosition =
            liquidityManager.getLiquidityPosition(conditionId, address(this));
        assertEq(makerPosition.claimableCollateralAmount, 4e6);

        vm.prank(user);
        conditionalTokens.setApprovalForAll(address(exchange), true);
        vm.warp(block.timestamp + 1 seconds);

        vm.prank(user);
        uint256 usdcReceived = exchange.sellOutcome(conditionId, outcomeIndex, 5e6);
        assertEq(usdcReceived, 2e6);

        makerOutcome = liquidityManager.getOutcomePosition(conditionId, address(this), outcomeIndex);
        assertEq(makerOutcome.idleAmount, 0);
        assertEq(makerOutcome.postedAmount, 5e6);
        assertEq(exchange.getAvailableLiquidity(conditionId, outcomeIndex), 5e6);

        makerPosition = liquidityManager.getLiquidityPosition(conditionId, address(this));
        assertEq(makerPosition.claimableCollateralAmount, 2e6);

        liquidityManager.removeOutcomeLiquidity(conditionId, outcomeIndex, 5e6);
        makerOutcome = liquidityManager.getOutcomePosition(conditionId, address(this), outcomeIndex);
        assertEq(makerOutcome.idleAmount, 5e6);
        assertEq(makerOutcome.postedAmount, 0);

        liquidityManager.withdrawOutcomeInventory(conditionId, outcomeIndex, 5e6, address(this));
        assertEq(conditionalTokens.balanceOf(address(this), outcomeTokenId), 5e6);
    }

    function testStandaloneMultiOutcomeAndNegRiskMarketCreationAreEnabled() public {
        (bytes32 multiConditionId, uint256[] memory multiTokenIds) = marketFactory.createMultiOutcomeMarket(
            keccak256("btc-price-range"),
            block.timestamp + 2 days,
            address(this),
            5
        );
        (bytes32 negRiskConditionId, uint256[] memory negRiskTokenIds) = marketFactory.createNegRiskMarket(
            keccak256("presidential-winner"),
            block.timestamp + 2 days,
            address(this),
            5
        );

        assertEq(multiTokenIds.length, 5);
        assertEq(negRiskTokenIds.length, 5);
        assertEq(
            uint256(marketFactory.getMarket(multiConditionId).marketType),
            uint256(IMarketFactory.MarketType.MultiOutcome)
        );
        assertEq(
            uint256(marketFactory.getMarket(negRiskConditionId).marketType),
            uint256(IMarketFactory.MarketType.NegRisk)
        );
    }

    function _createBinaryMarket(bytes32 questionId, address oracle)
        internal
        returns (bytes32 conditionId)
    {
        conditionId = marketFactory.createBinaryMarket(
            questionId,
            block.timestamp + 5 days,
            oracle
        );
    }

    function _getOutcomeTokenId(bytes32 conditionId, uint256 outcomeIndex)
        internal
        view
        returns (uint256)
    {
        bytes32 collectionId = conditionalTokens.getCollectionId(
            bytes32(0),
            conditionId,
            uint256(1) << outcomeIndex
        );
        return conditionalTokens.getPositionId(collateralToken, collectionId);
    }

    function _signOrder(uint256 signerPrivateKey, IExchange.Order memory order)
        internal
        view
        returns (bytes memory)
    {
        bytes32 digest = exchange.getOrderDigest(order);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(signerPrivateKey, digest);
        return abi.encodePacked(r, s, v);
    }
}
