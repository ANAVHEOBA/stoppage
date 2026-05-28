#!/usr/bin/env node

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const DEFAULT_GAS_LIMIT = 21000n;

function printUsage() {
  console.log(`Usage: node script/sweepWallets.js --wallets <path> --to <address> [options]

Sweeps the native MON balance from multiple wallets into a single recipient.
The script subtracts gas cost and sends the remaining spendable balance.

Required:
  -w, --wallets <path>    Path to a local JSON file containing wallet objects
  -t, --to <address>      Recipient address

Options:
  -r, --rpc-url <url>     RPC URL. Defaults to MONAD_TESTNET_RPC_URL from .env/.shell
      --gas-limit <wei>   Gas limit per transfer. Default: 21000
      --keep-wei <wei>    Amount of wei to leave behind in each wallet. Default: 0
      --execute           Actually broadcast transactions
  -h, --help              Show this help message

Wallet file shape:
  [
    { "privateKey": "0x..." },
    { "private_key": "0x..." }
  ]

Default mode is dry-run. Review the plan first, then rerun with --execute.

Examples:
  node script/sweepWallets.js --wallets wallets.local.json --to 0xYourWallet
  node script/sweepWallets.js --wallets wallets.local.json --to 0xYourWallet --execute
`);
}

function fail(message, details) {
  console.error(message);

  if (details) {
    console.error(details);
  }

  process.exit(1);
}

function loadEnvFile() {
  const envPath = path.resolve(process.cwd(), '.env');

  if (!fs.existsSync(envPath)) {
    return;
  }

  const lines = fs.readFileSync(envPath, 'utf8').split(/\r?\n/);

  for (const line of lines) {
    const trimmed = line.trim();

    if (!trimmed || trimmed.startsWith('#')) {
      continue;
    }

    const equalsIndex = trimmed.indexOf('=');

    if (equalsIndex === -1) {
      continue;
    }

    const key = trimmed.slice(0, equalsIndex).trim();
    let value = trimmed.slice(equalsIndex + 1).trim();

    if (!key || process.env[key] !== undefined) {
      continue;
    }

    if (
      (value.startsWith('"') && value.endsWith('"')) ||
      (value.startsWith("'") && value.endsWith("'"))
    ) {
      value = value.slice(1, -1);
    }

    process.env[key] = value;
  }
}

function parsePositiveBigInt(label, value) {
  if (!/^\d+$/.test(value)) {
    fail(`${label} must be a non-negative integer in wei`);
  }

  return BigInt(value);
}

function parseArgs(argv) {
  const options = {
    walletsPath: null,
    to: null,
    rpcUrl: null,
    gasLimit: DEFAULT_GAS_LIMIT,
    keepWei: 0n,
    execute: false
  };

  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];

    if (arg === '--help' || arg === '-h') {
      printUsage();
      process.exit(0);
    }

    if (arg === '--wallets' || arg === '-w') {
      options.walletsPath = argv[i + 1];
      i += 1;
      continue;
    }

    if (arg === '--to' || arg === '-t') {
      options.to = argv[i + 1];
      i += 1;
      continue;
    }

    if (arg === '--rpc-url' || arg === '-r') {
      options.rpcUrl = argv[i + 1];
      i += 1;
      continue;
    }

    if (arg === '--gas-limit') {
      options.gasLimit = parsePositiveBigInt('--gas-limit', argv[i + 1] || '');
      i += 1;
      continue;
    }

    if (arg === '--keep-wei') {
      options.keepWei = parsePositiveBigInt('--keep-wei', argv[i + 1] || '');
      i += 1;
      continue;
    }

    if (arg === '--execute') {
      options.execute = true;
      continue;
    }

    fail(`Unknown argument: ${arg}`);
  }

  if (!options.walletsPath) {
    fail('Missing required argument: --wallets <path>');
  }

  if (!options.to) {
    fail('Missing required argument: --to <address>');
  }

  loadEnvFile();
  options.rpcUrl = options.rpcUrl || process.env.MONAD_TESTNET_RPC_URL || process.env.ETH_RPC_URL;

  if (!options.rpcUrl) {
    fail('Missing RPC URL. Set MONAD_TESTNET_RPC_URL in .env or pass --rpc-url <url>');
  }

  if (!/^0x[a-fA-F0-9]{40}$/.test(options.to)) {
    fail('Recipient address is not a valid EVM address');
  }

  return options;
}

function runCast(args, options = {}) {
  const result = spawnSync('cast', args, {
    encoding: 'utf8'
  });

  if (result.error) {
    if (result.error.code === 'ENOENT') {
      fail('`cast` was not found. Install Foundry first: https://book.getfoundry.sh/getting-started/installation');
    }

    fail(`Failed to run cast ${args[0]}`, result.error.message);
  }

  if (result.status !== 0 && !options.allowFailure) {
    fail(`cast ${args[0]} failed`, result.stderr.trim() || result.stdout.trim());
  }

  return result;
}

