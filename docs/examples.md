# Bundled example challenges

Fifteen challenges ship with the arena and are seeded into Season 1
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
| Square root, exactly | 10 | 492,560 | 23,198 | 95% | Convergence rate: Newton vs binary search |
| Power, by squaring | 9 | 152,051 | 20,510 | 86% | Reuse: squaring doubles the exponent covered |
| Triangular, closed form | 8 | 347,274 | 10,558 | 96% | Closed form: pairing terms removes the loop |
| GCD, by remainder | 8 | 152,152 | 9,738 | 93% | One modulo replaces a run of subtractions |
| Reverse the bits | 8 | 182,304 | 10,776 | 94% | Divide and conquer: swap blocks, not bits |
| Count the leading zeros | 8 | 221,386 | 12,629 | 94% | Binary search the word, don't scan it |
| Digital root, by nines | 8 | 105,777 | 9,694 | 90% | The digit ritual is mod-nine arithmetic |
| Parity, by folding | 8 | 181,434 | 8,976 | 95% | XOR-fold the word, never count |
| Power of two, one bit | 8 | 285,021 | 9,015 | 96% | Clear the lowest set bit, check nothing remains |
| Byte swap, by halves | 8 | 94,248 | 9,720 | 89% | Swap blocks of doubling width, not bytes |
| Trailing zeros, by halves | 8 | 82,066 | 15,199 | 81% | Search halves the word, the loop pays per zero |

The canonical vectors live in `src/examples/ExampleChallenges.sol`
and are shared by the deploy script, the demo and the tests, so
every surface registers exactly the same challenge. Expected
outputs are derived by deliberately boring reference
implementations in that file — or, for square root, known by
construction — never hand-typed from a calculator.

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

## Square root, exactly

Input `abi.encode(uint256 x)`, output `abi.encode(floor(sqrt(x)))`
— the exact integer root, defined for every uint256: the largest
answer, sqrt(2^256 − 1) = 2^128 − 1, fits easily, so unlike
Fibonacci there is no domain boundary to revert at. Vectors run
from the small cases a reader can check by hand (perfect squares
and one below them, where the floor bites) through 10^18 and
(2^127)^2 to 2^256 − 1 itself. Every expected root is known by
construction: the input is k², k² − 1, or the top of the range.

The naive solution binary-searches [0, 2^128) — correct, and the
midpoint square can never overflow — but it pays all 128 steps for
x = 2 exactly as it does for x = 2^256 − 1, because the search
knows nothing about the size of the input. The golfed one runs
Newton's method seeded from the bit length of x: if x has b bits
then sqrt(x) < 2^(b/2), so 2^ceil(b/2) starts above the root and
each step y ← (y + x/y)/2 roughly doubles the correct bits,
settling at the floor in a handful of iterations. The test suite
fuzzes it against the binary search over the whole uint256 range
and checks the defining property r² ≤ x < (r+1)² in division
form — the form that cannot overflow where (r+1)² itself would
wrap. At 492,560 vs 23,198 gas it is the largest naive total of
the fifteen, and the lesson is convergence rate: an algorithm that
learns from the input's size beats one that searches blind.

## Power, by squaring

Input `abi.encode(uint256 base, uint256 exponent)`, output
`abi.encode(base ** exponent)`. The empty product defines the
edge cases: anything to the power 0 is 1, including 0 ** 0 by
the stated convention, and 0 to any positive power is 0.
Vectors run from those edge cases through small powers to the
domain edges 2 ** 255 and 10 ** 77 — the largest powers of two
and ten that fit in a uint256 — plus 1 ** 500, where the naive
loop pays full price for multiplying by one. Results that do
not fit revert in both solutions: checked arithmetic, never a
wrapped answer.

The naive solution multiplies by the base once per unit of
exponent, O(exponent). The golfed one squares: scanning the
exponent's bits, each squaring doubles the exponent already
accounted for, so the cost is O(log exponent) — 2 ** 255 takes
eight squarings and one fold against the loop's 255
multiplications. The subtlety is overflow equivalence: the
factor is squared only while higher exponent bits remain, so
every intermediate is a partial product of the final answer and
cannot overflow unless the answer itself does. A huge base to
the power 1 returns the base without ever squaring it, and the
test suite pins both domain edges and the step past each.

