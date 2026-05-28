// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IMarketTokenRegistry {
    function marketExists(bytes32 conditionId) external view returns (bool);

    function getTokenIds(bytes32 conditionId) external view returns (uint256[] memory);
}
