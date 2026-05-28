// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title IAccessControl
 * @notice Interface for access control management
 */
interface IAccessControl {
    // Role management
    function grantRole(bytes32 role, address account) external;
    function revokeRole(bytes32 role, address account) external;
    function renounceRole(bytes32 role) external;
    
    // Admin transfer (2-step process)
    function transferAdmin(address newAdmin) external;
    function acceptAdmin() external;
    
    // Emergency pause
    function pause() external;
    function unpause() external;
    function paused() external view returns (bool);
    
    // Events
    event AdminTransferred(address indexed previousAdmin, address indexed newAdmin);
    event Paused(address account);
    event Unpaused(address account);
}
