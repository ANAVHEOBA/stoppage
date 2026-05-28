// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title MarketGuards
 * @notice Guards for market state validation
 * @dev This contract provides view functions and modifiers for market validation
 * @dev Market storage is managed by MarketFactory, this contract only provides checks
 */
abstract contract MarketGuards {
    // Market storage will be inherited from MarketFactory
    // No duplicate declarations here
    
    /**
     * @notice Check if market is active
     * @param marketId The market ID to check
     * @return bool True if active
     */
    function isMarketActive(bytes32 marketId) public view virtual returns (bool);
    
    /**
     * @notice Check if market exists
     * @param marketId The market ID to check
     * @return bool True if exists
     */
    function marketExists(bytes32 marketId) public view virtual returns (bool);
    
    /**
     * @notice Check if market is resolved
     * @param marketId The market ID to check
     * @return bool True if resolved
     */
    function isMarketResolved(bytes32 marketId) public view virtual returns (bool);
    
    /**
     * @notice Check if market has ended
     * @param marketId The market ID to check
     * @return bool True if ended
     */
    function hasMarketEnded(bytes32 marketId) public view virtual returns (bool);
    
    // Modifiers for use in other contracts
    modifier marketActive(bytes32 marketId) {
        require(isMarketActive(marketId), "MarketGuards: market not active");
        _;
    }
    
    modifier onlyExistingMarket(bytes32 marketId) {
        require(marketExists(marketId), "MarketGuards: market does not exist");
        _;
    }
    
    modifier marketNotResolved(bytes32 marketId) {
        require(!isMarketResolved(marketId), "MarketGuards: market already resolved");
        _;
    }
    
    modifier marketEnded(bytes32 marketId) {
        require(hasMarketEnded(marketId), "MarketGuards: market not ended");
        _;
    }
}
