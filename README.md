# gas-arena

Competitive smart-contract gas optimization, on-chain — project #45 of
the portfolio program. A challenge is a set of test vectors: inputs and
the hash of the expected output for each. You deploy a solution
contract, submit its address, and the arena runs every vector against
it with `staticcall`, measures the exact gas each call burns, and
records your total. Lower is better; the leaderboard is the contract
state itself, so nobody has to trust a scoreboard server.

> **Status:** complete (2026-12-18 to 2026-12-23). Solidity + Foundry.
> 264 tests (unit, fuzz and stateful invariants) green in CI; the
> Arena contract is 24,440 B, inside the 24,576 B EIP-170 limit.

## Roadmap

- [x] Project scaffold (Foundry, pinned solc, forge-std, CI)
- [x] Arena core: create challenges from test vectors, submit a
      solution contract, score by measured gas, best-per-player and
      overall leader tracking
- [x] Example challenge with naive vs optimized solutions showing the
      gas gap the arena measures (SumArray: 21,554 vs 7,222 gas in the
      demo script)
- [x] Leaderboard views (top-N with paging, earliest-best tie-break,
      `rankOf` with gap to leader) and per-challenge submission
      history, all readable from chain state
- [x] Prizes: creator-seeded pool, sponsor top-ups, entry fee on
      first scored submission (improvements free), basis-point split
      for top ranks with renormalization and dust-to-rank-1,
      pull-based claims after the deadline
- [x] Seasons: a creator's series of challenges with championship
      points (25/18/15/…/1 for ranks 1–10) awarded at finalization,
      cross-challenge standings with wins and first-score
      tie-breaks, and a champion decided only once the season ends
      and every challenge has settled
- [x] Anti-cheat depth: EIP-170 bytecode-size limit, EIP-1167
      proxy rejection, DELEGATECALL/CALLCODE opcode scan,
      codehash pinned in history with `verifySubmissionCode`,
      gas-cap ceiling at creation
- [x] Hidden-vector commit/reveal rounds: creator commits to
      extra vectors (with a reveal bond) before anyone enters,
      reveals after the deadline, every best solution is
      re-scored permissionlessly — overfitters are disqualified,
      a withheld reveal voids the challenge with refunds
- [x] Deploy + demo scripts: `script/Deploy.s.sol` deploys the
      arena and seeds Season 1 with the fifteen example
      challenges (SumArray, PopCount — naive bit loop vs SWAR,
      95% saved — SortEight, bubble sort vs a 19-comparator
      sorting network, 79% saved, Fibonacci, Square root, Power,
      Triangular, GCD, ReverseBits, LeadingZeros, DigitalRoot,
      Parity, PowerOfTwo, ByteSwap and TrailingZeros);
      anvil walkthrough and testnet steps in
      [docs/deploy.md](docs/deploy.md), demos simulated in CI
- [x] Challenge cancellation: creator may cancel before anyone
      enters (mistyped vector, wrong deadline), seed and sponsor
      top-ups refund exactly to each contributor, hidden bond
      returns, season challenges detach — but once a player has
      entered, cancelling is refused, so nobody can cancel out
      of paying a winner
- [x] Invariant campaign: a stateful-fuzz handler drives random
      lifecycle interleavings (create, sponsor, enter, hidden
      round, reveal or withhold, cancel, finalize, claim) while
      ETH conservation, board consistency and hidden-round
      coherence are re-checked after every call — see
      [docs/invariants.md](docs/invariants.md)
- [x] Practice scoring: `practiceScore` dry-runs a candidate
      for free (gate and vector failures reported, never a
      reverting transaction), `practiceBreakdown` shows gas
      per vector, and `previewSubmission` promises the rank,
      leader gap and entry fee before you submit — the score
      practice measures is the score submit records
- [x] Discovery and profiles: creator/player/season indexes,
      `recentChallenges` newest-first and `openChallenges`
      soonest-deadline-first feeds, and one-call `playerProfile`
      / `creatorProfile` records — a fresh client needs no event
      indexer to render a home screen or a player's history