function deriveAddress(privateKey) {
  const result = runCast(['wallet', 'address', '--private-key', privateKey]);
  return result.stdout.trim();
}

function getBalanceWei(address, rpcUrl) {
  const result = runCast(['balance', address, '--rpc-url', rpcUrl]);
  return BigInt(result.stdout.trim());
}

function getGasPriceWei(rpcUrl) {
  const result = runCast(['gas-price', '--rpc-url', rpcUrl]);
  return BigInt(result.stdout.trim());
}

function loadWallets(walletsPath) {
  const resolvedPath = path.resolve(process.cwd(), walletsPath);

  if (!fs.existsSync(resolvedPath)) {
    fail(`Wallet file not found: ${resolvedPath}`);
  }

  let parsed;

  try {
    parsed = JSON.parse(fs.readFileSync(resolvedPath, 'utf8'));
  } catch (error) {
    fail(`Failed to parse wallet file: ${resolvedPath}`, error.message);
  }

  if (!Array.isArray(parsed) || parsed.length === 0) {
    fail('Wallet file must contain a non-empty JSON array');
  }

  return parsed.map((entry, index) => {
    if (!entry || typeof entry !== 'object') {
      fail(`Wallet entry ${index + 1} is not an object`);
    }

    const privateKey = entry.privateKey || entry.private_key;

    if (typeof privateKey !== 'string' || !/^0x[a-fA-F0-9]{64}$/.test(privateKey)) {
      fail(`Wallet entry ${index + 1} is missing a valid privateKey/private_key`);
    }

    return {
      index: Number.isInteger(entry.index) ? entry.index : index + 1,
      privateKey
    };
  });
}

function buildPlan(wallet, rpcUrl, to, gasLimit, keepWei) {
  const from = deriveAddress(wallet.privateKey);

  if (!/^0x[a-fA-F0-9]{40}$/.test(from)) {
    fail(`Failed to derive a valid address for wallet ${wallet.index}`);
  }

  const balanceWei = getBalanceWei(from, rpcUrl);
  const gasPriceWei = getGasPriceWei(rpcUrl);
  const feeWei = gasPriceWei * gasLimit;
  const totalReservedWei = feeWei + keepWei;

  if (balanceWei <= totalReservedWei) {
    return {
      index: wallet.index,
      from,
      to,
      balanceWei: balanceWei.toString(),
      gasPriceWei: gasPriceWei.toString(),
      gasLimit: gasLimit.toString(),
      feeWei: feeWei.toString(),
      keepWei: keepWei.toString(),
      valueWei: '0',
      status: 'skipped',
      reason: 'Insufficient balance after reserving gas and keepWei'
    };
  }

  return {
    index: wallet.index,
    from,
    to,
    balanceWei: balanceWei.toString(),
    gasPriceWei: gasPriceWei.toString(),
    gasLimit: gasLimit.toString(),
    feeWei: feeWei.toString(),
    keepWei: keepWei.toString(),
    valueWei: (balanceWei - totalReservedWei).toString(),
    status: 'ready'
  };
}

function executeTransfer(wallet, plan, rpcUrl) {
  const args = [
    'send',
    plan.to,
    '--value',
    plan.valueWei,
    '--gas-limit',
    plan.gasLimit,
    '--gas-price',
    plan.gasPriceWei,
    '--private-key',
    wallet.privateKey,
    '--rpc-url',
    rpcUrl,
    '--json'
  ];

  const result = runCast(args);
  let receipt = null;

  try {
    receipt = JSON.parse(result.stdout);
  } catch (error) {
    receipt = {
      raw: result.stdout.trim()
    };
  }

  return {
    ...plan,
    status: 'sent',
    receipt
  };
}

function main() {
  const options = parseArgs(process.argv.slice(2));
  const wallets = loadWallets(options.walletsPath);
  const plans = wallets.map((wallet) =>
    buildPlan(wallet, options.rpcUrl, options.to, options.gasLimit, options.keepWei)
  );

  if (!options.execute) {
    process.stdout.write(
      `${JSON.stringify(
        {
          mode: 'dry-run',
          rpcUrl: options.rpcUrl,
          recipient: options.to,
          wallets: plans
        },
        null,
        2
      )}\n`
    );
    return;
  }

  const results = [];

  for (const wallet of wallets) {
    const plan = plans.find((item) => item.index === wallet.index);

    if (!plan || plan.status !== 'ready') {
      results.push(plan);
      continue;
    }

    results.push(executeTransfer(wallet, plan, options.rpcUrl));
  }

  process.stdout.write(
    `${JSON.stringify(
      {
        mode: 'execute',
        rpcUrl: options.rpcUrl,
        recipient: options.to,
        wallets: results
      },
      null,
      2
    )}\n`
  );
}

main();
