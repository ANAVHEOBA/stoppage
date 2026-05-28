#!/bin/bash

# Load environment variables from .env file
if [ -f .env ]; then
    export $(cat .env | grep -v '^#' | xargs)
else
    echo "Error: .env file not found"
    exit 1
fi

# Check required variables
if [ -z "$MONAD_TESTNET_RPC_URL" ] || [ -z "$DEPLOYER_ADDRESS" ]; then
    echo "Error: Missing required environment variables"
    echo "Please ensure MONAD_TESTNET_RPC_URL and DEPLOYER_ADDRESS are set in .env"
    exit 1
fi

echo "Checking balance for: $DEPLOYER_ADDRESS"
echo "RPC URL: $MONAD_TESTNET_RPC_URL"
echo ""

if ! command -v cast >/dev/null 2>&1; then
    echo "Error: cast is required to check balances accurately"
    exit 1
fi

balance_wei=$(cast balance "$DEPLOYER_ADDRESS" --rpc-url "$MONAD_TESTNET_RPC_URL")
if [ $? -ne 0 ] || [ -z "$balance_wei" ]; then
    echo "Error: Failed to fetch balance from RPC endpoint"
    exit 1
fi

balance_mon=$(cast balance "$DEPLOYER_ADDRESS" --ether --rpc-url "$MONAD_TESTNET_RPC_URL")
if [ $? -ne 0 ] || [ -z "$balance_mon" ]; then
    echo "Error: Failed to convert balance to MON"
    exit 1
fi

echo "Balance (Wei): $balance_wei"
echo "Balance (MON): $balance_mon"
