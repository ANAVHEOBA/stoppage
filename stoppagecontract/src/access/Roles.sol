// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./IRoles.sol";

/**
 * @title Roles
 * @notice Base contract for role-based access control
 */
contract Roles is IRoles {
    // Role definitions
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");
    bytes32 public constant ORACLE_ROLE = keccak256("ORACLE_ROLE");
    bytes32 public constant MARKET_MAKER_ROLE = keccak256("MARKET_MAKER_ROLE");
    
    // Role storage: role => account => hasRole
    mapping(bytes32 => mapping(address => bool)) private _roles;
    
    /**
     * @notice Check if an account has a specific role
     * @param role The role to check
     * @param account The account to check
     * @return bool True if account has role
     */
    function hasRole(bytes32 role, address account) public view override returns (bool) {
        return _roles[role][account];
    }
    
    /**
     * @notice Internal function to grant a role
     * @param role The role to grant
     * @param account The account to grant role to
     */
    function _grantRole(bytes32 role, address account) internal {
        if (!hasRole(role, account)) {
            _roles[role][account] = true;
            emit RoleGranted(role, account, msg.sender);
        }
    }
    
    /**
     * @notice Internal function to revoke a role
     * @param role The role to revoke
     * @param account The account to revoke role from
     */
    function _revokeRole(bytes32 role, address account) internal {
        if (hasRole(role, account)) {
            _roles[role][account] = false;
            emit RoleRevoked(role, account, msg.sender);
        }
    }
}
