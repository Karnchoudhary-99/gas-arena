# gas-arena

Competitive smart-contract gas optimization, on-chain — project #45 of
the portfolio program. A challenge is a set of test vectors: inputs and
the hash of the expected output for each. You deploy a solution
contract, submit its address, and the arena runs every vector against
it with `staticcall`, measures the exact gas each call burns, and
records your total. Lower is better; the leaderboard is the contract
state itself, so nobody has to trust a scoreboard server.

> **Status:** in progress (started 2026-12-18). Solidity + Foundry.

## Roadmap

- [x] Project scaffold (Foundry, pinned solc, forge-std, CI)
- [x] Arena core: create challenges from test vectors, submit a
      solution contract, score by measured gas, best-per-player and
      overall leader tracking
- [x] Example challenge with naive vs optimized solutions showing the
      gas gap the arena measures (SumArray: 20249 vs 6269 gas in the
      demo script)
- [x] Leaderboard views (top-N with paging, earliest-best tie-break,
      `rankOf` with gap to leader) and per-challenge submission
      history, all readable from chain state
- [x] Prizes: creator-seeded pool, sponsor top-ups, entry fee on
      first scored submission (improvements free), basis-point split
      for top ranks with renormalization and dust-to-rank-1,
      pull-based claims after the deadline
- [ ] Seasons: recurring challenges with cross-challenge standings
- [ ] Anti-cheat depth: bytecode-size limits, fresh-deployment
      requirement, hidden-vector commit/reveal rounds
- [ ] Deploy + demo script (local anvil walkthrough)
- [ ] Self-review checklist + public flip

## How scoring works

1. A creator registers a challenge: title, the input bytes for each
   test vector, `keccak256` of the expected returndata for each, a
   per-vector gas cap, and a deadline.
2. A player deploys any contract exposing
   `solve(bytes) returns (bytes)` and calls `submit(challengeId,
   solution)`.
3. The arena `staticcall`s `solve` once per vector with exactly the
   gas cap, checks the returned bytes hash to the expected value, and
   sums `gasleft()` deltas. A wrong answer, a revert, or blowing the
   cap rejects the whole submission — partial credit would reward
   solutions that only handle the easy vectors.
4. `staticcall` is the anti-cheat foundation: a solution cannot write
   state, so it cannot cache answers between vectors, cannot reenter
   the arena, and cannot move funds. What it computes, it computes
   from the input alone, every time.
5. Only improvements count: your stored score for a challenge is your
   best, and the challenge leader is whoever holds the lowest total.

See [docs/scoring.md](docs/scoring.md) for the full spec and its
limits (what gas measurement does and does not prove), and
[docs/leaderboard.md](docs/leaderboard.md) for the ranking,
tie-break and history views (`leaderboard`, `rankOf`, `getHistory`)
that let any client render the scoreboard from chain state alone.

## Prizes

A challenge can carry an ETH prize pool: the creator seeds it,
sponsors top it up with `addPrize`, and each player pays the entry
fee once, on their first scored submission — improving your score
afterwards is free. After the deadline anyone finalizes: the pool
splits by the configured basis-point shares in leaderboard order
(fewer players than paid ranks renormalizes the filled shares, so
the whole pool always pays out), and winners pull their prize with
`claimPrize`. See [docs/prizes.md](docs/prizes.md) for the full
spec, including the no-players creator refund and why forced ETH
is never counted.

## Try it

```bash
forge test                  # unit + fuzz tests
forge build                 # compile
forge script script/Demo.s.sol   # naive vs optimized, scored live, prizes settled
```
