// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../guards/SecurityGuards.sol";
import "../interfaces/IConditionalTokens.sol";
import "../interfaces/IERC20Minimal.sol";
import "../market/IMarketFactory.sol";
import "../utils/ERC1155Holder.sol";
import "./IRedemption.sol";

/**
 * @title Redemption
 * @notice Handles redemption of winning positions after market resolution
 * @dev Wraps Gnosis CTF redeemPositions with simplified interface
 */
contract Redemption is SecurityGuards, ERC1155Holder, IRedemption {
    // Gnosis Conditional Tokens contract
    address public immutable conditionalTokens;
    
    // Collateral token (USDC)
    address public immutable collateralToken;
    
    // Market Factory (to check resolution status)
    address public immutable marketFactory;
    
    constructor(
        address _conditionalTokens,
        address _collateralToken,
        address _marketFactory
    ) {
        require(_conditionalTokens != address(0), "Invalid CTF address");
        require(_collateralToken != address(0), "Invalid collateral address");
        require(_marketFactory != address(0), "Invalid factory address");
        
        conditionalTokens = _conditionalTokens;
        collateralToken = _collateralToken;
        marketFactory = _marketFactory;
    }
    
    /**
     * @notice Redeem positions for resolved market
     * @param conditionId The condition ID
     * @param indexSets Array of index sets to redeem
     * @return payoutAmount Amount of USDC received
     */
    function redeemPosition(
        bytes32 conditionId,
        uint256[] calldata indexSets
    )
        external
        override
        nonReentrant
        nonEmptyBytes32(conditionId)
        returns (uint256 payoutAmount)
    {
        // Check market is resolved
        require(_isMarketResolved(conditionId), "Market not resolved");

        payoutAmount = _redeemFullBalances(conditionId, indexSets, msg.sender);

        emit PositionRedeemed(msg.sender, conditionId, payoutAmount);
        
        return payoutAmount;
    }
    
    /**
     * @notice Simplified redemption - automatically redeems winning outcome
     * @param conditionId The condition ID
     * @return payoutAmount Amount of USDC received
     */
    function redeemWinningOutcome(
        bytes32 conditionId
    )
        external
        override
        nonReentrant
        nonEmptyBytes32(conditionId)
        returns (uint256 payoutAmount)
    {
        // Check market is resolved
        require(_isMarketResolved(conditionId), "Market not resolved");
        
        // Get winning outcome
        uint256 winningOutcome = _getWinningOutcome(conditionId);
        
        // Create index set for winning outcome
        uint256[] memory indexSets = new uint256[](1);
        indexSets[0] = uint256(1) << winningOutcome; // Convert to bit mask

        payoutAmount = _redeemFullBalances(conditionId, indexSets, msg.sender);

        emit PositionRedeemed(msg.sender, conditionId, payoutAmount);
        
        return payoutAmount;
    }
    
    /**
     * @notice Get potential payout amount for an account
     * @param conditionId The condition ID
     * @param account The account address
     * @return amount Potential payout amount
     */
    function getPayoutAmount(
        bytes32 conditionId,
        address account
    )
        external
        view
        override
        returns (uint256 amount)
    {
        if (!_isMarketResolved(conditionId)) {
            return 0;
        }
        
        uint256 winningOutcome = _getWinningOutcome(conditionId);
        uint256 tokenId = _getTokenId(conditionId, winningOutcome);
        
        // Payout = balance of winning tokens (1:1 with USDC)
        return IConditionalTokens(conditionalTokens).balanceOf(account, tokenId);
    }
    
    /**
     * @notice Check if account can redeem
     * @param conditionId The condition ID
     * @param account The account address
     * @return bool True if can redeem
     */
    function canRedeem(
        bytes32 conditionId,
        address account
    )
        external
        view
        override
        returns (bool)
    {
        if (!_isMarketResolved(conditionId)) {
            return false;
        }
        
        uint256 winningOutcome = _getWinningOutcome(conditionId);
        uint256 tokenId = _getTokenId(conditionId, winningOutcome);
        
        return IConditionalTokens(conditionalTokens).balanceOf(account, tokenId) > 0;
    }
    
    /**
     * @notice Internal function to check if market is resolved
     * @param conditionId The condition ID
     * @return bool True if resolved
     */
    function _isMarketResolved(bytes32 conditionId) 
        internal 
        view 
        returns (bool) 
    {
        return IMarketFactory(marketFactory).isMarketResolved(conditionId);
    }
    
    /**
     * @notice Internal function to get winning outcome
     * @param conditionId The condition ID
     * @return uint256 Winning outcome index
     */
    function _getWinningOutcome(bytes32 conditionId) 
        internal 
        view 
        returns (uint256) 
    {
        return IMarketFactory(marketFactory).getMarket(conditionId).winningOutcome;
    }
    
    /**
     * @notice Internal function to get token ID
     * @param conditionId The condition ID
     * @param outcomeIndex The outcome index
     * @return uint256 The token ID
     */
    function _getTokenId(bytes32 conditionId, uint256 outcomeIndex) 
        internal 
        view 
        returns (uint256) 
    {
        bytes32 collectionId = IConditionalTokens(conditionalTokens).getCollectionId(
            bytes32(0),
            conditionId,
            uint256(1) << outcomeIndex
        );
        
        return IConditionalTokens(conditionalTokens).getPositionId(
            IERC20Minimal(collateralToken),
            collectionId
        );
    }

    function _redeemFullBalances(
        bytes32 conditionId,
        uint256[] memory indexSets,
        address account
    ) internal returns (uint256 payoutAmount) {
        uint256 positionCount = indexSets.length;
        require(positionCount > 0, "No index sets provided");

        uint256 totalTokenAmount = 0;
        for (uint256 i = 0; i < positionCount; i++) {
            uint256 outcomeIndex = _indexSetToOutcomeIndex(indexSets[i]);
            uint256 tokenId = _getTokenId(conditionId, outcomeIndex);
            uint256 balance = IConditionalTokens(conditionalTokens).balanceOf(account, tokenId);
            if (balance == 0) {
                continue;
            }

            totalTokenAmount += balance;
            IConditionalTokens(conditionalTokens).safeTransferFrom(
                account,
                address(this),
                tokenId,
                balance,
                ""
            );
        }

        require(totalTokenAmount > 0, "No redeemable balance");

        uint256 collateralBefore = IERC20Minimal(collateralToken).balanceOf(address(this));
        IConditionalTokens(conditionalTokens).redeemPositions(
            IERC20Minimal(collateralToken),
            bytes32(0),
            conditionId,
            indexSets
        );

        payoutAmount = IERC20Minimal(collateralToken).balanceOf(address(this)) - collateralBefore;
        require(
            IERC20Minimal(collateralToken).transfer(account, payoutAmount),
            "Collateral transfer failed"
        );
    }

    function _indexSetToOutcomeIndex(uint256 indexSet) internal pure returns (uint256 outcomeIndex) {
        require(indexSet != 0 && (indexSet & (indexSet - 1)) == 0, "Invalid index set");

        while (indexSet > 1) {
            indexSet >>= 1;
            outcomeIndex += 1;
        }
    }
}
