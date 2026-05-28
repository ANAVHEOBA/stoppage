// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title IGuards
 * @notice Interface for validation guards
 */
interface IGuards {
    // Trade validation
    function validateTradeAmount(uint256 amount) external view returns (bool);
    function validateMarketActive(bytes32 marketId) external view returns (bool);
    function validateRateLimit(address user) external view returns (bool);
    
    // Configuration getters
    function getMinTradeAmount() external view returns (uint256);
    function getMaxTradeAmount() external view returns (uint256);
    function getTradeCooldown() external view returns (uint256);
    
    // Events
    event MinTradeAmountUpdated(uint256 oldAmount, uint256 newAmount);
    event MaxTradeAmountUpdated(uint256 oldAmount, uint256 newAmount);
    event TradeCooldownUpdated(uint256 oldCooldown, uint256 newCooldown);
}
