#!/usr/bin/env node

require('dotenv').config();
const https = require('https');

const RPC_URL = process.env.MONAD_TESTNET_RPC_URL;
const ADDRESS = process.env.DEPLOYER_ADDRESS;

if (!RPC_URL || !ADDRESS) {
  console.error('Error: Missing required environment variables');
  console.error('Please ensure MONAD_TESTNET_RPC_URL and DEPLOYER_ADDRESS are set in .env');
  process.exit(1);
}

const rpcRequest = {
  jsonrpc: '2.0',
  method: 'eth_getBalance',
  params: [ADDRESS, 'latest'],
  id: 1
};

const url = new URL(RPC_URL);
const postData = JSON.stringify(rpcRequest);

const options = {
  hostname: url.hostname,
  port: url.port || 443,
  path: url.pathname,
  method: 'POST',
  headers: {
    'Content-Type': 'application/json',
    'Content-Length': Buffer.byteLength(postData)
  }
};

console.log(`Checking balance for: ${ADDRESS}`);
console.log(`RPC URL: ${RPC_URL}\n`);

const req = https.request(options, (res) => {
  let data = '';

  res.on('data', (chunk) => {
    data += chunk;
  });

  res.on('end', () => {
    try {
      const response = JSON.parse(data);
      
      if (response.error) {
        console.error('RPC Error:', response.error.message);
        process.exit(1);
      }

      const balanceWei = BigInt(response.result);
      const balanceEth = Number(balanceWei) / 1e18;

      console.log('Balance (Wei):', balanceWei.toString());
      console.log('Balance (MON):', balanceEth.toFixed(6));
    } catch (error) {
      console.error('Error parsing response:', error.message);
      console.error('Response:', data);
      process.exit(1);
    }
  });
});

req.on('error', (error) => {
  console.error('Request failed:', error.message);
  process.exit(1);
});

req.write(postData);
req.end();
