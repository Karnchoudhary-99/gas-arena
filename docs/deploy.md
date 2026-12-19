# Deploying gas-arena

One script, `script/Deploy.s.sol`, deploys the `Arena` contract and
(optionally) seeds Season 1 with the two bundled example challenges —
"Sum the array" and "Count the set bits", free entry, no prize pool.
Seeding money is deliberately not part of deployment: prize pools are
funded afterwards with `addPrize`, by a human who meant to.

## Local walkthrough (anvil)

```bash
anvil   # terminal 1: local chain on http://127.0.0.1:8545

# terminal 2 — anvil account 0's well-known dev key:
forge script script/Deploy.s.sol \
  --rpc-url http://127.0.0.1:8545 \
  --broadcast \
  --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
```

The script prints the arena address and the seeded ids. Verify the
chain state matches what it claimed:

```bash
ARENA=<printed address>
cast call $ARENA "challengeCount()(uint256)" --rpc-url http://127.0.0.1:8545   # 2
cast call $ARENA "seasonCount()(uint256)"    --rpc-url http://127.0.0.1:8545   # 1
cast call $ARENA "getChallenge(uint256)(address,string,uint256,uint256,uint256,address,uint256,uint256)" 1 \
  --rpc-url http://127.0.0.1:8545   # "Count the set bits", 6 vectors
```

Play it: deploy a solution and submit it.

```bash
forge create src/examples/PopCount.sol:PopCountOptimized \
  --rpc-url http://127.0.0.1:8545 --private-key <dev-key>
cast send $ARENA "submit(uint256,address)" 1 <solution-address> \
  --rpc-url http://127.0.0.1:8545 --private-key <dev-key>
cast call $ARENA "leaderboard(uint256,uint256,uint256)(address[],uint256[])" 1 0 10 \
  --rpc-url http://127.0.0.1:8545
```

## Configuration

All knobs are environment variables; every one is optional.

| Variable | Default | Meaning |
|---|---|---|
| `PRIVATE_KEY` | unset | Signer. Omit to use forge's `--account`/`--sender`. |
| `SEED_EXAMPLES` | `true` | Seed Season 1 + both example challenges. |
| `CHALLENGE_DAYS` | `7` | Submission window for seeded challenges. |
| `SEASON_DAYS` | `14` | Season window; must be ≥ `CHALLENGE_DAYS`. |

An impossible window (zero challenge days, or a season shorter than
its challenges) reverts before anything is deployed.

## Testnet

```bash
cp .env.example .env   # fill in RPC_URL + a testnet-only PRIVATE_KEY
source .env
forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast
```

`.env` is gitignored; `.env.example` carries placeholders only.
Broadcast receipts land in `broadcast/` (also gitignored) — record
the arena address from the script output wherever you publish it.

Verify the source so players can read what scores them:

```bash
forge verify-contract $ARENA src/Arena.sol:Arena \
  --rpc-url $RPC_URL --etherscan-api-key $ETHERSCAN_API_KEY
```

Compiler settings are pinned in `foundry.toml` (solc 0.8.39,
optimizer 200 runs), so verification needs no extra flags and gas
scores stay reproducible across machines.

## Safety notes

- This contract has **not** had an external audit. Testnet and local
  use only; do not seed a mainnet prize pool on the strength of the
  test suite alone.
- The deployer key becomes the seeded season/challenge creator.
  Use a dedicated key, never a key holding real funds.
- The arena holds prize ETH between finalization and claims.
  `finalize`/`claimPrize` are pull-based by design (see
  [prizes.md](prizes.md)); there is no admin withdrawal, by design.
