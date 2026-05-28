// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./Roles.sol";
import "./IAccessControl.sol";

/**
 * @title AccessControl
 * @notice Main access control contract with role management and emergency pause
 */
contract AccessControl is Roles, IAccessControl {
    address public admin;
    address public pendingAdmin;
    bool private _paused;
    
    constructor() {
        admin = msg.sender;
        _grantRole(ADMIN_ROLE, msg.sender);
    }
    
    // Modifiers
    modifier onlyAdmin() {
        require(hasRole(ADMIN_ROLE, msg.sender), "AccessControl: caller is not admin");
        _;
    }
    
    modifier onlyRole(bytes32 role) {
        require(hasRole(role, msg.sender), "AccessControl: insufficient permissions");
        _;
    }
    
    modifier whenNotPaused() {
        require(!_paused, "AccessControl: paused");
        _;
    }
    
    modifier whenPaused() {
        require(_paused, "AccessControl: not paused");
        _;
    }
    
    /**
     * @notice Grant a role to an account
     * @param role The role to grant
     * @param account The account to grant role to
     */
    function grantRole(bytes32 role, address account) external override onlyAdmin {
        require(account != address(0), "AccessControl: zero address");
        _grantRole(role, account);
    }
    
    /**
     * @notice Revoke a role from an account
     * @param role The role to revoke
     * @param account The account to revoke role from
     */
    function revokeRole(bytes32 role, address account) external override onlyAdmin {
        _revokeRole(role, account);
    }
    
    /**
     * @notice Renounce a role (caller renounces their own role)
     * @param role The role to renounce
     */
    function renounceRole(bytes32 role) external override {
        _revokeRole(role, msg.sender);
    }
    
    /**
     * @notice Transfer admin to a new address (2-step process)
     * @param newAdmin The new admin address
     */
    function transferAdmin(address newAdmin) external override onlyAdmin {
        require(newAdmin != address(0), "AccessControl: zero address");
        pendingAdmin = newAdmin;
    }
    
    /**
     * @notice Accept admin role (called by pending admin)
     */
    function acceptAdmin() external override {
        require(msg.sender == pendingAdmin, "AccessControl: not pending admin");
        
        address oldAdmin = admin;
        admin = pendingAdmin;
        pendingAdmin = address(0);
        
        _revokeRole(ADMIN_ROLE, oldAdmin);
        _grantRole(ADMIN_ROLE, admin);
        
        emit AdminTransferred(oldAdmin, admin);
    }
    
    /**
     * @notice Pause the contract (emergency)
     */
    function pause() external override onlyAdmin {
        _paused = true;
        emit Paused(msg.sender);
    }
    
    /**
     * @notice Unpause the contract
     */
    function unpause() external override onlyAdmin {
        _paused = false;
        emit Unpaused(msg.sender);
    }
    
    /**
     * @notice Check if contract is paused
     * @return bool True if paused
     */
    function paused() external view override returns (bool) {
        return _paused;
    }
}