- [x] EIP-170 deployability: Arena had outgrown the 24,576-byte
      contract-size limit (31,250 B — undeployable on a real chain
      despite a green suite), so feature clusters moved into
      external libraries under `src/libraries/` behind the same
      ABI; Arena is now 23,158 B, guarded by a size regression
      test and `forge build --sizes` in CI — see
      [docs/architecture.md](docs/architecture.md)
- [x] Third example challenge (SortEight: bubble sort vs Batcher's
      19-comparator sorting network, fuzz-proven against two
      independent sorts, 79% saved) seeded into Season 1, plus a
      gas benchmark suite with regression bounds in CI and a
      committed `.gas-snapshot` local record — see
      [docs/benchmarks.md](docs/benchmarks.md)
- [x] Challenge tags: up to five canonical topic slugs per
      challenge, set once by the creator before anyone enters
      and immutable afterwards, with a per-tag archive and an
      open-by-tag feed soonest-deadline first — browse "arrays"
      from chain state alone, seeded examples included; season
      admin and prize top-ups moved into their libraries to
      keep Arena inside EIP-170 (24,148 B) — see
      [docs/tags.md](docs/tags.md)
- [x] Challenge cards: `challengeCard` / `challengeCards`
      (batch up to `MAX_CARDS`) and the open/recent feeds
      rendered as cards — title, pool, players, leader on the
      board that counts, lifecycle state and tags in one call,
      so a home screen needs no per-field stitching and no
      indexer; creation, submission and the summary/roster/
      history views moved into libraries to keep Arena inside
      EIP-170 (24,071 B, twelve libraries) — see
      [docs/cards.md](docs/cards.md)
- [x] Season cards: `seasonCard` / `seasonCards` (batch up
      to `MAX_CARDS`) and the `openSeasonCards` feed
      soonest-end first — counts, standings leader and
      lifecycle state (open / awaiting settlement / settled,
      settled being exactly the champion-decided condition)
      in one call; paid for in EIP-170 margin by extracting
      the prize claim, submit registries, seed recording and
      season entry points into their libraries and
      internalising code constants documented numerically
      (Arena 24,440 B, 136 B margin) — see
      [docs/cards.md](docs/cards.md)
- [x] Fourth example challenge (Fibonacci: O(n) recurrence loop
      vs O(log n) fast doubling, 85% saved over vectors up to the
      fib(370) domain boundary — the largest value that fits in a
      uint256) seeded into Season 1; the bundled challenges
      catalogued in [docs/examples.md](docs/examples.md)
- [x] Fifth example challenge (Square root: 128-step binary
      search vs Newton's method seeded from the bit length, 95%
      saved over ten vectors from 0 to 2^256 − 1, fuzz-proven
      against the search and the r² ≤ x < (r+1)² property)
      seeded into Season 1; deploy now returns an ids array and
      seeds through a helper, after the fifth challenge overflowed
      the compiler stack in both frames
- [x] Sixth example challenge (Power: O(exponent) repeated
      multiplication vs O(log exponent) exponentiation by
      squaring, 86% saved over nine vectors to the 2 ** 255 and
      10 ** 77 domain edges, overflow behaviour proven identical
      to the naive loop) seeded into Season 1
- [x] Seventh example challenge (Triangular: O(n) accumulation
      vs O(1) Gauss closed form, 96% saved over eight vectors to
      n = 1,000, divide-the-even-factor-first ordering proven
      against the loop and the T(n) − T(n − 1) = n recurrence
      over the full domain) seeded into Season 1
- [x] Eighth example challenge (GCD: subtraction Euclid vs
      remainder Euclid, 93% saved over eight vectors to the
      consecutive pair (1000, 999) — a thousand subtractions
      against three remainders — proven against the subtraction
      loop, an independent divisor search, and the divisibility
      properties over the full domain) seeded into Season 1
- [x] Ninth example challenge (ReverseBits: 256-step bit loop vs
      eight SWAR block-swap stages, 94% saved over eight vectors
      from the fixed points to the alternating patterns, proven
      against the loop, an independent bit-placement reference,
      and the involution/popcount/XOR properties over the full
      domain) seeded into Season 1
- [x] Tenth example challenge (LeadingZeros: top-down bit scan
      whose loop count is the answer itself vs eight halving
      comparisons, 94% saved over eight vectors from the clz(0) =
      256 convention case to the top-bit words, proven against
      the scan, an independent bit-length reference, and the
      shift-to-the-top property over the full domain) seeded
      into Season 1
