# Gas benchmarks: what the arena itself costs

A gas-golfing platform should publish what its own transactions
cost. `test/GasBenchmarks.t.sol` measures each lifecycle step and
asserts a regression bound; `.gas-snapshot` records the exact
test gas and CI fails if it drifts beyond a 15% tolerance
(forge versions meter the test harness differently — CI stable
measured submit/practice ~170-195k above a local nightly on
identical code, so exact matching would fail on toolchain
upgrades, not on real regressions). `make snapshot` regenerates
it after an intended change, in the same PR, so gas drift is
always a reviewed diff.

Numbers below are measured inside the test EVM around the call
itself (solc 0.8.39, optimizer 200 runs — the pinned settings).
They exclude the 21,000 intrinsic transaction gas and calldata
costs a real transaction also pays, and warm/cold storage access
on a live chain can shift them somewhat. Treat them as
comparisons and regression fences, not price quotes.

## Lifecycle operations

| Operation | Gas | Notes |
| --- | ---: | --- |
| `createChallenge` (SumArray, 3 vectors) | 1,933,896 | Inputs are stored verbatim on-chain so any client can re-derive the challenge from state alone; the 64-element vector (~2 KB) dominates. The creator pays this once; players never do. Large vectors are a creator-side cost decision. |
| `submit` first entry (naive SumArray) | 519,069 | Bytecode gate, 3 measured vector calls, history + registry + best/leader writes. |
| `submit` improvement (same player, golfed) | 195,362 | No new registry entry and cheaper solution calls; improving is deliberately the cheap path. |
| `practiceScore` | 78,126 | A view call: free off-chain via `eth_call`, shown here for client-side budgeting. |
| `finalize` (3 paid ranks) | 119,924 | Ranking + prize split + season points in one settlement; anyone may call it. |
| `claimPrize` | 32,855 | Pull pattern: zeroed before transfer, reentrancy mutex. |
| `leaderboard` view (10 players) | 46,781 | Sorting happens in the view, so readers pay, not submitters. Free via `eth_call`. |

## Example challenge scores

Scores are the summed measured gas of the solution calls only —
the number the leaderboard ranks by, with arena overhead excluded
by construction (see [scoring.md](scoring.md)).

| Challenge | Naive | Golfed | Saved |
| --- | ---: | ---: | ---: |
| Sum the array (3 vectors) | 21,554 | 7,222 | 66% |
| Count the set bits (6 vectors) | 166,012 | 7,470 | 95% |
| Sort eight numbers (6 vectors) | 119,040 | 24,148 | 79% |

The three golfing lessons differ on purpose: SumArray is about
avoiding the memory copy (walk calldata directly), PopCount is
about replacing a loop with parallel bit tricks (SWAR), and
SortEight is about fixed size enabling a branch-free sorting
network (19 compare-swaps, the known optimum for 8 inputs).

## Reproduce

```bash
forge test --match-contract GasBenchmarksTest -vv   # measured numbers
make snapshot-check                                 # exact snapshot gate
forge script script/ExamplesDemo.s.sol              # example scores live
```
