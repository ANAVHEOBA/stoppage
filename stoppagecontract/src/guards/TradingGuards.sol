// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./IGuards.sol";

/**
 * @title TradingGuards
 * @notice Guards for trade validation (amount limits, rate limiting)
 */
contract TradingGuards is IGuards {
    // Trade limits
    uint256 public minTradeAmount = 0.5e6;      // $0.50 USDC (6 decimals)
    uint256 public maxTradeAmount = 10000e6;    // $10,000 USDC
    
    // Rate limiting
    uint256 public tradeCooldown = 1 seconds;
    mapping(address => uint256) public lastTradeTime;
    
    /**
     * @notice Validate trade amount is within limits
     * @param amount The trade amount to validate
     * @return bool True if valid
     */
    function validateTradeAmount(uint256 amount) external view override returns (bool) {
        return amount >= minTradeAmount && amount <= maxTradeAmount;
    }
    
    /**
     * @notice Validate user is not rate limited
     * @param user The user address to check
     * @return bool True if not rate limited
     */
    function validateRateLimit(address user) external view override returns (bool) {
        return block.timestamp >= lastTradeTime[user] + tradeCooldown;
    }
    
    /**
     * @notice Validate market is active (implemented in MarketGuards)
     * @param marketId The market ID to check
     * @return bool True if active
     */
    function validateMarketActive(bytes32 marketId) external view virtual override returns (bool) {
        // This will be overridden by MarketGuards
        return true;
    }
    
    /**
     * @notice Get minimum trade amount
     * @return uint256 Minimum trade amount
     */
    function getMinTradeAmount() external view override returns (uint256) {
        return minTradeAmount;
    }
    
    /**
     * @notice Get maximum trade amount
     * @return uint256 Maximum trade amount
     */
    function getMaxTradeAmount() external view override returns (uint256) {
        return maxTradeAmount;
    }
    
    /**
     * @notice Get trade cooldown period
     * @return uint256 Cooldown in seconds
     */
    function getTradeCooldown() external view override returns (uint256) {
        return tradeCooldown;
    }
    
    // Modifiers for use in other contracts
    modifier validTradeAmount(uint256 amount) {
        require(amount >= minTradeAmount, "TradingGuards: amount too small");
        require(amount <= maxTradeAmount, "TradingGuards: amount too large");
        _;
    }
    
    modifier rateLimited() {
        require(
            block.timestamp >= lastTradeTime[msg.sender] + tradeCooldown,
            "TradingGuards: rate limited"
        );
        lastTradeTime[msg.sender] = block.timestamp;
        _;
    }
    
    /**
     * @notice Internal function to update min trade amount
     * @param newAmount New minimum trade amount
     */
    function _setMinTradeAmount(uint256 newAmount) internal {
        uint256 oldAmount = minTradeAmount;
        minTradeAmount = newAmount;
        emit MinTradeAmountUpdated(oldAmount, newAmount);
    }
    
    /**
     * @notice Internal function to update max trade amount
     * @param newAmount New maximum trade amount
     */
    function _setMaxTradeAmount(uint256 newAmount) internal {
        uint256 oldAmount = maxTradeAmount;
        maxTradeAmount = newAmount;
        emit MaxTradeAmountUpdated(oldAmount, newAmount);
    }
    
    /**
     * @notice Internal function to update trade cooldown
     * @param newCooldown New cooldown period
     */
    function _setTradeCooldown(uint256 newCooldown) internal {
        uint256 oldCooldown = tradeCooldown;
        tradeCooldown = newCooldown;
        emit TradeCooldownUpdated(oldCooldown, newCooldown);
    }
}