## Triangular, closed form

Input `abi.encode(uint256 n)`, output
`abi.encode(1 + 2 + ... + n)`, with the empty sum defining
n = 0 as 0. Vectors run from the empty sum and the first terms
through n = 100, 250, 500 to n = 1,000 — a thousand additions
against one multiplication. The domain edge itself is not a
vector: the answer fits while n stays at or below
481231938336009023090067544955250113853 (about 1.41 · 2^128),
but the naive loop could never finish that n under any gas cap,
which is precisely the lesson.

The naive solution adds every term, O(n) — its cost is the
input itself. The golfed one pairs the first term with the
last, the second with the second-last, and so on: n/2 pairs
each summing to n + 1, so the total is n · (n + 1) / 2 in one
multiplication, O(1) however large n is. The subtlety is
ordering: the division is applied to whichever factor is even,
before multiplying, because n · (n + 1) computed first overflows
above about 2^128 even though the halved answer still fits up
to about 1.41 · 2^128. Dividing first makes the single product
exactly the answer, so checked arithmetic reverts precisely
when the answer itself does not fit. The test suite fuzzes the
closed form against the loop where the loop can reach, and
against the defining recurrence T(n) − T(n − 1) = n over the
full domain where it cannot. At 347,274 vs 10,558 gas (96%
saved) it is the widest ratio of the fifteen.

## GCD, by remainder

Input `abi.encode(uint256 a, uint256 b)`, output
`abi.encode(gcd(a, b))`. Zero follows the usual convention:
gcd(a, 0) = a, gcd(0, b) = b, and gcd(0, 0) = 0 — every number
divides 0, so no greatest common divisor exists there and 0 is
the value that keeps gcd(a, 0) = a true at a = 0. Vectors run
from those conventions through textbook pairs — (48, 36),
(1071, 462), (270, 192) — and a pair where one number divides
the other, (9999, 3333), to (1000, 999).

Both solutions are Euclid's algorithm; they differ in how a step
is taken. The naive one subtracts the smaller number from the
larger until they meet, which is correct — gcd(a, b) is
gcd(b, a − b) — but pays once per unit of quotient, and
consecutive numbers are its worst shape: (1000, 999) needs a
thousand subtractions, each shrinking the problem by almost
nothing. The golfed one takes the remainder, gcd(a, b) =
gcd(b, a mod b), so a single modulo does a whole run of
subtractions at once and the step count tracks the number of
bits in the inputs — three steps for (1000, 999), and at most a
few hundred even for full 256-bit words, where consecutive
Fibonacci numbers are the worst case. The test suite fuzzes the
remainder form against the subtraction loop and an independent
divisor search where those can reach, and against the defining
properties — the result divides both inputs, order does not
matter, scaling both inputs scales the answer — over the full
domain where they cannot. At 152,152 vs 9,738 gas (93% saved)
the lesson is that the same algorithm, with a stronger step,
is a different cost class.

## Reverse the bits

Input `abi.encode(uint256 x)`, output `abi.encode(reverse(x))` —
bit i of the input becomes bit 255 − i of the output, defined for
every uint256 with no domain boundary. Vectors run from the fixed
points a reader can check by hand (0 and the full word mirror to
themselves) through single bits at each end and the alternating
patterns 0xaa.. and 0x55.., which mirror into each other, to an
irregular word whose mirror is derived by the reference
bit-placement in `ExampleChallenges.sol`, never hand-typed.

The naive solution shifts the answer left and pulls in the next
input bit, 256 iterations for every vector — it pays full price
for the long runs of zeros in a small input exactly as it does
for a dense word. The golfed one divides and conquers over the
whole word at once (SWAR): swap every adjacent pair of bits
(mask 0101...), then every adjacent pair of 2-bit blocks
(0011...), then 4, 8, 16, 32 and 64-bit blocks, and finally the
two 128-bit halves. Eight masked stages, each two shifts, two
ANDs and an OR, perform the same permutation the loop does one
bit at a time. The test suite fuzzes the swaps against the loop
and the independent bit-placement reference over the full
domain — a single wrong mask digit breaks some input there even
when the hand-checked vectors pass — and against the defining
properties: mirroring twice is the identity, the set-bit count
is preserved, and mirroring distributes over XOR. At 182,304 vs
10,776 gas (94% saved) the lesson pairs with Count the set bits:
when the work is per-bit, look for the form that does every bit
at once.

