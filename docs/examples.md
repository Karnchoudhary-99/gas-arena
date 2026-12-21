# Bundled example challenges

Four challenges ship with the arena and are seeded into Season 1
by the deploy script (free entry, no prize pool). Each pairs a
straightforward solution with a golfed one, and each teaches a
different lesson — the scores below are the summed measured gas
over the challenge's vectors, exactly what the leaderboard ranks
by. Reproduce them with:

```bash
forge script script/ExamplesDemo.s.sol
```

| Challenge | Vectors | Naive | Golfed | Saved | Lesson |
| --- | ---: | ---: | ---: | ---: | --- |
| Sum the array | 3 | 21,554 | 7,222 | 66% | Walk calldata, skip the memory copy |
| Count the set bits | 6 | 166,012 | 7,470 | 95% | Parallel bit tricks (SWAR) beat a loop |
| Sort eight numbers | 6 | 119,040 | 24,148 | 79% | Fixed size enables a sorting network |
| Fibonacci, fast | 8 | 105,697 | 15,644 | 85% | A better algorithm beats micro-golf |

The canonical vectors live in `src/examples/ExampleChallenges.sol`
and are shared by the deploy script, the demo and the tests, so
every surface registers exactly the same challenge. Expected
outputs are derived by deliberately boring reference
implementations in that file, never hand-typed.

## Sum the array

Input `abi.encode(uint256[])`, output `abi.encode(sum)`. Vectors:
a small array, a 64-element array (where the gap opens up), and
the empty array — the edge case golfed loops most often get
wrong. The naive solution decodes to memory and adds with checked
arithmetic; the golfed one walks calldata directly.

## Count the set bits

Input `abi.encode(uint256)`, output `abi.encode(count)`. Vectors
include zero, a full byte, the full word (256 set bits — the
count that needs a ninth bit, and the case a byte-wide mask would
silently truncate to 0), and an alternating pattern. The EVM has
no POPCOUNT opcode: the naive solution tests all 256 bits, the
golfed one sums adjacent bit fields in parallel (SWAR) in a fixed
handful of operations.

## Sort eight numbers

Input and output `abi.encode(uint256[8])`, sorted ascending.
Vectors include reversed, already sorted, duplicates, all-equal,
and the extremes 0 and 2^256−1 in one vector. Fixed size is the
point: Batcher's odd-even mergesort network sorts 8 inputs with
19 compare-swaps — the known optimum — with no branches on the
data and no loops. The test suite fuzzes the network against two
independent sorts rather than trusting it by eye.

## Fibonacci, fast

Input `abi.encode(uint256 n)`, output `abi.encode(fib(n))` with
fib(0) = 0 and fib(1) = 1. Vectors run from the base cases
through n = 10, 50, 100, 200 to the domain boundary n = 370:
fib(370) is the largest Fibonacci number that fits in a uint256,
so both solutions revert above it instead of wrapping — the
naive loop by checked-arithmetic overflow, the golfed one by an
explicit guard.

The naive solution iterates the recurrence, O(n). The golfed one
uses fast doubling — from (fib(k), fib(k+1)) the identities
fib(2k) = fib(k)·(2·fib(k+1) − fib(k)) and
fib(2k+1) = fib(k)² + fib(k+1)² jump to double the index — so
scanning the bits of n reaches fib(n) in O(log n) steps: 9 steps
at n = 370 against the loop's 370. The doubling arithmetic is
unchecked on purpose: the companion value fib(n+1) does not fit
at the boundary, the identities hold modulo 2^256, and the
domain guard is what keeps fib(n) itself exact. This is the one
example where the gap is algorithmic, so it widens with every
larger vector instead of being a fixed percentage.
