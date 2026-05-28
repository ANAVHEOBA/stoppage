// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title IRedemption
 * @notice Interface for redeeming winning positions
 */
interface IRedemption {
    // Redemption functions
    function redeemPosition(
        bytes32 conditionId,
        uint256[] calldata indexSets
    ) external returns (uint256 payoutAmount);
    
    function redeemWinningOutcome(
        bytes32 conditionId
    ) external returns (uint256 payoutAmount);
    
    // Query functions
    function getPayoutAmount(
        bytes32 conditionId,
        address account
    ) external view returns (uint256 amount);
    
    function canRedeem(
        bytes32 conditionId,
        address account
    ) external view returns (bool);
    
    // Events
    event PositionRedeemed(
        address indexed redeemer,
        bytes32 indexed conditionId,
        uint256 payoutAmount
    );
}