## Count the leading zeros

Input `abi.encode(uint256 x)`, output `abi.encode(clz(x))` — the
zero bits above the highest set bit, so clz(1) is 255, any word
with the top bit set answers 0, and clz(0) is 256 by convention.
Vectors cover the convention case, the smallest inputs, a byte
boundary pair (255 and 256, where the count steps 248 to 247),
the half-word boundary, and the top-bit cases. Expected outputs
come from a reference that measures the bit length from the
bottom — independent of both solutions, never hand-typed.

The naive solution scans down from the top bit, so its loop count
is the answer itself: the smaller the input, the more it pays,
and clz(1) costs 256 iterations to report 255. The golfed one
binary-searches the word: eight halving questions — is the top
half empty? the next quarter? — counting each empty block and
shifting the survivors up, so the cost is the same eight
comparisons whatever the input. The test suite fuzzes the search
against the scan and the bit-length reference over the full
domain, and against the defining properties: the count never
exceeds 256, shifting a non-zero word up by its count puts the
highest set bit at the very top, and every single-bit word 2^k
counts exactly 255 − k. At 221,386 vs 12,629 gas (94% saved) the
lesson is that searching a word beats scanning it — the same
halving idea the square-root challenge's naive form loses with,
here on the winning side.

## Digital root, by nines

Input `abi.encode(uint256 x)`, output `abi.encode(root(x))` — sum
the decimal digits, then sum the digits of that sum, until one
digit remains, so 12345 -> 15 -> 6, every multiple of nine lands
on 9, and 0 alone roots to 0. Vectors cover the two special
cases, the textbook chain, then full-width inputs where the
digit loop pays for all 78 digits: the largest power of ten that
fits (root 1), one below it (77 nines, root 9), two irregular
words, and the top of the range. Expected outputs come from a
reference that performs the digit sum itself, never hand-typed.

The naive solution performs the ritual the definition describes:
a division and a remainder for every decimal digit, 78 of each
on a full-width input, and division is among the pricier
arithmetic the EVM sells. The golfed one notices that 10 is 1
modulo 9, so a number and the sum of its digits leave the same
remainder on division by nine — the whole repeated sum collapses
to `1 + (x - 1) % 9`, with zero as the one special case. The
test suite fuzzes the shortcut against the digit loop and the
definitional reference over the full domain, and against the
defining properties: a single digit, zero only for zero,
congruent to the input modulo nine, and rooting a root changes
nothing. At 105,777 vs 9,694 gas (90% saved) the lesson pairs
with GCD: when a loop is secretly modular arithmetic, one
remainder does the work of the whole procession.

## Parity, by folding

Input `abi.encode(uint256 x)`, output `abi.encode(parity(x))` — 1
when x has an odd number of set bits, 0 when it has an even
number, zero included. Vectors cover the even cases a reader can
check by hand (0, the pair 3, a full byte, the full word with its
256 set bits, the alternating pattern with 128), the odd cases at
each end of the word (1 and the top bit alone), and an irregular
word with an odd count. Expected outputs come from a reference
that counts the set bits and takes the remainder modulo two,
never hand-typed.

The naive solution tests all 256 bit positions and flips its
answer for each set bit. The golfed one notices that parity never
needs the count itself: XOR is addition modulo two, so folding
the word onto itself — top half onto bottom half, then quarters,
then eighths — XORs every bit into the low position in eight
shifts, with no masks, because the garbage above the low bit
never feeds back into it. The test suite fuzzes the fold against
the bit loop and the count reference over the full domain, and
against the defining properties: a single-bit answer, flipping
any one input bit flips it, XORing two words XORs their
parities, and mirroring the word changes nothing. At 181,434 vs
8,976 gas (95% saved) the lesson pairs with PopCount: when only
the remainder of a count matters, do the arithmetic modulo two
from the start instead of counting and discarding.

