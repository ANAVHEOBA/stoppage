#!/usr/bin/env node

const { spawnSync } = require('node:child_process');

function printUsage() {
  console.log(`Usage: node script/generateWallets.js [--count <number>]

Generates separate Ethereum wallets using local Foundry tooling.

Options:
  -c, --count <number>  Number of wallets to generate. Default: 4
  -h, --help            Show this help message

Output:
  Prints a JSON array with one object per wallet:
  { "index": 1, "mnemonic": "...", "address": "0x...", "privateKey": "0x..." }
`);
}

function fail(message, details) {
  console.error(message);

  if (details) {
    console.error(details);
  }

  process.exit(1);
}

function parseArgs(argv) {
  let count = 4;

  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];

    if (arg === '--help' || arg === '-h') {
      printUsage();
      process.exit(0);
    }

    if (arg === '--count' || arg === '-c') {
      const value = argv[i + 1];

      if (!value) {
        fail('Missing value for --count');
      }

      count = Number.parseInt(value, 10);
      i += 1;
      continue;
    }

    if (/^\d+$/.test(arg)) {
      count = Number.parseInt(arg, 10);
      continue;
    }

    fail(`Unknown argument: ${arg}`);
  }

  if (!Number.isInteger(count) || count <= 0) {
    fail('Count must be a positive integer');
  }

  return { count };
}

function generateWallet() {
  const result = spawnSync(
    'cast',
    ['wallet', 'new-mnemonic', '--words', '12', '--accounts', '1', '--json'],
    { encoding: 'utf8' }
  );

  if (result.error) {
    if (result.error.code === 'ENOENT') {
      fail('`cast` was not found. Install Foundry first: https://book.getfoundry.sh/getting-started/installation');
    }

    fail('Failed to run `cast wallet new-mnemonic`', result.error.message);
  }

  if (result.status !== 0) {
    fail('`cast wallet new-mnemonic` failed', result.stderr.trim() || result.stdout.trim());
  }

  let parsed;

  try {
    parsed = JSON.parse(result.stdout);
  } catch (error) {
    fail('Failed to parse JSON returned by `cast`', error.message);
  }

  const account = parsed.accounts && parsed.accounts[0];

  if (
    !parsed ||
    typeof parsed.mnemonic !== 'string' ||
    !account ||
    typeof account.address !== 'string' ||
    typeof account.private_key !== 'string'
  ) {
    fail('Unexpected JSON structure returned by `cast`');
  }

  return {
    mnemonic: parsed.mnemonic,
    address: account.address,
    privateKey: account.private_key
  };
}

function main() {
  const { count } = parseArgs(process.argv.slice(2));
  const wallets = [];

  for (let i = 0; i < count; i += 1) {
    wallets.push({
      index: i + 1,
      ...generateWallet()
    });
  }

  process.stdout.write(`${JSON.stringify(wallets, null, 2)}\n`);
}

main();
