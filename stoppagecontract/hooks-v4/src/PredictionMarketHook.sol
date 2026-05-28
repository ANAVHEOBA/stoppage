// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {BaseHook} from "@openzeppelin/uniswap-hooks/src/base/BaseHook.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";
import {BalanceDelta, BalanceDeltaLibrary} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {BeforeSwapDelta, BeforeSwapDeltaLibrary} from "@uniswap/v4-core/src/types/BeforeSwapDelta.sol";
import {SwapParams, ModifyLiquidityParams} from "@uniswap/v4-core/src/types/PoolOperation.sol";
import {IPredictionMarketRegistry} from "./interfaces/IPredictionMarketRegistry.sol";
import {IPredictionPriceBook} from "./interfaces/IPredictionPriceBook.sol";

contract PredictionMarketHook is BaseHook {
    using PoolIdLibrary for PoolKey;
    using StateLibrary for IPoolManager;
    using BalanceDeltaLibrary for BalanceDelta;

    struct PoolBinding {
        bytes32 conditionId;
        uint256 outcomeIndex;
        bool outcomeIsCurrency0;
        bool exists;
    }

    address public admin;
    IPredictionMarketRegistry public immutable marketRegistry;
    IPredictionPriceBook public priceBook;

    mapping(PoolId => PoolBinding) private _bindings;
    mapping(bytes32 => mapping(uint256 => PoolId)) private _marketPools;

    event AdminTransferred(address indexed previousAdmin, address indexed newAdmin);
    event PriceBookUpdated(address indexed priceBook);
    event PoolRegistered(
        PoolId indexed poolId,
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        bool outcomeIsCurrency0
    );
    event PoolUnregistered(PoolId indexed poolId, bytes32 indexed conditionId, uint256 indexed outcomeIndex);
    event MarketSwapObserved(
        PoolId indexed poolId,
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        uint256 tradePriceBps,
        int24 tick,
        uint160 sqrtPriceX96,
        uint128 liquidity,
        uint256 outcomeAmount,
        uint256 quoteAmount
    );

    modifier onlyAdmin() {
        require(msg.sender == admin, "PredictionMarketHook: not admin");
        _;
    }

    constructor(IPoolManager poolManager_, IPredictionMarketRegistry marketRegistry_, IPredictionPriceBook priceBook_)
        BaseHook(poolManager_)
    {
        require(address(marketRegistry_) != address(0), "PredictionMarketHook: invalid registry");

        admin = msg.sender;
        marketRegistry = marketRegistry_;
        priceBook = priceBook_;
    }

    function getHookPermissions() public pure override returns (Hooks.Permissions memory) {
        return Hooks.Permissions({
            beforeInitialize: false,
            afterInitialize: false,
            beforeAddLiquidity: true,
            afterAddLiquidity: false,
            beforeRemoveLiquidity: false,
            afterRemoveLiquidity: false,
            beforeSwap: true,
            afterSwap: true,
            beforeDonate: false,
            afterDonate: false,
            beforeSwapReturnDelta: false,
            afterSwapReturnDelta: false,
            afterAddLiquidityReturnDelta: false,
            afterRemoveLiquidityReturnDelta: false
        });
    }

    function transferAdmin(address newAdmin) external onlyAdmin {
        require(newAdmin != address(0), "PredictionMarketHook: invalid admin");

        address previousAdmin = admin;
        admin = newAdmin;

        emit AdminTransferred(previousAdmin, newAdmin);
    }

    function setPriceBook(IPredictionPriceBook priceBook_) external onlyAdmin {
        priceBook = priceBook_;
        emit PriceBookUpdated(address(priceBook_));
    }

    function registerPool(PoolKey calldata key, bytes32 conditionId, uint256 outcomeIndex, bool outcomeIsCurrency0)
        external
        onlyAdmin
    {
        require(address(key.hooks) == address(this), "PredictionMarketHook: wrong hook");
        require(marketRegistry.marketExists(conditionId), "PredictionMarketHook: market missing");

        PoolId poolId = key.toId();
        _bindings[poolId] = PoolBinding({
            conditionId: conditionId,
            outcomeIndex: outcomeIndex,
            outcomeIsCurrency0: outcomeIsCurrency0,
            exists: true
        });
        _marketPools[conditionId][outcomeIndex] = poolId;

        emit PoolRegistered(poolId, conditionId, outcomeIndex, outcomeIsCurrency0);
    }

    function unregisterPool(PoolKey calldata key) external onlyAdmin {
        PoolId poolId = key.toId();
        PoolBinding memory binding = _bindings[poolId];
        require(binding.exists, "PredictionMarketHook: pool missing");

        _marketPools[binding.conditionId][binding.outcomeIndex] = PoolId.wrap(bytes32(0));
        delete _bindings[poolId];

        emit PoolUnregistered(poolId, binding.conditionId, binding.outcomeIndex);
    }

    function getPoolBinding(PoolKey calldata key) external view returns (PoolBinding memory binding) {
        return _bindings[key.toId()];
    }

    function getPoolId(bytes32 conditionId, uint256 outcomeIndex) external view returns (PoolId) {
        return _marketPools[conditionId][outcomeIndex];
    }

    function _beforeAddLiquidity(address, PoolKey calldata key, ModifyLiquidityParams calldata, bytes calldata)
        internal
        view
        override
        returns (bytes4)
    {
        _requireMarketActive(key.toId());
        return BaseHook.beforeAddLiquidity.selector;
    }

    function _beforeSwap(address, PoolKey calldata key, SwapParams calldata, bytes calldata)
        internal
        view
        override
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        _requireMarketActive(key.toId());
        return (BaseHook.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, 0);
    }

    function _afterSwap(address, PoolKey calldata key, SwapParams calldata, BalanceDelta delta, bytes calldata)
        internal
        override
        returns (bytes4, int128)
    {
        PoolId poolId = key.toId();
        PoolBinding memory binding = _bindings[poolId];

        if (!binding.exists) {
            return (BaseHook.afterSwap.selector, 0);
        }

        (uint256 outcomeAmount, uint256 quoteAmount, uint256 tradePriceBps) = _tradeMetrics(binding, delta);

        if (tradePriceBps == 0) {
            return (BaseHook.afterSwap.selector, 0);
        }

        (uint160 sqrtPriceX96, int24 tick,,) = poolManager.getSlot0(poolId);
        uint128 liquidity = poolManager.getLiquidity(poolId);

        if (address(priceBook) != address(0)) {
            priceBook.recordHookTrade(
                binding.conditionId,
                binding.outcomeIndex,
                tradePriceBps,
                tick,
                sqrtPriceX96,
                liquidity,
                outcomeAmount,
                quoteAmount
            );
        }

        emit MarketSwapObserved(
            poolId,
            binding.conditionId,
            binding.outcomeIndex,
            tradePriceBps,
            tick,
            sqrtPriceX96,
            liquidity,
            outcomeAmount,
            quoteAmount
        );

        return (BaseHook.afterSwap.selector, 0);
    }

    function _requireMarketActive(PoolId poolId) internal view {
        PoolBinding memory binding = _bindings[poolId];
        require(binding.exists, "PredictionMarketHook: pool missing");
        require(marketRegistry.isMarketActive(binding.conditionId), "PredictionMarketHook: market inactive");
    }

    function _tradeMetrics(PoolBinding memory binding, BalanceDelta delta)
        internal
        pure
        returns (uint256 outcomeAmount, uint256 quoteAmount, uint256 tradePriceBps)
    {
        uint256 amount0 = _abs(delta.amount0());
        uint256 amount1 = _abs(delta.amount1());

        if (amount0 == 0 || amount1 == 0) {
            return (0, 0, 0);
        }

        if (binding.outcomeIsCurrency0) {
            outcomeAmount = amount0;
            quoteAmount = amount1;
        } else {
            outcomeAmount = amount1;
            quoteAmount = amount0;
        }

        if (outcomeAmount == 0) {
            return (0, 0, 0);
        }

        tradePriceBps = (quoteAmount * 10_000) / outcomeAmount;
        if (tradePriceBps > 10_000) {
            tradePriceBps = 10_000;
        }
    }

    function _abs(int128 value) internal pure returns (uint256) {
        int256 signedValue = int256(value);
        return uint256(signedValue >= 0 ? signedValue : -signedValue);
    }
}
