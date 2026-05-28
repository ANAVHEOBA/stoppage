// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

import {Exchange} from "../src/exchange/Exchange.sol";
import {ExchangeV2} from "../src/exchange/ExchangeV2.sol";
import {IExchange} from "../src/exchange/IExchange.sol";
import {IERC1271} from "../src/interfaces/IERC1271.sol";
import {IERC20Minimal} from "../src/interfaces/IERC20Minimal.sol";
import {IConditionalTokens} from "../src/interfaces/IConditionalTokens.sol";
import {LiquidityManager} from "../src/liquidity/LiquidityManager.sol";
import {ILiquidityManager} from "../src/liquidity/ILiquidityManager.sol";
import {MarketFactory} from "../src/market/MarketFactory.sol";

contract ExchangeV2MockCollateralToken is IERC20Minimal {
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

contract ExchangeV2MockConditionalTokens is IConditionalTokens {
    ExchangeV2MockCollateralToken internal immutable collateralTokenContract;

    mapping(bytes32 => uint256) public preparedOutcomeSlotCounts;
    mapping(uint256 => mapping(address => uint256)) public balances;
    mapping(address => mapping(address => bool)) public approvals;

    constructor(address collateralToken) {
        collateralTokenContract = ExchangeV2MockCollateralToken(collateralToken);
    }

    function prepareCondition(address oracle, bytes32 questionId, uint256 outcomeSlotCount) external {
        preparedOutcomeSlotCounts[getConditionId(oracle, questionId, outcomeSlotCount)] = outcomeSlotCount;
    }

    function reportPayouts(bytes32, uint256[] calldata) external pure {
        revert("not implemented");
    }

    function splitPosition(
        IERC20Minimal collateralToken,
        bytes32,
        bytes32 conditionId,
        uint256[] calldata partition,
        uint256 amount
    ) external {
        require(address(collateralToken) == address(collateralTokenContract), "bad collateral");
        require(collateralTokenContract.transferFrom(msg.sender, address(this), amount), "collateral transfer failed");

        for (uint256 i = 0; i < partition.length; i++) {
            uint256 tokenId = getPositionId(collateralToken, getCollectionId(bytes32(0), conditionId, partition[i]));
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
            uint256 tokenId = getPositionId(collateralToken, getCollectionId(bytes32(0), conditionId, partition[i]));
            balances[tokenId][msg.sender] -= amount;
        }

        require(collateralTokenContract.transfer(msg.sender, amount), "collateral payout failed");
    }

    function redeemPositions(IERC20Minimal, bytes32, bytes32, uint256[] calldata) external pure {
        revert("not implemented");
    }

    function safeTransferFrom(address from, address to, uint256 id, uint256 amount, bytes calldata) external {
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

    function getConditionId(address oracle, bytes32 questionId, uint256 outcomeSlotCount)
        public
        pure
        returns (bytes32)
    {
        return keccak256(abi.encodePacked(oracle, questionId, outcomeSlotCount));
    }

    function getCollectionId(bytes32 parentCollectionId, bytes32 conditionId, uint256 indexSet)
        public
        pure
        returns (bytes32)
    {
        return keccak256(abi.encode(parentCollectionId, conditionId, indexSet));
    }

    function getPositionId(IERC20Minimal collateralToken, bytes32 collectionId) public pure returns (uint256) {
        return uint256(keccak256(abi.encode(address(collateralToken), collectionId)));
    }

    function mintForTest(address to, uint256 id, uint256 amount) external {
        balances[id][to] += amount;
    }
}

contract Mock1271Wallet is IERC1271 {
    bytes4 internal constant MAGIC_VALUE = 0x1626ba7e;
    uint256 private constant SECP256K1N_DIV_2 = 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0;

    address public immutable owner;

    constructor(address _owner) {
        owner = _owner;
    }

    function isValidSignature(bytes32 hash, bytes memory signature) external view returns (bytes4) {
        if (_recover(hash, signature) == owner) {
            return MAGIC_VALUE;
        }

        return 0xffffffff;
    }

    function execute(address target, bytes calldata data) external returns (bytes memory result) {
        require(msg.sender == owner, "only owner");

        (bool success, bytes memory response) = target.call(data);
        if (!success) {
            if (response.length == 0) {
                revert("wallet call failed");
            }

            assembly {
                revert(add(response, 32), mload(response))
            }
        }

        return response;
    }

    function _recover(bytes32 digest, bytes memory signature) internal pure returns (address signer) {
        require(signature.length == 65, "Invalid signature length");

        bytes32 r;
        bytes32 s;
        uint8 v;

        assembly {
            r := mload(add(signature, 32))
            s := mload(add(signature, 64))
            v := byte(0, mload(add(signature, 96)))
        }

        if (v < 27) {
            v += 27;
        }

        require(v == 27 || v == 28, "Invalid signature recovery id");
        require(uint256(s) <= SECP256K1N_DIV_2, "Invalid signature s");

        signer = ecrecover(digest, v, r, s);
        require(signer != address(0), "Invalid signature signer");
    }
}

contract ExchangeV2Test is Test {
    uint256 internal constant BUYER_PK = 0xA11CE;
    uint256 internal constant SMART_OWNER_PK = 0xB0B;

    ExchangeV2MockCollateralToken internal collateralToken;
    ExchangeV2MockConditionalTokens internal conditionalTokens;
    MarketFactory internal marketFactory;
    Exchange internal poolExchange;
    ExchangeV2 internal orderbookExchange;
    LiquidityManager internal liquidityManager;
    Mock1271Wallet internal smartWallet;

    address internal buyer;
    address internal smartOwner;

    function setUp() public {
        buyer = vm.addr(BUYER_PK);
        smartOwner = vm.addr(SMART_OWNER_PK);

        collateralToken = new ExchangeV2MockCollateralToken();
        conditionalTokens = new ExchangeV2MockConditionalTokens(address(collateralToken));
        marketFactory = new MarketFactory(address(conditionalTokens), address(collateralToken));
        poolExchange = new Exchange(address(conditionalTokens), address(collateralToken));
        orderbookExchange = new ExchangeV2(address(conditionalTokens), address(collateralToken));
        liquidityManager = new LiquidityManager(address(conditionalTokens), address(collateralToken));
        smartWallet = new Mock1271Wallet(smartOwner);

        marketFactory.grantRole(marketFactory.OPERATOR_ROLE(), address(this));
        marketFactory.grantRole(marketFactory.ORACLE_ROLE(), address(this));

        poolExchange.grantRole(poolExchange.OPERATOR_ROLE(), address(this));
        poolExchange.grantRole(poolExchange.MARKET_MAKER_ROLE(), address(this));
        liquidityManager.grantRole(liquidityManager.MARKET_MAKER_ROLE(), address(this));

        orderbookExchange.grantRole(orderbookExchange.OPERATOR_ROLE(), address(this));

        liquidityManager.setExchange(address(poolExchange));
        liquidityManager.setMarketFactory(address(marketFactory));
        poolExchange.setMarketFactory(address(marketFactory));
        poolExchange.setLiquidityManager(address(liquidityManager));
        orderbookExchange.setMarketFactory(address(marketFactory));
    }

    function testContractWalletMakerCanFillDirectOrderPair() public {
        bytes32 conditionId = _createBinaryMarket(keccak256("smart-wallet-direct-fill"));
        uint256 yesTokenId = _getOutcomeTokenId(conditionId, 0);

        collateralToken.mint(buyer, 20e6);
        vm.prank(buyer);
        collateralToken.approve(address(orderbookExchange), 20e6);

        conditionalTokens.mintForTest(address(smartWallet), yesTokenId, 10e6);
        vm.prank(smartOwner);
        smartWallet.execute(
            address(conditionalTokens),
            abi.encodeCall(IConditionalTokens.setApprovalForAll, (address(orderbookExchange), true))
        );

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
            maker: address(smartWallet),
            conditionId: conditionId,
            outcomeIndex: 0,
            side: IExchange.MatchSide.Sell,
            price: 6_000,
            amount: 10e6,
            expiry: block.timestamp + 1 days,
            salt: 2
        });

        orderbookExchange.fillDirectOrderPair(
            buyOrder,
            _signOrder(BUYER_PK, buyOrder, orderbookExchange),
            sellOrder,
            _signOrder(SMART_OWNER_PK, sellOrder, orderbookExchange),
            4e6,
            6_250
        );

        assertEq(collateralToken.balanceOf(buyer), 17.5e6);
        assertEq(collateralToken.balanceOf(address(smartWallet)), 2.5e6);
        assertEq(conditionalTokens.balanceOf(buyer, yesTokenId), 4e6);
        assertEq(conditionalTokens.balanceOf(address(smartWallet), yesTokenId), 6e6);
    }

    function testContractWalletMakerCanCancelThroughWalletExecution() public {
        bytes32 conditionId = _createBinaryMarket(keccak256("smart-wallet-cancel"));

        IExchange.Order memory sellOrder = IExchange.Order({
            maker: address(smartWallet),
            conditionId: conditionId,
            outcomeIndex: 0,
            side: IExchange.MatchSide.Sell,
            price: 6_000,
            amount: 10e6,
            expiry: block.timestamp + 1 days,
            salt: 3
        });

        vm.prank(smartOwner);
        smartWallet.execute(address(orderbookExchange), abi.encodeCall(IExchange.cancelOrder, (sellOrder)));

        bytes32 orderHash = orderbookExchange.getOrderHash(sellOrder);
        assertTrue(orderbookExchange.cancelledOrders(orderHash));
    }

    function testOrderbookExchangeSharesMarketsWithoutTouchingPoolLiquidity() public {
        bytes32 conditionId = _createBinaryMarket(keccak256("shared-market-registry"));
        uint256 yesTokenId = _getOutcomeTokenId(conditionId, 0);

        collateralToken.mint(address(this), 20e6);
        collateralToken.approve(address(liquidityManager), 20e6);
        liquidityManager.splitAndAddLiquidity(conditionId, 10e6);
        poolExchange.setPrice(conditionId, 0, 5_000);

        uint256 initialPoolLiquidity = poolExchange.getAvailableLiquidity(conditionId, 0);
        ILiquidityManager.LiquidityPosition memory initialPosition =
            liquidityManager.getLiquidityPosition(conditionId, address(this));

        collateralToken.mint(buyer, 20e6);
        vm.prank(buyer);
        collateralToken.approve(address(orderbookExchange), 20e6);

        conditionalTokens.mintForTest(address(smartWallet), yesTokenId, 10e6);
        vm.prank(smartOwner);
        smartWallet.execute(
            address(conditionalTokens),
            abi.encodeCall(IConditionalTokens.setApprovalForAll, (address(orderbookExchange), true))
        );

        IExchange.Order memory buyOrder = IExchange.Order({
            maker: buyer,
            conditionId: conditionId,
            outcomeIndex: 0,
            side: IExchange.MatchSide.Buy,
            price: 6_500,
            amount: 10e6,
            expiry: block.timestamp + 1 days,
            salt: 11
        });

        IExchange.Order memory sellOrder = IExchange.Order({
            maker: address(smartWallet),
            conditionId: conditionId,
            outcomeIndex: 0,
            side: IExchange.MatchSide.Sell,
            price: 6_000,
            amount: 10e6,
            expiry: block.timestamp + 1 days,
            salt: 12
        });

        orderbookExchange.fillDirectOrderPair(
            buyOrder,
            _signOrder(BUYER_PK, buyOrder, orderbookExchange),
            sellOrder,
            _signOrder(SMART_OWNER_PK, sellOrder, orderbookExchange),
            4e6,
            6_250
        );

        ILiquidityManager.LiquidityPosition memory finalPosition =
            liquidityManager.getLiquidityPosition(conditionId, address(this));

        assertEq(orderbookExchange.liquidityManager(), address(0));
        assertEq(poolExchange.getAvailableLiquidity(conditionId, 0), initialPoolLiquidity);
        assertEq(finalPosition.yesAmount, initialPosition.yesAmount);
        assertEq(finalPosition.noAmount, initialPosition.noAmount);
        assertEq(finalPosition.claimableCollateralAmount, initialPosition.claimableCollateralAmount);
    }

    function _createBinaryMarket(bytes32 questionId) internal returns (bytes32 conditionId) {
        conditionId = marketFactory.createBinaryMarket(questionId, block.timestamp + 5 days, address(this));
    }

    function _getOutcomeTokenId(bytes32 conditionId, uint256 outcomeIndex) internal view returns (uint256) {
        bytes32 collectionId = conditionalTokens.getCollectionId(bytes32(0), conditionId, uint256(1) << outcomeIndex);
        return conditionalTokens.getPositionId(collateralToken, collectionId);
    }

    function _signOrder(uint256 signerPrivateKey, IExchange.Order memory order, IExchange exchangeContract)
        internal
        view
        returns (bytes memory)
    {
        bytes32 digest = exchangeContract.getOrderDigest(order);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(signerPrivateKey, digest);
        return abi.encodePacked(r, s, v);
    }
}