- [x] Eleventh example challenge (DigitalRoot: repeated
      decimal digit sum, 78 divisions on a full-width input, vs
      the mod-nine closed form `1 + (x - 1) % 9`, 90% saved over
      eight vectors from the zero and multiple-of-nine cases to
      the top of the range, proven against the digit loop, the
      definitional reference, and the mod-nine congruence over
      the full domain) seeded into Season 1
- [x] Twelfth example challenge (Parity: 256-step bit loop vs
      eight XOR folds of the whole word, 95% saved over eight
      vectors from the even cases to a single top bit, proven
      against the loop, a count-modulo-two reference, and the
      flip/XOR/mirror properties over the full domain) seeded
      into Season 1
- [x] Thirteenth example challenge (PowerOfTwo: 256-step bit
      count vs clearing the lowest set bit with `x & (x - 1)`,
      96% saved over eight vectors from the zero special case to
      a single top bit, proven against the count, a halving
      reference, and the second-bit/doubling properties over
      the full domain) seeded into Season 1
- [x] Fourteenth example challenge (ByteSwap: 32-step byte
      placement loop vs five masked swap steps of doubling
      width, 89% saved over eight vectors from the fixed
      points to single bytes at each end, proven against the
      placement loop, an append reference, and the
      involution/byte-index/XOR properties over the full
      domain) seeded into Season 1
- [x] Fifteenth example challenge (TrailingZeros: upward
      bit scan vs eight halving block-emptiness questions,
      81% saved over eight vectors from the zero convention
      to a single top bit, proven against the scan, a
      division reference, and the shift/lowest-set-bit
      properties over the full domain) seeded into Season 1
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

## Seasons

A creator can group their challenges into a season
(`createSeason`, then `attachToSeason` before anyone scores and
with the challenge deadline inside the season window). Finishers
earn fixed championship points — 25 for a win down to 1 for tenth,
the same for free and paid challenges — awarded when each
challenge finalizes, in the same settlement as its prizes.
`seasonStandings` ranks players by points, then wins, then who
scored in the season first; `seasonChampion` only reports the
title as decided once the season has ended and every attached
challenge has finalized. See [docs/seasons.md](docs/seasons.md)
for the full spec.

## Anti-cheat

Before any vector runs, a solution must pass the bytecode gate:
a real contract, at most 24,576 bytes, not an EIP-1167 minimal
proxy, and no DELEGATECALL/CALLCODE anywhere in its code (the scan
skips PUSH data and the Solidity metadata trailer, so honest
compiled solutions are never false-rejected). Every submission
pins the solution's codehash in history, and
`verifySubmissionCode` tells anyone whether that address still
holds the code that scored. `inspectSolution` reports the whole
gate in one call. See [docs/anti-cheat.md](docs/anti-cheat.md) for
the full spec and its honest limits (CALL to precompiles stays
legal, public vectors can be overfit until hidden rounds land).

## Hidden vectors

Public vectors can be overfit — a solution that recognises the
known inputs and returns canned answers tops the board for almost
no gas. A creator can add a hidden round with
`enableHiddenRound`: a commitment to extra vectors plus a reveal
bond, posted before anyone enters. After the deadline the vectors
are revealed and every player's pinned best solution is re-scored
on them (anyone may run the scoring); failing a hidden vector —
or having changed code since scoring — disqualifies the player,
and the final board ranks by public + hidden gas. If the reveal
never comes, the challenge voids: entry fees refund, the bond
splits among the players. See
[docs/hidden-vectors.md](docs/hidden-vectors.md) for the full
spec, and `script/HiddenDemo.s.sol` for the overfitter getting
caught live.

## Cancellation

Challenges are immutable once created, so a creator who spots a
mistake can `cancelChallenge` — but only before anyone has scored.
Seed and sponsor top-ups refund exactly to each contributor (the
arena records contributions as they arrive), the hidden-round bond
returns to the creator, and a season challenge detaches so the
champion is never left waiting. Once a player enters, cancellation
is refused outright. See [docs/cancellation.md](docs/cancellation.md)
for the full spec.

## Practice

