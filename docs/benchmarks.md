# Gas benchmarks: what the arena itself costs

A gas-golfing platform should publish what its own transactions
cost. `test/GasBenchmarks.t.sol` measures each lifecycle step and
asserts a regression bound, and those bounds are the CI fence.
`.gas-snapshot` records the exact test gas locally, but CI does
not check it: forge versions meter test gas too differently
(CI stable vs a local nightly differed by up to 40% on identical
code, mostly per external call) for an exact snapshot to gate
CI — it would fail on toolchain upgrades, not on regressions.
`make snapshot` regenerates the record after an intended
change, in the same PR, so local gas drift is a reviewed diff.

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
| Fibonacci, fast (8 vectors) | 105,697 | 15,644 | 85% |
| Square root, exactly (10 vectors) | 492,560 | 23,198 | 95% |
| Power, by squaring (9 vectors) | 152,051 | 20,510 | 86% |
| Triangular, closed form (8 vectors) | 347,274 | 10,558 | 96% |
| GCD, by remainder (8 vectors) | 152,152 | 9,738 | 93% |
| Reverse the bits (8 vectors) | 182,304 | 10,776 | 94% |
| Count the leading zeros (8 vectors) | 221,386 | 12,629 | 94% |
| Digital root, by nines (8 vectors) | 105,777 | 9,694 | 90% |
| Parity, by folding (8 vectors) | 181,434 | 8,976 | 95% |
| Power of two, one bit (8 vectors) | 285,021 | 9,015 | 96% |
| Byte swap, by halves (8 vectors) | 94,248 | 9,720 | 89% |
| Trailing zeros, by halves (8 vectors) | 82,066 | 15,199 | 81% |

The fifteen golfing lessons differ on purpose: SumArray is about
avoiding the memory copy (walk calldata directly), PopCount is
about replacing a loop with parallel bit tricks (SWAR), SortEight
is about fixed size enabling a branch-free sorting network (19
compare-swaps, the known optimum for 8 inputs), Fibonacci is
about the algorithm itself — O(log n) fast doubling against the
O(n) recurrence, so its gap widens with the input — and Square
root is about convergence rate: Newton's method seeded from the
bit length settles in a handful of steps where binary search
always pays all 128, and Power is about reuse: each squaring
doubles the exponent already covered, so the cost tracks the
exponent's bit length instead of the exponent, and Triangular
is about the closed form: pairing terms turns an O(n)
accumulation into one multiplication, the widest ratio of the
fifteen because the loop's cost is the input itself, GCD is
about the strength of a step: the same Euclid algorithm pays
per unit of quotient by subtraction and per bit by remainder,
because one modulo does a whole run of subtractions at once,
ReverseBits is about divide and conquer on a whole word:
eight masked block-swap stages mirror all 256 bits where the
loop moves them one at a time, LeadingZeros is about
searching instead of scanning: eight halving comparisons find
the highest set bit where the scan pays one iteration per
leading zero — its loop count is the answer itself — and
DigitalRoot is about recognising the arithmetic hiding inside
a ritual: the repeated digit sum is mod-nine congruence, so
one remainder replaces 78 divisions, and Parity is about
asking for less: only the count modulo two matters, so eight
XOR folds replace both the loop and the count itself, and
PowerOfTwo is about testing existence instead of counting:
clearing the lowest set bit with one subtraction answers
whether a second bit exists, where the loop counts all 256
positions to compare the total against one, and ByteSwap is
about permutations composing by halves: five masked swap
steps of doubling width reverse all thirty-two bytes where
the loop places them one at a time, and TrailingZeros is
about searching from the other end: eight halving questions
find the lowest set bit where the scan pays one iteration
per trailing zero, so its loop count is the answer itself.
See
[examples.md](examples.md) for the full
catalog.

## Reproduce

```bash
forge test --match-contract GasBenchmarksTest -vv   # measured numbers
make snapshot-check                                 # exact local snapshot record
forge script script/ExamplesDemo.s.sol              # example scores live
```