## Power of two, one bit

Input `abi.encode(uint256 x)`, output
`abi.encode(isPowerOfTwo(x))` — 1 when x is a power of two
(1, 2, 4, ...), 0 otherwise, zero included. Vectors cover zero
(the case the golfed form must special-case), single bits at
each end of the word and in the middle (1, 2^128, 2^255), near
misses one above a power (3, 2^128 + 1), a full byte, and the
full word. Expected outputs come from a reference that halves
the word while it stays even and answers whether exactly one
is left, never hand-typed.

The naive solution counts all 256 bit positions and answers
whether the count is one — a shift, a mask and an add per
position to produce a number the answer only compares against
one. The golfed one notices that a power of two is a word with
a single set bit, and subtracting one borrows through that
bit: `x - 1` clears it and sets every bit below it, so
`x & (x - 1)` is zero exactly when no second set bit survives
the AND. Zero needs its explicit check, since `0 & (0 - 1)`
is also zero but zero is not a power of two, and the
short-circuit order keeps checked arithmetic away from the
underflow. The test suite fuzzes the form against the bit
count and the halving reference over the full domain, and
against the defining properties: a single-bit answer, every
single-bit word answers one, adding any second bit answers
zero, doubling a power stays a power, and the answer agrees
with the popcount being one. At 285,021 vs 9,015 gas (96%
saved) the lesson pairs with Parity: when only whether a count
equals a value matters, test for the second bit instead of
counting all of them.

## Byte swap, by halves

Input `abi.encode(uint256 x)`, output
`abi.encode(byteSwap(x))` — the word with its thirty-two
bytes in reverse order, the endianness flip every
cross-system encoding eventually needs. Vectors cover the
fixed points (0 and the full word mirror to themselves),
single bytes at each end of the word, the alternating byte
pattern, and irregular words. Expected outputs come from a
reference that peels the lowest byte off and appends it to
the answer thirty-two times, never hand-typed.

The naive solution lifts each byte out and places it at its
mirrored index — two shifts, a mask and an OR for every one
of the thirty-two bytes. The golfed one notices that
reversal is a permutation and permutations compose: swap
neighbouring bytes, then neighbouring pairs, then quads,
then eight-byte blocks, then the two halves, and after five
masked swap steps every byte sits at its mirrored index,
because the index's binary representation has been reversed
bit by bit. The test suite fuzzes the network against the
placement loop and the append reference over the full
domain, and against the defining properties: swapping twice
returns the original, the set-bit count is preserved, the
byte at index k lands at index 31 - k, a lone byte moves to
its mirrored index, and the swap distributes over XOR. At
94,248 vs 9,720 gas (89% saved) the lesson pairs with
ReverseBits one granularity up: when a permutation is built
from halves, swap blocks, never elements.

## Trailing zeros, by halves

Input `abi.encode(uint256 x)`, output
`abi.encode(ctz(x))` — the count of zero bits below the
lowest set bit, so odd words answer 0, 2^k answers k, and 0
answers 256 by convention. Vectors cover the convention,
the free odd answers (1 and the full word), powers of two
at several heights up to 2^255, a byte parked at the top of
the word, and irregular words. Expected outputs come from
a reference that divides the word by two while it stays
even and counts the divisions, never hand-typed.

The naive solution walks up from the bottom bit until a set
bit is found, so its cost is the answer itself: a word
whose lowest set bit sits at height 255 pays 256 iterations
to hear so. The golfed one notices that finding the lowest
set bit is a search, and search halves: ask whether the low
128 bits are all zero, then the next 64, and so on down to
1, shifting the surviving bits down as each answer lands.
Eight questions replace up to 256 inspections, and the cost
stops depending on where the first set bit sits. The test
suite fuzzes the search against the bit scan and the
division reference over the full domain, and against the
defining properties: the count never exceeds 256, zero
counts 256 and odd words 0, a lone bit counts its own
height, shifting the zeros away leaves an odd word,
shifting zeros in adds to the count, and isolating the
lowest set bit changes nothing. At 82,066 vs 15,199 gas
(81% saved) the lesson pairs with LeadingZeros from the
other end of the word: when the loop's cost is the answer,
search by halves instead.