Nobody should pay an entry fee — or a reverting transaction —
to learn vector 3 returns the wrong answer. `practiceScore`
dry-runs a candidate against the public vectors and reports the
failure (gate, wrong answer, gas cap) with the vector index;
`practiceBreakdown` runs every vector and shows where the gas
goes; `previewSubmission` adds the rank, gap to leader and fee
due, so a client can render one honest "submit?" screen. Ties
never promise the lead, closed challenges stay practisable, and
hidden vectors stay secret. See
[docs/practice.md](docs/practice.md) for the full spec.

## Discovery

Chain state alone answers the client's questions: `recentChallenges`
(newest first) and `openChallenges` (accepting submissions, soonest
deadline first, with the total for paging) feed the home screen;
creator and player indexes list what an address published or
entered; `playerProfile` aggregates entered/leading/wins/podiums/
disqualifications/claimable (a disqualified overfitter's public lead
never counts) and `creatorProfile` partitions a creator's
challenges by lifecycle. See [docs/discovery.md](docs/discovery.md)
for the full spec.

## Tags

A creator labels a challenge with up to five canonical topic
slugs (`arrays`, `bit-tricks`) — set once, before anyone enters,
immutable afterwards, one spelling per tag (`Arrays` is invalid,
never folded). `challengesByTag` pages the topic archive in
tagging order and `openChallengesByTag` the playable subset
soonest-deadline first, so "arrays, closing soonest" renders
from state alone. See [docs/tags.md](docs/tags.md) for the slug
rules and the set-once fence.

## Cards

List screens draw cards, not ids. `openChallengeCards` renders
the open feed soonest-deadline first — title, creator, pool,
entry fee, players, leader and best score on the board that
counts (a disqualified overfitter never headlines), lifecycle
state, season, hidden-round flag and tags — in one call, and
`challengeCards(ids)` batches any id feed a client just paged
(a topic, a creator, a player). `recentChallengeCards` is the
archive, newest first. Seasons render the same way:
`openSeasonCards` is the seasons home screen soonest-end
first, `seasonCards(ids)` batches a creator's season index,
and a card's state (open / awaiting settlement / settled)
says whether its leader is provisional or the decided
champion. See [docs/cards.md](docs/cards.md) for the fields,
state codes and batch bound.

## Try it

```bash
forge test                  # unit + fuzz + invariant tests
forge build                 # compile
forge script script/Demo.s.sol   # naive vs optimized, prizes + season settled, proxy rejected
forge script script/HiddenDemo.s.sol  # overfitter leads publicly, hidden round disqualifies it
forge script script/ExamplesDemo.s.sol  # fifteen seeded challenges: 66% to 96% saved (docs/examples.md)
forge script script/CancelDemo.s.sol    # cancel before entries: refunds pulled, entry fence
forge script script/PracticeDemo.s.sol  # dry-run, breakdown, preview, then submit exact
forge script script/DiscoveryDemo.s.sol  # feeds, indexes and profiles from state alone
forge script script/TagsDemo.s.sol  # topic archive and open-by-tag feed
forge script script/CardsDemo.s.sol  # home screen as cards in one call
forge script script/SeasonCardsDemo.s.sol  # seasons screen, batch, settling
```

## Benchmarks

The arena publishes its own costs: creating the SumArray
challenge is ~1.93M gas (vectors stored on-chain, paid once by
the creator), a first submission ~519k, an improvement ~195k,
finalize ~120k and a prize claim ~33k. The benchmark suite
asserts regression bounds in CI, with an exact local gas
snapshot record (`make snapshot`). Full table and method:
[docs/benchmarks.md](docs/benchmarks.md).

## Testing

Beyond unit and fuzz tests, a stateful invariant campaign
(`test/Invariant.t.sol`) drives random interleavings of the whole
lifecycle and re-checks ETH conservation, leaderboard/history
consistency and hidden-round coherence after every step. A seeded
walk test proves the campaign actually reaches reveal,
finalization, cancellation and claims, so the invariants cannot
pass vacuously. Details and limits: [docs/invariants.md](docs/invariants.md).

## Deploy

```bash
anvil   # local chain
make deploy-local   # arena + Season 1 with the example challenges
```

Testnet steps, configuration knobs and safety notes live in
[docs/deploy.md](docs/deploy.md). Not externally audited — testnet
and local use only.
