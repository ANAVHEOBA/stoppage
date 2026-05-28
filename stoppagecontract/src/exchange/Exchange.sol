// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../access/AccessControl.sol";
import "../guards/TradingGuards.sol";
import "../guards/SecurityGuards.sol";
import "../interfaces/IConditionalTokens.sol";
import "../interfaces/IERC20Minimal.sol";
import "../liquidity/ILiquidityManager.sol";
import "../market/IMarketFactory.sol";
import "../utils/ERC1155Holder.sol";
import "./IExchange.sol";

/**
 * @title Exchange
 * @notice Handles buying and selling of outcome tokens
 * @dev Uses fixed pricing model (can be upgraded to AMM later)
 */
contract Exchange is AccessControl, TradingGuards, SecurityGuards, ERC1155Holder, IExchange {
    // Gnosis Conditional Tokens contract
    address public immutable conditionalTokens;

    // Collateral token (USDC)
    address public immutable collateralToken;

    // Optional registry used to enforce binary-market settlement paths.
    address public marketFactory;

    // Optional liquidity manager allowed to pull posted inventory.
    address public liquidityManager;

    // Fixed prices per outcome: conditionId => outcomeIndex => price (in basis points, 6500 = 65%)
    mapping(bytes32 => mapping(uint256 => uint256)) private _prices;
    mapping(bytes32 => mapping(uint256 => uint256)) private _priceUpdatedAt;

    // Liquidity tracking: conditionId => outcomeIndex => available amount
    mapping(bytes32 => mapping(uint256 => uint256)) private _liquidity;

    // Optional auto-pricing derived from remaining pool inventory.
    mapping(bytes32 => bool) private _autoPricingEnabled;
    mapping(bytes32 => uint256) private _autoPricingVirtualLiquidity;

    // Last executed trade price per outcome.
    mapping(bytes32 => mapping(uint256 => uint256)) private _lastTradePrices;
    mapping(bytes32 => mapping(uint256 => uint256)) private _lastTradeTimestamps;

    // Signed order fill tracking
    mapping(bytes32 => uint256) public override filledAmounts;
    mapping(bytes32 => bool) public override cancelledOrders;

    uint256 private immutable _initialChainId;
    bytes32 private immutable _initialDomainSeparator;

    bytes32 private constant _EIP712_DOMAIN_TYPEHASH =
        keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");
    bytes32 private constant _ORDER_TYPEHASH = keccak256(
        "Order(address maker,bytes32 conditionId,uint256 outcomeIndex,uint8 side,uint256 price,uint256 amount,uint256 expiry,uint256 salt)"
    );
    bytes32 private constant _NAME_HASH = keccak256("Sabi Exchange");
    bytes32 private constant _VERSION_HASH = keccak256("1");
    uint256 private constant _SECP256K1N_DIV_2 = 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0;

    constructor(address _conditionalTokens, address _collateralToken) {
        require(_conditionalTokens != address(0), "Invalid CTF address");
        require(_collateralToken != address(0), "Invalid collateral address");

        conditionalTokens = _conditionalTokens;
        collateralToken = _collateralToken;
        _initialChainId = block.chainid;
        _initialDomainSeparator = _computeDomainSeparator();
    }

    /**
     * @notice Set the market factory registry
     * @param _marketFactory The market factory address
     */
    function setMarketFactory(address _marketFactory) external onlyAdmin {
        require(_marketFactory != address(0), "Invalid market factory");
        marketFactory = _marketFactory;

        emit MarketFactoryUpdated(_marketFactory);
    }

    /**
     * @notice Set the liquidity manager allowed to release posted inventory.
     * @param _liquidityManager The liquidity manager address
     */
    function setLiquidityManager(address _liquidityManager) external onlyAdmin {
        require(_liquidityManager != address(0), "Invalid liquidity manager");
        liquidityManager = _liquidityManager;

        emit LiquidityManagerUpdated(_liquidityManager);
    }

    function DOMAIN_SEPARATOR() public view returns (bytes32) {
        if (block.chainid == _initialChainId) {
            return _initialDomainSeparator;
        }

        return _computeDomainSeparator();
    }

    /**
     * @notice Set price for an outcome
     * @param conditionId The condition ID
     * @param outcomeIndex The outcome index (0 for YES, 1 for NO)
     * @param price Price in basis points (6500 = 65%)
     */
    function setPrice(bytes32 conditionId, uint256 outcomeIndex, uint256 price) external onlyRole(MARKET_MAKER_ROLE) {
        require(price > 0 && price < 10000, "Invalid price");
        _setOutcomePrice(conditionId, outcomeIndex, price);
    }

    function configureAutoPricing(
        bytes32 conditionId,
        bool enabled,
        uint256 virtualLiquidity
    ) external override onlyRole(MARKET_MAKER_ROLE) {
        _requireOutcomeCount(conditionId);

        if (enabled) {
            require(virtualLiquidity > 0, "Virtual liquidity required");
        }

        _autoPricingEnabled[conditionId] = enabled;
        _autoPricingVirtualLiquidity[conditionId] = virtualLiquidity;

        emit AutoPricingConfigured(conditionId, enabled, virtualLiquidity);

        if (enabled) {
            _syncAutoPrices(conditionId);
        }
    }

    /**
     * @notice Buy outcome tokens with USDC
     * @param conditionId The condition ID
     * @param outcomeIndex The outcome index (0 for YES, 1 for NO)
     * @param usdcAmount Amount of USDC to spend
     * @return tokensReceived Amount of outcome tokens received
     */
    function buyOutcome(bytes32 conditionId, uint256 outcomeIndex, uint256 usdcAmount)
        external
        override
        whenNotPaused
        nonReentrant
        validTradeAmount(usdcAmount)
        rateLimited
        nonZeroAmount(usdcAmount)
        returns (uint256 tokensReceived)
    {
        _requireMarketActive(conditionId);
        _requireValidOutcome(conditionId, outcomeIndex);

        uint256 price = _prices[conditionId][outcomeIndex];
        require(price > 0, "Price not set");

        // Calculate tokens: (usdcAmount * 10000) / price
        // Example: $10 at 65% = (10 * 10000) / 6500 = 15.38 tokens
        tokensReceived = (usdcAmount * 10000) / price;

        require(tokensReceived <= _liquidity[conditionId][outcomeIndex], "Insufficient liquidity");

        // Transfer USDC from buyer
        require(
            IERC20Minimal(collateralToken).transferFrom(msg.sender, address(this), usdcAmount), "USDC transfer failed"
        );

        // Update liquidity
        _liquidity[conditionId][outcomeIndex] -= tokensReceived;

        if (liquidityManager != address(0)) {
            ILiquidityManager(liquidityManager).recordTrade(conditionId, outcomeIndex, tokensReceived, usdcAmount, true);
        }

        _recordLastTrade(conditionId, outcomeIndex, price, tokensReceived, usdcAmount);
        _syncAutoPrices(conditionId);

        // Get token ID
        uint256 tokenId = _getTokenId(conditionId, outcomeIndex);

        // Transfer outcome tokens to buyer
        IConditionalTokens(conditionalTokens).safeTransferFrom(address(this), msg.sender, tokenId, tokensReceived, "");

        emit OutcomePurchased(msg.sender, conditionId, outcomeIndex, tokensReceived, usdcAmount);

        return tokensReceived;
    }

    /**
     * @notice Sell outcome tokens for USDC
     * @param conditionId The condition ID
     * @param outcomeIndex The outcome index (0 for YES, 1 for NO)
     * @param tokenAmount Amount of outcome tokens to sell
     * @return usdcReceived Amount of USDC received
     */
    function sellOutcome(bytes32 conditionId, uint256 outcomeIndex, uint256 tokenAmount)
        external
        override
        whenNotPaused
        nonReentrant
        rateLimited
        nonZeroAmount(tokenAmount)
        returns (uint256 usdcReceived)
    {
        _requireMarketActive(conditionId);
        _requireValidOutcome(conditionId, outcomeIndex);

        uint256 price = _prices[conditionId][outcomeIndex];
        require(price > 0, "Price not set");

        // Calculate USDC: (tokenAmount * price) / 10000
        // Example: 15 tokens at 65% = (15 * 6500) / 10000 = 9.75 USDC
        usdcReceived = (tokenAmount * price) / 10000;

        require(usdcReceived >= minTradeAmount, "Trade amount too small");
        require(usdcReceived <= maxTradeAmount, "Trade amount too large");

        // Get token ID
        uint256 tokenId = _getTokenId(conditionId, outcomeIndex);

        // Transfer outcome tokens from seller
        IConditionalTokens(conditionalTokens).safeTransferFrom(msg.sender, address(this), tokenId, tokenAmount, "");

        // Update liquidity
        _liquidity[conditionId][outcomeIndex] += tokenAmount;

        if (liquidityManager != address(0)) {
            ILiquidityManager(liquidityManager).recordTrade(conditionId, outcomeIndex, tokenAmount, usdcReceived, false);
        }

        _recordLastTrade(conditionId, outcomeIndex, price, tokenAmount, usdcReceived);
        _syncAutoPrices(conditionId);

        // Transfer USDC to seller
        require(IERC20Minimal(collateralToken).transfer(msg.sender, usdcReceived), "USDC transfer failed");

        emit OutcomeSold(msg.sender, conditionId, outcomeIndex, tokenAmount, usdcReceived);

        return usdcReceived;
    }

    /**
     * @notice Preview how a binary cross would settle.
     * @dev Off-chain matching can use this to decide whether a crossed pair
     *      should settle as a direct swap, a mint, or a merge.
     */
    function previewBinaryMatch(bytes32 conditionId, MatchLeg calldata firstLeg, MatchLeg calldata secondLeg)
        external
        view
        override
        returns (MatchType matchType, uint256 matchedAmount, uint256 collateralAmount)
    {
        if (!_isBinaryMarket(conditionId)) {
            return (MatchType.Invalid, 0, 0);
        }

        if (firstLeg.amount == 0 || secondLeg.amount == 0 || firstLeg.outcomeIndex > 1 || secondLeg.outcomeIndex > 1) {
            return (MatchType.Invalid, 0, 0);
        }

        matchedAmount = _min(firstLeg.amount, secondLeg.amount);
        if (matchedAmount == 0) {
            return (MatchType.Invalid, 0, 0);
        }

        bool sameOutcome = firstLeg.outcomeIndex == secondLeg.outcomeIndex;
        bool oppositeOutcomes = firstLeg.outcomeIndex != secondLeg.outcomeIndex;

        if (_isBuySellPair(firstLeg.side, secondLeg.side) && sameOutcome) {
            uint256 buyPrice = firstLeg.side == MatchSide.Buy ? firstLeg.price : secondLeg.price;
            uint256 sellPrice = firstLeg.side == MatchSide.Sell ? firstLeg.price : secondLeg.price;

            if (buyPrice >= sellPrice) {
                return (MatchType.DirectSwap, matchedAmount, 0);
            }
        }

        uint256 combinedPrice = firstLeg.price + secondLeg.price;

        if (
            firstLeg.side == MatchSide.Buy && secondLeg.side == MatchSide.Buy && oppositeOutcomes
                && combinedPrice >= 10_000
        ) {
            return (MatchType.Mint, matchedAmount, matchedAmount);
        }

        if (
            firstLeg.side == MatchSide.Sell && secondLeg.side == MatchSide.Sell && oppositeOutcomes
                && combinedPrice <= 10_000
        ) {
            return (MatchType.Merge, matchedAmount, matchedAmount);
        }

        return (MatchType.Invalid, 0, 0);
    }

    /**
     * @notice Settle a matched buy and sell on the same outcome via direct transfer.
     */
    function matchDirectSwap(
        bytes32 conditionId,
        uint256 outcomeIndex,
        address buyer,
        address seller,
        uint256 tokenAmount,
        uint256 usdcAmount
    )
        external
        override
        onlyRole(OPERATOR_ROLE)
        whenNotPaused
        nonReentrant
        nonZeroAddress(buyer)
        nonZeroAddress(seller)
        nonZeroAmount(tokenAmount)
        nonZeroAmount(usdcAmount)
    {
        require(buyer != seller, "Buyer and seller must differ");
        _requireMarketActive(conditionId);
        _requireValidOutcome(conditionId, outcomeIndex);
        _executeDirectSwap(conditionId, outcomeIndex, buyer, seller, tokenAmount, usdcAmount);
        _recordLastTrade(conditionId, outcomeIndex, _priceFromTrade(tokenAmount, usdcAmount), tokenAmount, usdcAmount);
    }

    /**
     * @notice Settle crossed YES/NO buy orders by minting a fresh payout set.
     */
    function matchMint(
        bytes32 conditionId,
        address yesBuyer,
        uint256 yesCost,
        address noBuyer,
        uint256 noCost,
        uint256 tokenAmount
    )
        external
        override
        onlyRole(OPERATOR_ROLE)
        whenNotPaused
        nonReentrant
        nonZeroAddress(yesBuyer)
        nonZeroAddress(noBuyer)
        nonZeroAmount(tokenAmount)
    {
        require(yesCost + noCost == tokenAmount, "Costs must fund a full payout set");
        _requireMarketActive(conditionId);
        _requireBinaryMarket(conditionId);
        _executeMint(conditionId, yesBuyer, yesCost, noBuyer, noCost, tokenAmount);
        _recordLastTrade(conditionId, 0, _priceFromTrade(tokenAmount, yesCost), tokenAmount, yesCost);
        _recordLastTrade(conditionId, 1, _priceFromTrade(tokenAmount, noCost), tokenAmount, noCost);
    }

    /**
     * @notice Settle crossed YES/NO sell orders by merging a full payout set.
     */
    function matchMerge(
        bytes32 conditionId,
        address yesSeller,
        uint256 yesPayout,
        address noSeller,
        uint256 noPayout,
        uint256 tokenAmount
    )
        external
        override
        onlyRole(OPERATOR_ROLE)
        whenNotPaused
        nonReentrant
        nonZeroAddress(yesSeller)
        nonZeroAddress(noSeller)
        nonZeroAmount(tokenAmount)
    {
        require(yesPayout + noPayout == tokenAmount, "Payouts must consume a full payout set");
        _requireMarketActive(conditionId);
        _requireBinaryMarket(conditionId);
        _executeMerge(conditionId, yesSeller, yesPayout, noSeller, noPayout, tokenAmount);
        _recordLastTrade(conditionId, 0, _priceFromTrade(tokenAmount, yesPayout), tokenAmount, yesPayout);
        _recordLastTrade(conditionId, 1, _priceFromTrade(tokenAmount, noPayout), tokenAmount, noPayout);
    }

    function fillDirectOrderPair(
        Order calldata buyOrder,
        bytes calldata buySignature,
        Order calldata sellOrder,
        bytes calldata sellSignature,
        uint256 fillAmount,
        uint256 settlementPrice
    ) external override onlyRole(OPERATOR_ROLE) whenNotPaused nonReentrant nonZeroAmount(fillAmount) {
        require(buyOrder.side == MatchSide.Buy, "First order must be buy");
        require(sellOrder.side == MatchSide.Sell, "Second order must be sell");
        require(buyOrder.conditionId == sellOrder.conditionId, "Condition mismatch");
        require(buyOrder.outcomeIndex == sellOrder.outcomeIndex, "Outcome mismatch");
        require(settlementPrice <= buyOrder.price, "Settlement above bid");
        require(settlementPrice >= sellOrder.price, "Settlement below ask");

        bytes32 buyHash = _validateAndConsumeOrder(buyOrder, buySignature, fillAmount);
        bytes32 sellHash = _validateAndConsumeOrder(sellOrder, sellSignature, fillAmount);

        uint256 usdcAmount = _quoteAmount(fillAmount, settlementPrice);
        _executeDirectSwap(
            buyOrder.conditionId, buyOrder.outcomeIndex, buyOrder.maker, sellOrder.maker, fillAmount, usdcAmount
        );
        _recordLastTrade(
            buyOrder.conditionId,
            buyOrder.outcomeIndex,
            settlementPrice,
            fillAmount,
            usdcAmount
        );

        bytes32 matchId =
            _buildMatchId(MatchType.DirectSwap, buyHash, sellHash, fillAmount, settlementPrice, settlementPrice);

        _emitOrderFill(
            buyHash,
            buyOrder.maker,
            buyOrder.conditionId,
            buyOrder.outcomeIndex,
            buyOrder.side,
            MatchType.DirectSwap,
            fillAmount,
            settlementPrice,
            matchId
        );
        _emitOrderFill(
            sellHash,
            sellOrder.maker,
            sellOrder.conditionId,
            sellOrder.outcomeIndex,
            sellOrder.side,
            MatchType.DirectSwap,
            fillAmount,
            settlementPrice,
            matchId
        );

        emit OrdersMatched(matchId, MatchType.DirectSwap, buyHash, sellHash, fillAmount);
    }

    function fillComplementaryBuyOrders(
        Order calldata yesBuyOrder,
        bytes calldata yesBuySignature,
        Order calldata noBuyOrder,
        bytes calldata noBuySignature,
        uint256 fillAmount,
        uint256 yesSettlementPrice,
        uint256 noSettlementPrice
    ) external override onlyRole(OPERATOR_ROLE) whenNotPaused nonReentrant nonZeroAmount(fillAmount) {
        _fillComplementaryBuyOrders(
            yesBuyOrder, yesBuySignature, noBuyOrder, noBuySignature, fillAmount, yesSettlementPrice, noSettlementPrice
        );
    }

    function fillComplementarySellOrders(
        Order calldata yesSellOrder,
        bytes calldata yesSellSignature,
        Order calldata noSellOrder,
        bytes calldata noSellSignature,
        uint256 fillAmount,
        uint256 yesSettlementPrice,
        uint256 noSettlementPrice
    ) external override onlyRole(OPERATOR_ROLE) whenNotPaused nonReentrant nonZeroAmount(fillAmount) {
        _fillComplementarySellOrders(
            yesSellOrder,
            yesSellSignature,
            noSellOrder,
            noSellSignature,
            fillAmount,
            yesSettlementPrice,
            noSettlementPrice
        );
    }

    function cancelOrder(Order calldata order) external override whenNotPaused {
        require(msg.sender == order.maker, "Only maker can cancel");

        bytes32 orderHash = _hashOrder(order);
        cancelledOrders[orderHash] = true;

        emit OrderCancelled(orderHash, order.maker, order.conditionId, order.outcomeIndex, order.side);
    }

    function getOrderHash(Order calldata order) external view override returns (bytes32) {
        return _hashOrder(order);
    }

    function getOrderDigest(Order calldata order) external view override returns (bytes32) {
        return _toTypedDataHash(_hashOrder(order));
    }

    function getRemainingAmount(bytes32 orderHash, uint256 totalAmount) external view override returns (uint256) {
        return _remainingAmount(orderHash, totalAmount);
    }

    /**
     * @notice Get current price for an outcome
     * @param conditionId The condition ID
     * @param outcomeIndex The outcome index
     * @return price Price in basis points (6500 = 65%)
     */
    function getPrice(bytes32 conditionId, uint256 outcomeIndex) external view override returns (uint256 price) {
        return _prices[conditionId][outcomeIndex];
    }

    function getPriceInfo(bytes32 conditionId, uint256 outcomeIndex)
        external
        view
        override
        returns (PriceInfo memory info)
    {
        info = PriceInfo({
            price: _prices[conditionId][outcomeIndex],
            available: _liquidity[conditionId][outcomeIndex],
            timestamp: _priceUpdatedAt[conditionId][outcomeIndex]
        });
    }

    function getLastTradePrice(bytes32 conditionId, uint256 outcomeIndex)
        external
        view
        override
        returns (uint256 price, uint256 timestamp)
    {
        return (
            _lastTradePrices[conditionId][outcomeIndex],
            _lastTradeTimestamps[conditionId][outcomeIndex]
        );
    }

    /**
     * @notice Get available liquidity for an outcome
     * @param conditionId The condition ID
     * @param outcomeIndex The outcome index
     * @return available Available token amount
     */
    function getAvailableLiquidity(bytes32 conditionId, uint256 outcomeIndex)
        external
        view
        override
        returns (uint256 available)
    {
        return _liquidity[conditionId][outcomeIndex];
    }

    function isAutoPricingEnabled(bytes32 conditionId) external view override returns (bool) {
        return _autoPricingEnabled[conditionId];
    }

    function getAutoPricingVirtualLiquidity(bytes32 conditionId) external view override returns (uint256) {
        return _autoPricingVirtualLiquidity[conditionId];
    }

    /**
     * @notice Release posted inventory from exchange custody back to a recipient.
     * @dev This is used by the liquidity manager when makers pull inventory off-book.
     */
    function releaseLiquidity(bytes32 conditionId, uint256 outcomeIndex, uint256 amount, address recipient)
        external
        override
        whenNotPaused
        nonReentrant
        nonZeroAddress(recipient)
        nonZeroAmount(amount)
    {
        _requireLiquidityManager();
        require(_liquidity[conditionId][outcomeIndex] >= amount, "Insufficient liquidity");

        _liquidity[conditionId][outcomeIndex] -= amount;

        _syncAutoPrices(conditionId);

        IConditionalTokens(conditionalTokens)
            .safeTransferFrom(address(this), recipient, _getTokenId(conditionId, outcomeIndex), amount, "");

        emit LiquidityReleased(conditionId, outcomeIndex, recipient, amount, _liquidity[conditionId][outcomeIndex]);
    }

    /**
     * @notice Update liquidity tracking (called by LiquidityManager)
     * @param conditionId The condition ID
     * @param outcomeIndex The outcome index
     * @param amount Amount to add
     */
    function addLiquidityTracking(bytes32 conditionId, uint256 outcomeIndex, uint256 amount) external {
        _requireLiquidityManager();

        _liquidity[conditionId][outcomeIndex] += amount;
        _syncAutoPrices(conditionId);

        emit LiquidityTrackingUpdated(conditionId, outcomeIndex, amount, _liquidity[conditionId][outcomeIndex], true);
    }

    /**
     * @notice Remove liquidity tracking (called by LiquidityManager)
     * @param conditionId The condition ID
     * @param outcomeIndex The outcome index
     * @param amount Amount to remove
     */
    function removeLiquidityTracking(bytes32 conditionId, uint256 outcomeIndex, uint256 amount) external {
        _requireLiquidityManager();

        require(_liquidity[conditionId][outcomeIndex] >= amount, "Insufficient liquidity");
        _liquidity[conditionId][outcomeIndex] -= amount;
        _syncAutoPrices(conditionId);

        emit LiquidityTrackingUpdated(conditionId, outcomeIndex, amount, _liquidity[conditionId][outcomeIndex], false);
    }

    function releaseCollateral(bytes32 conditionId, uint256 amount, address recipient)
        external
        override
        whenNotPaused
        nonReentrant
        nonZeroAddress(recipient)
        nonZeroAmount(amount)
    {
        _requireLiquidityManager();
        require(IERC20Minimal(collateralToken).balanceOf(address(this)) >= amount, "Insufficient collateral");

        require(IERC20Minimal(collateralToken).transfer(recipient, amount), "USDC transfer failed");

        emit CollateralReleased(conditionId, recipient, amount, IERC20Minimal(collateralToken).balanceOf(address(this)));
    }

    /**
     * @notice Internal function to get token ID
     * @param conditionId The condition ID
     * @param outcomeIndex The outcome index
     * @return uint256 The token ID
     */
    function _getTokenId(bytes32 conditionId, uint256 outcomeIndex) internal view returns (uint256) {
        bytes32 collectionId =
            IConditionalTokens(conditionalTokens).getCollectionId(bytes32(0), conditionId, uint256(1) << outcomeIndex);

        return IConditionalTokens(conditionalTokens).getPositionId(IERC20Minimal(collateralToken), collectionId);
    }

    function _binaryPartition() internal pure returns (uint256[] memory partition) {
        partition = new uint256[](2);
        partition[0] = 1;
        partition[1] = 2;
    }

    function _executeDirectSwap(
        bytes32 conditionId,
        uint256 outcomeIndex,
        address buyer,
        address seller,
        uint256 tokenAmount,
        uint256 usdcAmount
    ) internal {
        require(IERC20Minimal(collateralToken).transferFrom(buyer, seller, usdcAmount), "USDC transfer failed");

        IConditionalTokens(conditionalTokens)
            .safeTransferFrom(seller, buyer, _getTokenId(conditionId, outcomeIndex), tokenAmount, "");

        emit DirectSwapMatched(conditionId, outcomeIndex, buyer, seller, tokenAmount, usdcAmount);
    }

    function _executeMint(
        bytes32 conditionId,
        address yesBuyer,
        uint256 yesCost,
        address noBuyer,
        uint256 noCost,
        uint256 tokenAmount
    ) internal {
        require(
            IERC20Minimal(collateralToken).transferFrom(yesBuyer, address(this), yesCost), "YES buyer funding failed"
        );
        require(IERC20Minimal(collateralToken).transferFrom(noBuyer, address(this), noCost), "NO buyer funding failed");
        require(IERC20Minimal(collateralToken).approve(conditionalTokens, tokenAmount), "USDC approval failed");

        IConditionalTokens(conditionalTokens)
            .splitPosition(IERC20Minimal(collateralToken), bytes32(0), conditionId, _binaryPartition(), tokenAmount);

        IConditionalTokens(conditionalTokens)
            .safeTransferFrom(address(this), yesBuyer, _getTokenId(conditionId, 0), tokenAmount, "");
        IConditionalTokens(conditionalTokens)
            .safeTransferFrom(address(this), noBuyer, _getTokenId(conditionId, 1), tokenAmount, "");

        emit MintMatched(conditionId, yesBuyer, noBuyer, tokenAmount, tokenAmount);
    }

    function _executeMerge(
        bytes32 conditionId,
        address yesSeller,
        uint256 yesPayout,
        address noSeller,
        uint256 noPayout,
        uint256 tokenAmount
    ) internal {
        IConditionalTokens(conditionalTokens)
            .safeTransferFrom(yesSeller, address(this), _getTokenId(conditionId, 0), tokenAmount, "");
        IConditionalTokens(conditionalTokens)
            .safeTransferFrom(noSeller, address(this), _getTokenId(conditionId, 1), tokenAmount, "");

        IConditionalTokens(conditionalTokens)
            .mergePositions(IERC20Minimal(collateralToken), bytes32(0), conditionId, _binaryPartition(), tokenAmount);

        require(IERC20Minimal(collateralToken).transfer(yesSeller, yesPayout), "YES payout failed");
        require(IERC20Minimal(collateralToken).transfer(noSeller, noPayout), "NO payout failed");

        emit MergeMatched(conditionId, yesSeller, noSeller, tokenAmount, tokenAmount);
    }

    function _validateAndConsumeOrder(Order calldata order, bytes calldata signature, uint256 fillAmount)
        internal
        returns (bytes32 orderHash)
    {
        orderHash = _hashOrder(order);
        bytes32 digest = _toTypedDataHash(orderHash);

        require(order.maker != address(0), "Invalid maker");
        require(order.price <= 10_000, "Invalid order price");
        require(order.amount > 0, "Invalid order amount");
        require(!cancelledOrders[orderHash], "Order cancelled");
        require(order.expiry == 0 || order.expiry >= block.timestamp, "Order expired");
        require(_validateMakerSignature(order.maker, digest, signature), "Invalid signature");
        require(_remainingAmount(orderHash, order.amount) >= fillAmount, "Insufficient remaining amount");

        _requireMarketActive(order.conditionId);
        _requireValidOutcome(order.conditionId, order.outcomeIndex);
        filledAmounts[orderHash] += fillAmount;
    }

    function _fillComplementaryBuyOrders(
        Order calldata yesBuyOrder,
        bytes calldata yesBuySignature,
        Order calldata noBuyOrder,
        bytes calldata noBuySignature,
        uint256 fillAmount,
        uint256 yesSettlementPrice,
        uint256 noSettlementPrice
    ) internal {
        _requireComplementaryOrders(yesBuyOrder, noBuyOrder, MatchSide.Buy);
        require(yesSettlementPrice + noSettlementPrice == 10_000, "Invalid settlement split");
        require(yesSettlementPrice <= yesBuyOrder.price, "YES settlement above bid");
        require(noSettlementPrice <= noBuyOrder.price, "NO settlement above bid");

        bytes32 yesHash = _validateAndConsumeOrder(yesBuyOrder, yesBuySignature, fillAmount);
        bytes32 noHash = _validateAndConsumeOrder(noBuyOrder, noBuySignature, fillAmount);

        uint256 yesCost = _quoteAmount(fillAmount, yesSettlementPrice);
        uint256 noCost = fillAmount - yesCost;
        _executeMint(yesBuyOrder.conditionId, yesBuyOrder.maker, yesCost, noBuyOrder.maker, noCost, fillAmount);
        _recordLastTrade(yesBuyOrder.conditionId, 0, yesSettlementPrice, fillAmount, yesCost);
        _recordLastTrade(noBuyOrder.conditionId, 1, noSettlementPrice, fillAmount, noCost);

        bytes32 matchId =
            _buildMatchId(MatchType.Mint, yesHash, noHash, fillAmount, yesSettlementPrice, noSettlementPrice);

        _emitOrderFill(
            yesHash,
            yesBuyOrder.maker,
            yesBuyOrder.conditionId,
            yesBuyOrder.outcomeIndex,
            yesBuyOrder.side,
            MatchType.Mint,
            fillAmount,
            yesSettlementPrice,
            matchId
        );
        _emitOrderFill(
            noHash,
            noBuyOrder.maker,
            noBuyOrder.conditionId,
            noBuyOrder.outcomeIndex,
            noBuyOrder.side,
            MatchType.Mint,
            fillAmount,
            noSettlementPrice,
            matchId
        );

        emit OrdersMatched(matchId, MatchType.Mint, yesHash, noHash, fillAmount);
    }

    function _fillComplementarySellOrders(
        Order calldata yesSellOrder,
        bytes calldata yesSellSignature,
        Order calldata noSellOrder,
        bytes calldata noSellSignature,
        uint256 fillAmount,
        uint256 yesSettlementPrice,
        uint256 noSettlementPrice
    ) internal {
        _requireComplementaryOrders(yesSellOrder, noSellOrder, MatchSide.Sell);
        require(yesSettlementPrice + noSettlementPrice == 10_000, "Invalid settlement split");
        require(yesSettlementPrice >= yesSellOrder.price, "YES settlement below ask");
        require(noSettlementPrice >= noSellOrder.price, "NO settlement below ask");

        bytes32 yesHash = _validateAndConsumeOrder(yesSellOrder, yesSellSignature, fillAmount);
        bytes32 noHash = _validateAndConsumeOrder(noSellOrder, noSellSignature, fillAmount);

        uint256 yesPayout = _quoteAmount(fillAmount, yesSettlementPrice);
        uint256 noPayout = fillAmount - yesPayout;
        _executeMerge(yesSellOrder.conditionId, yesSellOrder.maker, yesPayout, noSellOrder.maker, noPayout, fillAmount);
        _recordLastTrade(yesSellOrder.conditionId, 0, yesSettlementPrice, fillAmount, yesPayout);
        _recordLastTrade(noSellOrder.conditionId, 1, noSettlementPrice, fillAmount, noPayout);

        bytes32 matchId =
            _buildMatchId(MatchType.Merge, yesHash, noHash, fillAmount, yesSettlementPrice, noSettlementPrice);

        _emitOrderFill(
            yesHash,
            yesSellOrder.maker,
            yesSellOrder.conditionId,
            yesSellOrder.outcomeIndex,
            yesSellOrder.side,
            MatchType.Merge,
            fillAmount,
            yesSettlementPrice,
            matchId
        );
        _emitOrderFill(
            noHash,
            noSellOrder.maker,
            noSellOrder.conditionId,
            noSellOrder.outcomeIndex,
            noSellOrder.side,
            MatchType.Merge,
            fillAmount,
            noSettlementPrice,
            matchId
        );

        emit OrdersMatched(matchId, MatchType.Merge, yesHash, noHash, fillAmount);
    }

    function _requireComplementaryOrders(Order calldata yesOrder, Order calldata noOrder, MatchSide expectedSide)
        internal
        view
    {
        require(yesOrder.side == expectedSide, "Invalid YES order side");
        require(noOrder.side == expectedSide, "Invalid NO order side");
        require(yesOrder.conditionId == noOrder.conditionId, "Condition mismatch");
        require(yesOrder.outcomeIndex == 0, "YES order must target outcome 0");
        require(noOrder.outcomeIndex == 1, "NO order must target outcome 1");
        _requireBinaryMarket(yesOrder.conditionId);
    }

    function _emitOrderFill(
        bytes32 orderHash,
        address maker,
        bytes32 conditionId,
        uint256 outcomeIndex,
        MatchSide side,
        MatchType matchType,
        uint256 fillAmount,
        uint256 executedPrice,
        bytes32 matchId
    ) internal {
        emit OrderFilled(
            orderHash,
            maker,
            conditionId,
            outcomeIndex,
            side,
            matchType,
            fillAmount,
            executedPrice,
            filledAmounts[orderHash],
            matchId
        );
    }

    function _setOutcomePrice(bytes32 conditionId, uint256 outcomeIndex, uint256 price) internal {
        _prices[conditionId][outcomeIndex] = price;
        _priceUpdatedAt[conditionId][outcomeIndex] = block.timestamp;

        emit PriceUpdated(conditionId, outcomeIndex, price);
    }

    function _recordLastTrade(
        bytes32 conditionId,
        uint256 outcomeIndex,
        uint256 tradePrice,
        uint256 tokenAmount,
        uint256 collateralAmount
    ) internal {
        _lastTradePrices[conditionId][outcomeIndex] = tradePrice;
        _lastTradeTimestamps[conditionId][outcomeIndex] = block.timestamp;

        emit LastTradeRecorded(conditionId, outcomeIndex, tradePrice, tokenAmount, collateralAmount);
    }

    function _syncAutoPrices(bytes32 conditionId) internal {
        if (!_autoPricingEnabled[conditionId]) {
            return;
        }

        uint256 outcomeCount = _requireOutcomeCount(conditionId);
        uint256 virtualLiquidity = _autoPricingVirtualLiquidity[conditionId];
        uint256[] memory scores = new uint256[](outcomeCount);
        uint256 totalScore = 0;

        for (uint256 i = 0; i < outcomeCount; i++) {
            uint256 effectiveLiquidity = _liquidity[conditionId][i] + virtualLiquidity;
            require(effectiveLiquidity > 0, "Auto pricing requires liquidity");

            uint256 score = 1e30 / effectiveLiquidity;
            if (score == 0) {
                score = 1;
            }

            scores[i] = score;
            totalScore += score;
        }

        uint256 remainingPrice = 10_000;
        uint256 remainingBudget = 10_000 - outcomeCount;
        uint256 remainingScore = totalScore;

        for (uint256 i = 0; i < outcomeCount; i++) {
            uint256 price;
            if (i == outcomeCount - 1) {
                price = remainingPrice;
            } else {
                uint256 variablePortion = remainingBudget == 0 ? 0 : (scores[i] * remainingBudget) / remainingScore;
                price = 1 + variablePortion;

                remainingPrice -= price;
                remainingBudget -= variablePortion;
                remainingScore -= scores[i];
            }

            _setOutcomePrice(conditionId, i, price);
        }
    }

    function _requireOutcomeCount(bytes32 conditionId) internal view returns (uint256 outcomeCount) {
        require(marketFactory != address(0), "Market factory not set");
        outcomeCount = IMarketFactory(marketFactory).getMarket(conditionId).outcomeCount;
        require(outcomeCount > 0, "Unknown market");
    }

    function _buildMatchId(
        MatchType matchType,
        bytes32 firstOrderHash,
        bytes32 secondOrderHash,
        uint256 fillAmount,
        uint256 firstExecutedPrice,
        uint256 secondExecutedPrice
    ) internal view returns (bytes32) {
        return keccak256(
            abi.encode(
                matchType,
                firstOrderHash,
                secondOrderHash,
                fillAmount,
                firstExecutedPrice,
                secondExecutedPrice,
                filledAmounts[firstOrderHash],
                filledAmounts[secondOrderHash],
                block.chainid
            )
        );
    }

    function _quoteAmount(uint256 tokenAmount, uint256 price) internal pure returns (uint256) {
        return (tokenAmount * price) / 10_000;
    }

    function _priceFromTrade(uint256 tokenAmount, uint256 collateralAmount) internal pure returns (uint256) {
        if (collateralAmount == 0) {
            return 0;
        }

        return (collateralAmount * 10_000) / tokenAmount;
    }

    function _remainingAmount(bytes32 orderHash, uint256 totalAmount) internal view returns (uint256) {
        if (cancelledOrders[orderHash] || filledAmounts[orderHash] >= totalAmount) {
            return 0;
        }

        return totalAmount - filledAmounts[orderHash];
    }

    function _hashOrder(Order calldata order) internal pure returns (bytes32) {
        return keccak256(
            abi.encode(
                _ORDER_TYPEHASH,
                order.maker,
                order.conditionId,
                order.outcomeIndex,
                uint8(order.side),
                order.price,
                order.amount,
                order.expiry,
                order.salt
            )
        );
    }

    function _toTypedDataHash(bytes32 structHash) internal view returns (bytes32) {
        return keccak256(abi.encodePacked("\x19\x01", DOMAIN_SEPARATOR(), structHash));
    }

    function _computeDomainSeparator() internal view returns (bytes32) {
        return keccak256(abi.encode(_EIP712_DOMAIN_TYPEHASH, _NAME_HASH, _VERSION_HASH, block.chainid, address(this)));
    }

    function _validateMakerSignature(address maker, bytes32 digest, bytes calldata signature)
        internal
        view
        virtual
        returns (bool)
    {
        return _recover(digest, signature) == maker;
    }

    function _recover(bytes32 digest, bytes calldata signature) internal pure returns (address signer) {
        require(signature.length == 65, "Invalid signature length");

        bytes32 r;
        bytes32 s;
        uint8 v;

        assembly {
            r := calldataload(signature.offset)
            s := calldataload(add(signature.offset, 32))
            v := byte(0, calldataload(add(signature.offset, 64)))
        }

        if (v < 27) {
            v += 27;
        }

        require(v == 27 || v == 28, "Invalid signature recovery id");
        require(uint256(s) <= _SECP256K1N_DIV_2, "Invalid signature s");

        signer = ecrecover(digest, v, r, s);
        require(signer != address(0), "Invalid signature signer");
    }

    function _requireBinaryMarket(bytes32 conditionId) internal view {
        require(marketFactory != address(0), "Market factory not set");

        IMarketFactory.Market memory market = IMarketFactory(marketFactory).getMarket(conditionId);
        require(market.questionId != bytes32(0), "Unknown market");
        require(market.outcomeCount == 2, "Not a binary market");
    }

    function _requireLiquidityManager() internal view {
        require(
            liquidityManager != address(0) && msg.sender == liquidityManager, "AccessControl: insufficient permissions"
        );
    }

    function _requireMarketActive(bytes32 conditionId) internal view {
        require(marketFactory != address(0), "Market factory not set");
        require(IMarketFactory(marketFactory).isMarketActive(conditionId), "Market not active");
    }

    function _requireValidOutcome(bytes32 conditionId, uint256 outcomeIndex) internal view {
        if (marketFactory == address(0)) {
            return;
        }

        IMarketFactory.Market memory market = IMarketFactory(marketFactory).getMarket(conditionId);
        require(market.questionId != bytes32(0), "Unknown market");
        require(outcomeIndex < market.outcomeCount, "Invalid outcome");
    }

    function _isBinaryMarket(bytes32 conditionId) internal view returns (bool) {
        if (marketFactory == address(0)) {
            return false;
        }

        IMarketFactory.Market memory market = IMarketFactory(marketFactory).getMarket(conditionId);
        return market.questionId != bytes32(0) && market.outcomeCount == 2;
    }

    function _isBuySellPair(MatchSide firstSide, MatchSide secondSide) internal pure returns (bool) {
        return (firstSide == MatchSide.Buy && secondSide == MatchSide.Sell)
            || (firstSide == MatchSide.Sell && secondSide == MatchSide.Buy);
    }

    function _min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }
}
