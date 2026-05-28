#!/bin/bash

# Load environment variables from .env file
if [ -f .env ]; then
    export $(cat .env | grep -v '^#' | xargs)
else
    echo "Error: .env file not found"
    exit 1
fi

# Use Sepolia RPC (public endpoint)
SEPOLIA_RPC="https://rpc.sepolia.org"

if [ -z "$DEPLOYER_ADDRESS" ]; then
    echo "Error: DEPLOYER_ADDRESS not set in .env"
    exit 1
fi

echo "Checking Sepolia balance for: $DEPLOYER_ADDRESS"
echo "RPC URL: $SEPOLIA_RPC"
echo ""

response=$(curl -s -X POST "$SEPOLIA_RPC" \
  -H "Content-Type: application/json" \
  -d "{
    \"jsonrpc\": \"2.0\",
    \"method\": \"eth_getBalance\",
    \"params\": [\"$DEPLOYER_ADDRESS\", \"latest\"],
    \"id\": 1
  }")

balance_hex=$(echo "$response" | grep -o '"result":"[^"]*"' | cut -d'"' -f4)

if [ -z "$balance_hex" ]; then
    echo "Error: Could not parse balance from response"
    echo "Response: $response"
    exit 1
fi

balance_wei=$(printf "%d" "$balance_hex")
balance_eth=$(echo "scale=6; $balance_wei / 1000000000000000000" | bc)

echo "Balance (Wei): $balance_wei"
echo "Balance (Sepolia ETH): $balance_eth"
