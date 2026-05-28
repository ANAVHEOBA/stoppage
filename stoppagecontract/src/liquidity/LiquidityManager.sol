// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../access/AccessControl.sol";
import "../guards/SecurityGuards.sol";
import "../interfaces/IConditionalTokens.sol";
import "../interfaces/IERC20Minimal.sol";
import "../market/IMarketFactory.sol";
import "../utils/ERC1155Holder.sol";
import "../exchange/IExchange.sol";
import "./ILiquidityManager.sol";

/**
 * @title LiquidityManager
 * @notice Manages liquidity provision and withdrawal for prediction markets
 * @dev Wraps Gnosis CTF splitPosition and mergePositions with liquidity tracking
 */
contract LiquidityManager is 
    AccessControl, 
    SecurityGuards, 
    ERC1155Holder,
    ILiquidityManager 
{
    // Gnosis Conditional Tokens contract
    address public immutable conditionalTokens;
    
    // Collateral token (USDC)
    address public immutable collateralToken;
    
    // Exchange contract (where liquidity is deposited)
    address public exchange;

    // Market registry for event-aware liquidity accounting
    address public marketFactory;
    
    // Liquidity positions: conditionId => provider => position
    mapping(bytes32 => mapping(address => LiquidityPosition)) private _positions;
    
    // Total market liquidity, split between idle and posted inventory
    mapping(bytes32 => LiquidityTotals) private _marketLiquidity;

    // Event-level grouped liquidity totals
    mapping(bytes32 => LiquidityTotals) private _eventLiquidity;

    // Generic outcome inventory tracking for multi-outcome markets.
    mapping(bytes32 => mapping(address => mapping(uint256 => uint256))) private _idleOutcomeBalances;
    mapping(bytes32 => mapping(address => mapping(uint256 => uint256))) private _postedOutcomeBalances;
    mapping(bytes32 => mapping(uint256 => uint256)) private _marketIdleOutcomeTotals;
    mapping(bytes32 => mapping(uint256 => uint256)) private _marketPostedOutcomeTotals;

    // Providers participating in pool-backed trading for a market.
    mapping(bytes32 => address[]) private _marketProviders;
    mapping(bytes32 => mapping(address => uint256)) private _marketProviderIndex;
    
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
     * @notice Set the exchange contract address
     * @param _exchange The exchange contract address
     */
    function setExchange(address _exchange) external onlyAdmin {
        require(_exchange != address(0), "Invalid exchange address");
        exchange = _exchange;

        emit ExchangeConfigured(_exchange);
    }

    /**
     * @notice Set the market registry used for grouped-market accounting.
     * @param _marketFactory The market factory address
     */
    function setMarketFactory(address _marketFactory) external onlyAdmin {
        require(_marketFactory != address(0), "Invalid market factory");
        marketFactory = _marketFactory;

        emit MarketFactoryConfigured(_marketFactory);
    }
    
    /**
     * @notice Split USDC into YES and NO tokens
     * @param conditionId The condition ID
     * @param amount Amount of USDC to split
     * @return yesAmount Amount of YES tokens received
     * @return noAmount Amount of NO tokens received
     */
    function splitPosition(
        bytes32 conditionId,
        uint256 amount
    )
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
        nonZeroAmount(amount)
        returns (uint256 yesAmount, uint256 noAmount)
    {
        return _splitPositionForProvider(conditionId, msg.sender, amount);
    }
    
    /**
     * @notice Add liquidity to exchange
     * @param conditionId The condition ID
     * @param yesAmount Amount of YES tokens to add
     * @param noAmount Amount of NO tokens to add
     */
    function addLiquidity(
        bytes32 conditionId,
        uint256 yesAmount,
        uint256 noAmount
    )
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
    {
        _postLiquidity(conditionId, msg.sender, yesAmount, noAmount);
    }

    /**
     * @notice Deposit externally held YES/NO tokens into manager custody.
     */
    function depositInventory(
        bytes32 conditionId,
        uint256 yesAmount,
        uint256 noAmount
    )
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
    {
        _requireBinaryMarket(conditionId);
        require(yesAmount > 0 || noAmount > 0, "SecurityGuards: zero amount");

        LiquidityPosition storage position = _positions[conditionId][msg.sender];
        if (yesAmount > 0) {
            IConditionalTokens(conditionalTokens).safeTransferFrom(
                msg.sender,
                address(this),
                _getOutcomeTokenId(conditionId, 0),
                yesAmount,
                ""
            );
            _creditIdleOutcome(conditionId, msg.sender, 0, yesAmount, true);
        }

        if (noAmount > 0) {
            IConditionalTokens(conditionalTokens).safeTransferFrom(
                msg.sender,
                address(this),
                _getOutcomeTokenId(conditionId, 1),
                noAmount,
                ""
            );
            _creditIdleOutcome(conditionId, msg.sender, 1, noAmount, true);
        }

        position.timestamp = block.timestamp;
        _refreshPositionActivity(conditionId, msg.sender, position);

        _emitLiquiditySnapshots(conditionId);

        emit InventoryDeposited(
            msg.sender,
            conditionId,
            _getEventId(conditionId),
            yesAmount,
            noAmount,
            position.idleYesAmount,
            position.idleNoAmount
        );
    }

    /**
     * @notice Deposit USDC into exchange custody so the pool can buy inventory back.
     */
    function depositCollateral(
        bytes32 conditionId,
        uint256 amount
    )
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
        nonZeroAmount(amount)
    {
        require(exchange != address(0), "Exchange not set");
        _requireKnownMarket(conditionId);
        _trackMarketProvider(conditionId, msg.sender);

        LiquidityPosition storage position = _positions[conditionId][msg.sender];

        require(
            IERC20Minimal(collateralToken).transferFrom(msg.sender, exchange, amount),
            "USDC transfer failed"
        );

        position.claimableCollateralAmount += amount;
        position.timestamp = block.timestamp;
        _refreshPositionActivity(conditionId, msg.sender, position);

        _marketLiquidity[conditionId].claimableCollateralTotal += amount;

        _emitLiquiditySnapshots(conditionId);

        emit CollateralDeposited(
            msg.sender,
            conditionId,
            _getEventId(conditionId),
            amount,
            position.claimableCollateralAmount
        );
    }

    function splitPositionMultiOutcome(
        bytes32 conditionId,
        uint256 amount
    )
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
        nonZeroAmount(amount)
    {
        _splitMultiOutcomePositionForProvider(conditionId, msg.sender, amount);
    }

    function splitAndAddLiquidityMultiOutcome(
        bytes32 conditionId,
        uint256 amount
    )
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
        nonZeroAmount(amount)
    {
        uint256 outcomeCount = _splitMultiOutcomePositionForProvider(conditionId, msg.sender, amount);

        for (uint256 i = 0; i < outcomeCount; i++) {
            _postOutcomeLiquidity(conditionId, msg.sender, i, amount);
        }
    }

    function depositOutcomeInventory(
        bytes32 conditionId,
        uint256 outcomeIndex,
        uint256 amount
    )
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
        nonZeroAmount(amount)
    {
        bool isBinary = _isBinaryMarket(conditionId);
        _requireValidOutcome(conditionId, outcomeIndex);

        IConditionalTokens(conditionalTokens).safeTransferFrom(
            msg.sender,
            address(this),
            _getOutcomeTokenId(conditionId, outcomeIndex),
            amount,
            ""
        );

        LiquidityPosition storage position = _positions[conditionId][msg.sender];
        _creditIdleOutcome(conditionId, msg.sender, outcomeIndex, amount, isBinary);
        position.timestamp = block.timestamp;
        _refreshPositionActivity(conditionId, msg.sender, position);

        _emitLiquiditySnapshots(conditionId);

        emit OutcomeInventoryDeposited(
            msg.sender,
            conditionId,
            outcomeIndex,
            amount,
            _idleOutcomeBalances[conditionId][msg.sender][outcomeIndex]
        );
    }

    function addOutcomeLiquidity(
        bytes32 conditionId,
        uint256 outcomeIndex,
        uint256 amount
    )
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
        nonZeroAmount(amount)
    {
        _postOutcomeLiquidity(conditionId, msg.sender, outcomeIndex, amount);
    }

    function removeOutcomeLiquidity(
        bytes32 conditionId,
        uint256 outcomeIndex,
        uint256 amount
    )
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
        nonZeroAmount(amount)
    {
        _pullOutcomeLiquidity(conditionId, msg.sender, outcomeIndex, amount);
    }

    function withdrawOutcomeInventory(
        bytes32 conditionId,
        uint256 outcomeIndex,
        uint256 amount,
        address recipient
    )
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
        nonZeroAmount(amount)
        nonZeroAddress(recipient)
    {
        bool isBinary = _isBinaryMarket(conditionId);
        _requireValidOutcome(conditionId, outcomeIndex);

        LiquidityPosition storage position = _positions[conditionId][msg.sender];
        require(position.active, "No active position");
        require(
            _idleOutcomeBalances[conditionId][msg.sender][outcomeIndex] >= amount,
            "Insufficient idle inventory"
        );

        _debitIdleOutcome(conditionId, msg.sender, outcomeIndex, amount, isBinary);
        IConditionalTokens(conditionalTokens).safeTransferFrom(
            address(this),
            recipient,
            _getOutcomeTokenId(conditionId, outcomeIndex),
            amount,
            ""
        );

        _refreshPositionActivity(conditionId, msg.sender, position);
        _maybeReleaseMarketProvider(conditionId, msg.sender, position);
        _emitLiquiditySnapshots(conditionId);

        emit OutcomeInventoryWithdrawn(
            msg.sender,
            conditionId,
            outcomeIndex,
            recipient,
            amount,
            _idleOutcomeBalances[conditionId][msg.sender][outcomeIndex]
        );
    }
    
    /**
     * @notice Split USDC and add liquidity in one transaction
     * @param conditionId The condition ID
     * @param usdcAmount Amount of USDC to split and add
     */
    function splitAndAddLiquidity(
        bytes32 conditionId,
        uint256 usdcAmount
    )
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
        nonZeroAmount(usdcAmount)
    {
        (uint256 yesAmount, uint256 noAmount) = _splitPositionForProvider(conditionId, msg.sender, usdcAmount);
        _postLiquidity(conditionId, msg.sender, yesAmount, noAmount);
    }
    
    /**
     * @notice Remove liquidity from exchange
     * @param conditionId The condition ID
     * @param yesAmount Amount of YES tokens to remove
     * @param noAmount Amount of NO tokens to remove
     */
    function removeLiquidity(
        bytes32 conditionId,
        uint256 yesAmount,
        uint256 noAmount
    )
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
    {
        _pullLiquidity(conditionId, msg.sender, yesAmount, noAmount);
    }

    /**
     * @notice Withdraw idle inventory back to the maker or another recipient.
     */
    function withdrawInventory(
        bytes32 conditionId,
        uint256 yesAmount,
        uint256 noAmount,
        address recipient
    )
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
        nonZeroAddress(recipient)
    {
        require(yesAmount > 0 || noAmount > 0, "SecurityGuards: zero amount");

        LiquidityPosition storage position = _positions[conditionId][msg.sender];
        require(position.active, "No active position");
        require(position.idleYesAmount >= yesAmount, "Insufficient idle YES");
        require(position.idleNoAmount >= noAmount, "Insufficient idle NO");

        if (yesAmount > 0) {
            _debitIdleOutcome(conditionId, msg.sender, 0, yesAmount, true);
            IConditionalTokens(conditionalTokens).safeTransferFrom(
                address(this),
                recipient,
                _getOutcomeTokenId(conditionId, 0),
                yesAmount,
                ""
            );
        }

        if (noAmount > 0) {
            _debitIdleOutcome(conditionId, msg.sender, 1, noAmount, true);
            IConditionalTokens(conditionalTokens).safeTransferFrom(
                address(this),
                recipient,
                _getOutcomeTokenId(conditionId, 1),
                noAmount,
                ""
            );
        }

        position.timestamp = block.timestamp;
        _refreshPositionActivity(conditionId, msg.sender, position);
        _maybeReleaseMarketProvider(conditionId, msg.sender, position);
        _emitLiquiditySnapshots(conditionId);

        emit InventoryWithdrawn(
            msg.sender,
            conditionId,
            _getEventId(conditionId),
            recipient,
            yesAmount,
            noAmount
        );
    }

    /**
     * @notice Withdraw claimable USDC from exchange custody.
     */
    function withdrawCollateral(
        bytes32 conditionId,
        uint256 amount,
        address recipient
    )
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
        nonZeroAmount(amount)
        nonZeroAddress(recipient)
    {
        require(exchange != address(0), "Exchange not set");

        LiquidityPosition storage position = _positions[conditionId][msg.sender];
        require(position.active, "No active position");
        require(position.claimableCollateralAmount >= amount, "Insufficient claimable collateral");

        position.claimableCollateralAmount -= amount;
        _marketLiquidity[conditionId].claimableCollateralTotal -= amount;

        IExchange(exchange).releaseCollateral(conditionId, amount, recipient);

        position.timestamp = block.timestamp;
        _refreshPositionActivity(conditionId, msg.sender, position);
        _maybeReleaseMarketProvider(conditionId, msg.sender, position);

        _emitLiquiditySnapshots(conditionId);

        emit CollateralWithdrawn(
            msg.sender,
            conditionId,
            _getEventId(conditionId),
            recipient,
            amount
        );
    }
    
    /**
     * @notice Merge YES and NO tokens back to USDC
     * @param conditionId The condition ID
     * @param amount Amount of token pairs to merge
     * @return usdcAmount Amount of USDC received
     */
    function mergePositions(
        bytes32 conditionId,
        uint256 amount
    )
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
        nonZeroAmount(amount)
        returns (uint256 usdcAmount)
    {
        return _mergePositionForProvider(conditionId, msg.sender, amount);
    }
    
    /**
     * @notice Remove liquidity and merge to USDC in one transaction
     * @param conditionId The condition ID
     * @param amount Amount of token pairs to remove and merge
     * @return usdcAmount Amount of USDC received
     */
    function removeAndMergeLiquidity(
        bytes32 conditionId,
        uint256 amount
    )
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
        nonZeroAmount(amount)
        returns (uint256 usdcAmount)
    {
        _pullLiquidity(conditionId, msg.sender, amount, amount);
        return _mergePositionForProvider(conditionId, msg.sender, amount);
    }
    
    /**
     * @notice Get liquidity position for a provider
     * @param conditionId The condition ID
     * @param provider The provider address
     * @return LiquidityPosition struct
     */
    function getLiquidityPosition(
        bytes32 conditionId,
        address provider
    )
        external
        view
        override
        returns (LiquidityPosition memory)
    {
        return _positions[conditionId][provider];
    }
    
    /**
     * @notice Get total liquidity for a market
     * @param conditionId The condition ID
     * @return yesTotal Total YES liquidity
     * @return noTotal Total NO liquidity
     */
    function getTotalLiquidity(bytes32 conditionId)
        external
        view
        override
        returns (uint256 yesTotal, uint256 noTotal)
    {
        LiquidityTotals memory totals = _marketLiquidity[conditionId];
        return (totals.postedYesTotal, totals.postedNoTotal);
    }

    function getMarketLiquidity(bytes32 conditionId)
        external
        view
        override
        returns (LiquidityTotals memory)
    {
        return _marketLiquidity[conditionId];
    }

    function getEventLiquidity(bytes32 eventId)
        external
        view
        override
        returns (LiquidityTotals memory)
    {
        return _eventLiquidity[eventId];
    }

    function getOutcomePosition(
        bytes32 conditionId,
        address provider,
        uint256 outcomeIndex
    )
        external
        view
        override
        returns (OutcomeLiquidity memory)
    {
        return OutcomeLiquidity({
            idleAmount: _idleOutcomeBalances[conditionId][provider][outcomeIndex],
            postedAmount: _postedOutcomeBalances[conditionId][provider][outcomeIndex]
        });
    }

    function getOutcomeLiquidity(
        bytes32 conditionId,
        uint256 outcomeIndex
    )
        external
        view
        override
        returns (OutcomeLiquidity memory)
    {
        return OutcomeLiquidity({
            idleAmount: _marketIdleOutcomeTotals[conditionId][outcomeIndex],
            postedAmount: _marketPostedOutcomeTotals[conditionId][outcomeIndex]
        });
    }

    function batchAddLiquidity(
        bytes32 eventId,
        bytes32[] calldata conditionIds,
        uint256[] calldata yesAmounts,
        uint256[] calldata noAmounts
    )
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
    {
        uint256 marketCount = conditionIds.length;
        require(eventId != bytes32(0), "LiquidityManager: invalid event");
        require(marketCount > 0, "LiquidityManager: no markets provided");
        require(yesAmounts.length == marketCount, "LiquidityManager: yes length mismatch");
        require(noAmounts.length == marketCount, "LiquidityManager: no length mismatch");

        for (uint256 i = 0; i < marketCount; i++) {
            require(_getEventId(conditionIds[i]) == eventId, "LiquidityManager: market not in event");
            _postLiquidity(conditionIds[i], msg.sender, yesAmounts[i], noAmounts[i]);
        }
    }

    function batchRemoveLiquidity(
        bytes32 eventId,
        bytes32[] calldata conditionIds,
        uint256[] calldata yesAmounts,
        uint256[] calldata noAmounts
    )
        external
        override
        onlyRole(MARKET_MAKER_ROLE)
        whenNotPaused
        nonReentrant
    {
        uint256 marketCount = conditionIds.length;
        require(eventId != bytes32(0), "LiquidityManager: invalid event");
        require(marketCount > 0, "LiquidityManager: no markets provided");
        require(yesAmounts.length == marketCount, "LiquidityManager: yes length mismatch");
        require(noAmounts.length == marketCount, "LiquidityManager: no length mismatch");

        for (uint256 i = 0; i < marketCount; i++) {
            require(_getEventId(conditionIds[i]) == eventId, "LiquidityManager: market not in event");
            _pullLiquidity(conditionIds[i], msg.sender, yesAmounts[i], noAmounts[i]);
        }
    }

    function recordTrade(
        bytes32 conditionId,
        uint256 outcomeIndex,
        uint256 tokenAmount,
        uint256 collateralAmount,
        bool makerSoldInventory
    ) external override {
        require(msg.sender == exchange, "LiquidityManager: only exchange");
        require(tokenAmount > 0, "SecurityGuards: zero amount");
        require(collateralAmount > 0, "LiquidityManager: zero collateral");
        bool isBinary = _isBinaryMarket(conditionId);
        _requireValidOutcome(conditionId, outcomeIndex);

        address[] storage providers = _marketProviders[conditionId];
        uint256 providerCount = providers.length;
        require(providerCount > 0, "LiquidityManager: no pool providers");

        uint256 totalWeight = 0;
        for (uint256 i = 0; i < providerCount; i++) {
            LiquidityPosition storage position = _positions[conditionId][providers[i]];
            totalWeight += makerSoldInventory
                ? _postedOutcomeBalances[conditionId][providers[i]][outcomeIndex]
                : position.claimableCollateralAmount;
        }

        if (makerSoldInventory) {
            require(totalWeight >= tokenAmount, "Insufficient posted inventory");
        } else {
            require(totalWeight >= collateralAmount, "Insufficient claimable collateral");
            require(
                _marketLiquidity[conditionId].claimableCollateralTotal >= collateralAmount,
                "Insufficient claimable collateral"
            );
        }

        if (makerSoldInventory) {
            _marketPostedOutcomeTotals[conditionId][outcomeIndex] -= tokenAmount;
            if (isBinary) {
                if (outcomeIndex == 0) {
                    _marketLiquidity[conditionId].postedYesTotal -= tokenAmount;
                } else {
                    _marketLiquidity[conditionId].postedNoTotal -= tokenAmount;
                }
            }
            _marketLiquidity[conditionId].claimableCollateralTotal += collateralAmount;
        } else {
            _marketPostedOutcomeTotals[conditionId][outcomeIndex] += tokenAmount;
            if (isBinary) {
                if (outcomeIndex == 0) {
                    _marketLiquidity[conditionId].postedYesTotal += tokenAmount;
                } else {
                    _marketLiquidity[conditionId].postedNoTotal += tokenAmount;
                }
            }
            _marketLiquidity[conditionId].claimableCollateralTotal -= collateralAmount;
        }

        uint256 remainingWeight = totalWeight;
        uint256 remainingTokenAmount = tokenAmount;
        uint256 remainingCollateralAmount = collateralAmount;

        for (uint256 i = 0; i < providerCount; i++) {
            address provider = providers[i];
            LiquidityPosition storage position = _positions[conditionId][provider];
            uint256 weight = makerSoldInventory
                ? _postedOutcomeBalances[conditionId][provider][outcomeIndex]
                : position.claimableCollateralAmount;
            if (weight == 0) {
                continue;
            }

            uint256 tokenShare;
            uint256 collateralShare;
            if (remainingWeight == weight) {
                tokenShare = remainingTokenAmount;
                collateralShare = remainingCollateralAmount;
            } else {
                tokenShare = (remainingTokenAmount * weight) / remainingWeight;
                collateralShare = (remainingCollateralAmount * weight) / remainingWeight;
            }

            if (makerSoldInventory) {
                _postedOutcomeBalances[conditionId][provider][outcomeIndex] -= tokenShare;
                if (isBinary) {
                    if (outcomeIndex == 0) {
                        position.yesAmount -= tokenShare;
                    } else {
                        position.noAmount -= tokenShare;
                    }
                }
                position.claimableCollateralAmount += collateralShare;
            } else {
                position.claimableCollateralAmount -= collateralShare;
                _postedOutcomeBalances[conditionId][provider][outcomeIndex] += tokenShare;
                if (isBinary) {
                    if (outcomeIndex == 0) {
                        position.yesAmount += tokenShare;
                    } else {
                        position.noAmount += tokenShare;
                    }
                }
            }

            position.timestamp = block.timestamp;
            _refreshPositionActivity(conditionId, provider, position);
            _maybeReleaseMarketProvider(conditionId, provider, position);

            remainingWeight -= weight;
            remainingTokenAmount -= tokenShare;
            remainingCollateralAmount -= collateralShare;

            emit PoolTradeRecorded(
                provider,
                conditionId,
                outcomeIndex,
                makerSoldInventory,
                tokenShare,
                collateralShare,
                position.yesAmount,
                position.noAmount,
                position.claimableCollateralAmount
            );
            emit OutcomePoolTradeRecorded(
                provider,
                conditionId,
                outcomeIndex,
                makerSoldInventory,
                tokenShare,
                collateralShare,
                _postedOutcomeBalances[conditionId][provider][outcomeIndex],
                position.claimableCollateralAmount
            );
        }

        require(remainingTokenAmount == 0, "LiquidityManager: trade allocation incomplete");
        require(remainingCollateralAmount == 0, "LiquidityManager: collateral allocation incomplete");

        emit OutcomeLiquidityIndexed(
            conditionId,
            outcomeIndex,
            _marketIdleOutcomeTotals[conditionId][outcomeIndex],
            _marketPostedOutcomeTotals[conditionId][outcomeIndex]
        );
        _emitLiquiditySnapshots(conditionId);
    }
    
    /**
     * @notice Internal function to get token ID
     * @param conditionId The condition ID
     * @param indexSet The index set (1 for YES, 2 for NO)
     * @return uint256 The token ID
     */
    function _getTokenId(bytes32 conditionId, uint256 indexSet) 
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
    
    /**
     * @notice Internal function to get partition array
     * @param outcomeCount Number of outcomes
     * @return uint256[] Partition array
     */
    function _getPartition(uint256 outcomeCount) 
        internal 
        pure 
        returns (uint256[] memory) 
    {
        uint256[] memory partition = new uint256[](outcomeCount);
        for (uint256 i = 0; i < outcomeCount; i++) {
            partition[i] = uint256(1) << i; // 1, 2, 4, 8, etc.
        }
        return partition;
    }

    function _getOutcomeTokenId(bytes32 conditionId, uint256 outcomeIndex) internal view returns (uint256) {
        return _getTokenId(conditionId, uint256(1) << outcomeIndex);
    }

    function _getMarket(bytes32 conditionId) internal view returns (IMarketFactory.Market memory market) {
        require(marketFactory != address(0), "Market factory not set");

        market = IMarketFactory(marketFactory).getMarket(conditionId);
        require(market.questionId != bytes32(0), "LiquidityManager: unknown market");
    }

    function _requireKnownMarket(bytes32 conditionId) internal view returns (IMarketFactory.Market memory market) {
        return _getMarket(conditionId);
    }

    function _requireValidOutcome(bytes32 conditionId, uint256 outcomeIndex)
        internal
        view
        returns (IMarketFactory.Market memory market)
    {
        market = _getMarket(conditionId);
        require(outcomeIndex < market.outcomeCount, "LiquidityManager: invalid outcome");
    }

    function _isBinaryMarket(bytes32 conditionId) internal view returns (bool) {
        return _getMarket(conditionId).outcomeCount == 2;
    }

    function _creditIdleOutcome(
        bytes32 conditionId,
        address provider,
        uint256 outcomeIndex,
        uint256 amount,
        bool syncBinary
    ) internal {
        _idleOutcomeBalances[conditionId][provider][outcomeIndex] += amount;
        _marketIdleOutcomeTotals[conditionId][outcomeIndex] += amount;

        if (syncBinary) {
            LiquidityPosition storage position = _positions[conditionId][provider];
            if (outcomeIndex == 0) {
                position.idleYesAmount += amount;
                _marketLiquidity[conditionId].idleYesTotal += amount;
            } else {
                position.idleNoAmount += amount;
                _marketLiquidity[conditionId].idleNoTotal += amount;
            }
        }

        emit OutcomeLiquidityIndexed(
            conditionId,
            outcomeIndex,
            _marketIdleOutcomeTotals[conditionId][outcomeIndex],
            _marketPostedOutcomeTotals[conditionId][outcomeIndex]
        );
    }

    function _debitIdleOutcome(
        bytes32 conditionId,
        address provider,
        uint256 outcomeIndex,
        uint256 amount,
        bool syncBinary
    ) internal {
        _idleOutcomeBalances[conditionId][provider][outcomeIndex] -= amount;
        _marketIdleOutcomeTotals[conditionId][outcomeIndex] -= amount;

        if (syncBinary) {
            LiquidityPosition storage position = _positions[conditionId][provider];
            if (outcomeIndex == 0) {
                position.idleYesAmount -= amount;
                _marketLiquidity[conditionId].idleYesTotal -= amount;
            } else {
                position.idleNoAmount -= amount;
                _marketLiquidity[conditionId].idleNoTotal -= amount;
            }
        }

        emit OutcomeLiquidityIndexed(
            conditionId,
            outcomeIndex,
            _marketIdleOutcomeTotals[conditionId][outcomeIndex],
            _marketPostedOutcomeTotals[conditionId][outcomeIndex]
        );
    }

    function _creditPostedOutcome(
        bytes32 conditionId,
        address provider,
        uint256 outcomeIndex,
        uint256 amount,
        bool syncBinary
    ) internal {
        _postedOutcomeBalances[conditionId][provider][outcomeIndex] += amount;
        _marketPostedOutcomeTotals[conditionId][outcomeIndex] += amount;

        if (syncBinary) {
            LiquidityPosition storage position = _positions[conditionId][provider];
            if (outcomeIndex == 0) {
                position.yesAmount += amount;
                _marketLiquidity[conditionId].postedYesTotal += amount;
            } else {
                position.noAmount += amount;
                _marketLiquidity[conditionId].postedNoTotal += amount;
            }
        }

        emit OutcomeLiquidityIndexed(
            conditionId,
            outcomeIndex,
            _marketIdleOutcomeTotals[conditionId][outcomeIndex],
            _marketPostedOutcomeTotals[conditionId][outcomeIndex]
        );
    }

    function _debitPostedOutcome(
        bytes32 conditionId,
        address provider,
        uint256 outcomeIndex,
        uint256 amount,
        bool syncBinary
    ) internal {
        _postedOutcomeBalances[conditionId][provider][outcomeIndex] -= amount;
        _marketPostedOutcomeTotals[conditionId][outcomeIndex] -= amount;

        if (syncBinary) {
            LiquidityPosition storage position = _positions[conditionId][provider];
            if (outcomeIndex == 0) {
                position.yesAmount -= amount;
                _marketLiquidity[conditionId].postedYesTotal -= amount;
            } else {
                position.noAmount -= amount;
                _marketLiquidity[conditionId].postedNoTotal -= amount;
            }
        }

        emit OutcomeLiquidityIndexed(
            conditionId,
            outcomeIndex,
            _marketIdleOutcomeTotals[conditionId][outcomeIndex],
            _marketPostedOutcomeTotals[conditionId][outcomeIndex]
        );
    }

    function _splitPositionForProvider(
        bytes32 conditionId,
        address provider,
        uint256 amount
    ) internal returns (uint256 yesAmount, uint256 noAmount) {
        _requireBinaryMarket(conditionId);

        require(
            IERC20Minimal(collateralToken).transferFrom(provider, address(this), amount),
            "USDC transfer failed"
        );
        require(
            IERC20Minimal(collateralToken).approve(conditionalTokens, amount),
            "USDC approval failed"
        );

        IConditionalTokens(conditionalTokens).splitPosition(
            IERC20Minimal(collateralToken),
            bytes32(0),
            conditionId,
            _getPartition(2),
            amount
        );

        yesAmount = amount;
        noAmount = amount;

        LiquidityPosition storage position = _positions[conditionId][provider];
        position.collateralAmount += amount;
        position.timestamp = block.timestamp;
        _creditIdleOutcome(conditionId, provider, 0, yesAmount, true);
        _creditIdleOutcome(conditionId, provider, 1, noAmount, true);
        _refreshPositionActivity(conditionId, provider, position);

        _emitLiquiditySnapshots(conditionId);
        emit PositionSplit(provider, conditionId, amount, yesAmount, noAmount);
    }

    function _splitMultiOutcomePositionForProvider(
        bytes32 conditionId,
        address provider,
        uint256 amount
    ) internal returns (uint256 outcomeCount) {
        IMarketFactory.Market memory market = _requireKnownMarket(conditionId);
        require(market.outcomeCount > 2, "LiquidityManager: use binary split");

        require(
            IERC20Minimal(collateralToken).transferFrom(provider, address(this), amount),
            "USDC transfer failed"
        );
        require(
            IERC20Minimal(collateralToken).approve(conditionalTokens, amount),
            "USDC approval failed"
        );

        IConditionalTokens(conditionalTokens).splitPosition(
            IERC20Minimal(collateralToken),
            bytes32(0),
            conditionId,
            _getPartition(market.outcomeCount),
            amount
        );

        LiquidityPosition storage position = _positions[conditionId][provider];
        position.collateralAmount += amount;
        position.timestamp = block.timestamp;

        outcomeCount = market.outcomeCount;
        for (uint256 i = 0; i < outcomeCount; i++) {
            _creditIdleOutcome(conditionId, provider, i, amount, false);
        }

        _refreshPositionActivity(conditionId, provider, position);
        _emitLiquiditySnapshots(conditionId);

        emit MultiOutcomePositionSplit(provider, conditionId, amount, outcomeCount);
    }

    function _postLiquidity(
        bytes32 conditionId,
        address provider,
        uint256 yesAmount,
        uint256 noAmount
    ) internal {
        require(exchange != address(0), "Exchange not set");
        require(yesAmount > 0 || noAmount > 0, "SecurityGuards: zero amount");
        _requireBinaryMarket(conditionId);
        _trackMarketProvider(conditionId, provider);

        LiquidityPosition storage position = _positions[conditionId][provider];
        require(position.active, "No active position");
        require(position.idleYesAmount >= yesAmount, "Insufficient idle YES");
        require(position.idleNoAmount >= noAmount, "Insufficient idle NO");

        if (yesAmount > 0) {
            _debitIdleOutcome(conditionId, provider, 0, yesAmount, true);
            _creditPostedOutcome(conditionId, provider, 0, yesAmount, true);
            IConditionalTokens(conditionalTokens).safeTransferFrom(
                address(this),
                exchange,
                _getOutcomeTokenId(conditionId, 0),
                yesAmount,
                ""
            );
            IExchange(exchange).addLiquidityTracking(conditionId, 0, yesAmount);
        }

        if (noAmount > 0) {
            _debitIdleOutcome(conditionId, provider, 1, noAmount, true);
            _creditPostedOutcome(conditionId, provider, 1, noAmount, true);
            IConditionalTokens(conditionalTokens).safeTransferFrom(
                address(this),
                exchange,
                _getOutcomeTokenId(conditionId, 1),
                noAmount,
                ""
            );
            IExchange(exchange).addLiquidityTracking(conditionId, 1, noAmount);
        }

        position.timestamp = block.timestamp;
        _refreshPositionActivity(conditionId, provider, position);

        _emitLiquiditySnapshots(conditionId);
        emit LiquidityAdded(provider, conditionId, yesAmount, noAmount);
    }

    function _postOutcomeLiquidity(bytes32 conditionId, address provider, uint256 outcomeIndex, uint256 amount) internal {
        require(exchange != address(0), "Exchange not set");
        bool isBinary = _isBinaryMarket(conditionId);
        _requireValidOutcome(conditionId, outcomeIndex);
        _trackMarketProvider(conditionId, provider);

        LiquidityPosition storage position = _positions[conditionId][provider];
        require(position.active, "No active position");
        require(
            _idleOutcomeBalances[conditionId][provider][outcomeIndex] >= amount,
            "Insufficient idle inventory"
        );

        _debitIdleOutcome(conditionId, provider, outcomeIndex, amount, isBinary);
        _creditPostedOutcome(conditionId, provider, outcomeIndex, amount, isBinary);

        IConditionalTokens(conditionalTokens).safeTransferFrom(
            address(this),
            exchange,
            _getOutcomeTokenId(conditionId, outcomeIndex),
            amount,
            ""
        );
        IExchange(exchange).addLiquidityTracking(conditionId, outcomeIndex, amount);

        position.timestamp = block.timestamp;
        _refreshPositionActivity(conditionId, provider, position);

        _emitLiquiditySnapshots(conditionId);
        emit OutcomeLiquidityAdded(
            provider,
            conditionId,
            outcomeIndex,
            amount,
            _postedOutcomeBalances[conditionId][provider][outcomeIndex]
        );
    }

    function _pullLiquidity(
        bytes32 conditionId,
        address provider,
        uint256 yesAmount,
        uint256 noAmount
    ) internal {
        require(exchange != address(0), "Exchange not set");
        require(yesAmount > 0 || noAmount > 0, "SecurityGuards: zero amount");

        LiquidityPosition storage position = _positions[conditionId][provider];
        require(position.active, "No active position");
        require(position.yesAmount >= yesAmount, "Insufficient posted YES");
        require(position.noAmount >= noAmount, "Insufficient posted NO");

        if (yesAmount > 0) {
            IExchange(exchange).releaseLiquidity(conditionId, 0, yesAmount, address(this));
            _debitPostedOutcome(conditionId, provider, 0, yesAmount, true);
            _creditIdleOutcome(conditionId, provider, 0, yesAmount, true);
        }

        if (noAmount > 0) {
            IExchange(exchange).releaseLiquidity(conditionId, 1, noAmount, address(this));
            _debitPostedOutcome(conditionId, provider, 1, noAmount, true);
            _creditIdleOutcome(conditionId, provider, 1, noAmount, true);
        }

        position.timestamp = block.timestamp;
        _refreshPositionActivity(conditionId, provider, position);
        _maybeReleaseMarketProvider(conditionId, provider, position);

        _emitLiquiditySnapshots(conditionId);
        emit LiquidityRemoved(provider, conditionId, yesAmount, noAmount);
    }

    function _pullOutcomeLiquidity(bytes32 conditionId, address provider, uint256 outcomeIndex, uint256 amount) internal {
        require(exchange != address(0), "Exchange not set");
        bool isBinary = _isBinaryMarket(conditionId);
        _requireValidOutcome(conditionId, outcomeIndex);

        LiquidityPosition storage position = _positions[conditionId][provider];
        require(position.active, "No active position");
        require(
            _postedOutcomeBalances[conditionId][provider][outcomeIndex] >= amount,
            "Insufficient posted inventory"
        );

        IExchange(exchange).releaseLiquidity(conditionId, outcomeIndex, amount, address(this));
        _debitPostedOutcome(conditionId, provider, outcomeIndex, amount, isBinary);
        _creditIdleOutcome(conditionId, provider, outcomeIndex, amount, isBinary);

        position.timestamp = block.timestamp;
        _refreshPositionActivity(conditionId, provider, position);
        _maybeReleaseMarketProvider(conditionId, provider, position);

        _emitLiquiditySnapshots(conditionId);
        emit OutcomeLiquidityRemoved(
            provider,
            conditionId,
            outcomeIndex,
            amount,
            _postedOutcomeBalances[conditionId][provider][outcomeIndex]
        );
    }

    function _mergePositionForProvider(
        bytes32 conditionId,
        address provider,
        uint256 amount
    ) internal returns (uint256 usdcAmount) {
        LiquidityPosition storage position = _positions[conditionId][provider];
        require(position.active, "No active position");
        require(position.idleYesAmount >= amount, "Insufficient idle YES");
        require(position.idleNoAmount >= amount, "Insufficient idle NO");

        _debitIdleOutcome(conditionId, provider, 0, amount, true);
        _debitIdleOutcome(conditionId, provider, 1, amount, true);

        IConditionalTokens(conditionalTokens).mergePositions(
            IERC20Minimal(collateralToken),
            bytes32(0),
            conditionId,
            _getPartition(2),
            amount
        );

        require(
            IERC20Minimal(collateralToken).transfer(provider, amount),
            "USDC transfer failed"
        );

        if (position.collateralAmount >= amount) {
            position.collateralAmount -= amount;
        } else {
            position.collateralAmount = 0;
        }
        position.timestamp = block.timestamp;
        _refreshPositionActivity(conditionId, provider, position);
        _maybeReleaseMarketProvider(conditionId, provider, position);

        _emitLiquiditySnapshots(conditionId);

        emit PositionMerged(provider, conditionId, amount, amount, amount);
        return amount;
    }

    function _requireBinaryMarket(bytes32 conditionId) internal view {
        IMarketFactory.Market memory market = _getMarket(conditionId);
        require(market.outcomeCount == 2, "LiquidityManager: only binary markets supported");
    }

    function _getEventId(bytes32 conditionId) internal view returns (bytes32) {
        if (marketFactory == address(0)) {
            return bytes32(0);
        }
        return IMarketFactory(marketFactory).getMarketEvent(conditionId);
    }

    function _emitLiquiditySnapshots(bytes32 conditionId) internal {
        bytes32 eventId = _getEventId(conditionId);
        LiquidityTotals memory marketTotals = _marketLiquidity[conditionId];

        emit MarketLiquidityIndexed(
            conditionId,
            eventId,
            marketTotals.idleYesTotal,
            marketTotals.idleNoTotal,
            marketTotals.postedYesTotal,
            marketTotals.postedNoTotal,
            marketTotals.claimableCollateralTotal
        );

        if (eventId != bytes32(0)) {
            _syncEventLiquidity(eventId);
            LiquidityTotals memory eventTotals = _eventLiquidity[eventId];
            IMarketFactory.MarketEvent memory marketEvent = IMarketFactory(marketFactory).getEvent(eventId);

            emit EventLiquidityIndexed(
                eventId,
                marketEvent.negRisk,
                eventTotals.idleYesTotal,
                eventTotals.idleNoTotal,
                eventTotals.postedYesTotal,
                eventTotals.postedNoTotal,
                eventTotals.claimableCollateralTotal,
                marketEvent.marketCount
            );
        }
    }

    function _syncEventLiquidity(bytes32 eventId) internal {
        bytes32[] memory eventMarkets = IMarketFactory(marketFactory).getEventMarkets(eventId);
        LiquidityTotals memory totals;

        for (uint256 i = 0; i < eventMarkets.length; i++) {
            LiquidityTotals memory marketTotals = _marketLiquidity[eventMarkets[i]];
            totals.idleYesTotal += marketTotals.idleYesTotal;
            totals.idleNoTotal += marketTotals.idleNoTotal;
            totals.postedYesTotal += marketTotals.postedYesTotal;
            totals.postedNoTotal += marketTotals.postedNoTotal;
            totals.claimableCollateralTotal += marketTotals.claimableCollateralTotal;
        }

        _eventLiquidity[eventId] = totals;
    }

    function _refreshPositionActivity(
        bytes32 conditionId,
        address provider,
        LiquidityPosition storage position
    ) internal {
        position.active = _hasAnyOutcomeBalance(conditionId, provider) || position.claimableCollateralAmount > 0;
    }

    function _trackMarketProvider(bytes32 conditionId, address provider) internal {
        if (_marketProviderIndex[conditionId][provider] != 0) {
            return;
        }

        _marketProviders[conditionId].push(provider);
        _marketProviderIndex[conditionId][provider] = _marketProviders[conditionId].length;
    }

    function _maybeReleaseMarketProvider(
        bytes32 conditionId,
        address provider,
        LiquidityPosition storage position
    ) internal {
        if (
            _marketProviderIndex[conditionId][provider] == 0 ||
            _hasAnyOutcomeBalance(conditionId, provider) ||
            position.claimableCollateralAmount > 0
        ) {
            return;
        }

        uint256 providerIndex = _marketProviderIndex[conditionId][provider] - 1;
        uint256 lastIndex = _marketProviders[conditionId].length - 1;

        if (providerIndex != lastIndex) {
            address lastProvider = _marketProviders[conditionId][lastIndex];
            _marketProviders[conditionId][providerIndex] = lastProvider;
            _marketProviderIndex[conditionId][lastProvider] = providerIndex + 1;
        }

        _marketProviders[conditionId].pop();
        delete _marketProviderIndex[conditionId][provider];
    }

    function _hasAnyOutcomeBalance(bytes32 conditionId, address provider) internal view returns (bool) {
        IMarketFactory.Market memory market = _getMarket(conditionId);

        for (uint256 i = 0; i < market.outcomeCount; i++) {
            if (
                _idleOutcomeBalances[conditionId][provider][i] > 0
                    || _postedOutcomeBalances[conditionId][provider][i] > 0
            ) {
                return true;
            }
        }

        return false;
    }
}
