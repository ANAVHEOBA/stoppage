// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title SecurityGuards
 * @notice Guards for security (reentrancy, zero address checks)
 */
contract SecurityGuards {
    // Reentrancy guard
    uint256 private constant _NOT_ENTERED = 1;
    uint256 private constant _ENTERED = 2;
    uint256 private _status;
    
    constructor() {
        _status = _NOT_ENTERED;
    }
    
    /**
     * @notice Prevents reentrancy attacks
     */
    modifier nonReentrant() {
        require(_status != _ENTERED, "SecurityGuards: reentrant call");
        _status = _ENTERED;
        _;
        _status = _NOT_ENTERED;
    }
    
    /**
     * @notice Validates address is not zero
     * @param addr The address to validate
     */
    modifier nonZeroAddress(address addr) {
        require(addr != address(0), "SecurityGuards: zero address");
        _;
    }
    
    /**
     * @notice Validates amount is not zero
     * @param amount The amount to validate
     */
    modifier nonZeroAmount(uint256 amount) {
        require(amount > 0, "SecurityGuards: zero amount");
        _;
    }
    
    /**
     * @notice Validates bytes32 is not empty
     * @param value The bytes32 to validate
     */
    modifier nonEmptyBytes32(bytes32 value) {
        require(value != bytes32(0), "SecurityGuards: empty bytes32");
        _;
    }
}
