// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title IRoles
 * @notice Interface for role definitions and management
 */
interface IRoles {
    // Events
    event RoleGranted(bytes32 indexed role, address indexed account, address indexed sender);
    event RoleRevoked(bytes32 indexed role, address indexed account, address indexed sender);
    
    // Role getters
    function ADMIN_ROLE() external pure returns (bytes32);
    function OPERATOR_ROLE() external pure returns (bytes32);
    function ORACLE_ROLE() external pure returns (bytes32);
    function MARKET_MAKER_ROLE() external pure returns (bytes32);
    
    // Role checks
    function hasRole(bytes32 role, address account) external view returns (bool);
}
