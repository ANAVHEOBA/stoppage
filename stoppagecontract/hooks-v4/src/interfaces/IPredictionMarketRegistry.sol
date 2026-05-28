// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IPredictionMarketRegistry {
    function marketExists(bytes32 conditionId) external view returns (bool);

    function isMarketActive(bytes32 conditionId) external view returns (bool);
}
