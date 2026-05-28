// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../interfaces/IERC1271.sol";
import "./Exchange.sol";

/**
 * @title ExchangeV2
 * @notice Smart-account-aware exchange intended for orderbook settlement.
 * @dev Keep LiquidityManager attached to the legacy Exchange unless you are
 *      performing an explicit liquidity migration.
 */
contract ExchangeV2 is Exchange {
    bytes4 private constant _ERC1271_MAGIC_VALUE = 0x1626ba7e;

    constructor(address _conditionalTokens, address _collateralToken) Exchange(_conditionalTokens, _collateralToken) {}

    function _validateMakerSignature(address maker, bytes32 digest, bytes calldata signature)
        internal
        view
        override
        returns (bool)
    {
        if (maker.code.length == 0) {
            return super._validateMakerSignature(maker, digest, signature);
        }

        try IERC1271(maker).isValidSignature(digest, signature) returns (bytes4 magicValue) {
            return magicValue == _ERC1271_MAGIC_VALUE;
        } catch {
            return false;
        }
    }
}
