# Practice scoring spec

Gas golfing is iteration: deploy a candidate, measure it, shave
another opcode, measure again. That loop should not cost a
reverting transaction — or an entry fee — every time a vector
fails. Three view functions make the arena itself the measuring
tool, so what a player sees in practice is what `submit` records.

## `practiceScore(challengeId, solution)`

Dry-runs a solution against the challenge's public vectors and
reports instead of reverting:

- `passes` — the bytecode gate and every vector passed.
- `score` — the full score when passing; on a vector failure,
  the partial sum through the failing vector (diagnostic only,
  never comparable to a full score); 0 on a gate failure.
- `failedVector` — index of the failing vector, or
  `type(uint256).max` when no vector failed.
- `failure` — one of the `PRACTICE_*` codes:

  | Code | Meaning |
  | --- | --- |
  | 0 | passed |
  | 1 | not a contract |
  | 2 | bytecode over the EIP-170 cap |
  | 3 | EIP-1167 minimal proxy |
  | 4 | DELEGATECALL/CALLCODE present |
  | 5 | vector call failed (revert or gas cap) |
  | 6 | wrong answer |
  | 7 | returndata over the size cap |

Measurement is identical to `submit`: same gate (same order, so
the practice explanation is the revert avoided), same
`staticcall` per vector under the same gas cap, same summed
`gasleft()` deltas. Memory is pre-expanded before each snapshot
so arena-side expansion gas cannot make the same code score
differently through different entry points — a passing practice
score is the score `submit` records for the same code, and the
tests and demo assert that equality exactly.

Deliberately ignored: deadline, cancellation and entry fee.
Practising on a closed or cancelled challenge is how players
learn from finished challenges. Hidden vectors are never
practised — they stay secret until reveal by construction, so a
perfect practice score still does not prove a solution
generalises.

## `practiceBreakdown(challengeId, solution)`

Per-vector detail: `gasUsed[i]` and `vectorFailures[i]` for every
vector. Unlike `practiceScore`, which stops at the first failure
exactly as `submit` does, the breakdown runs every vector — a
player fixing vector 1 learns vector 4 is also wrong in the same
call, and a player golfing sees which vector is expensive. When
every vector passes, the `gasUsed` entries sum to the practice
score. A gate failure runs no vectors: both arrays are empty and
`failure` is the gate code. Otherwise `failure` is the first
vector failure, or 0.

## `previewSubmission(challengeId, player, solution)`

One call for an honest "submit?" screen: the practice result plus
what `submit` would do with it right now.

- `submittable` — challenge open (not cancelled, deadline not
  passed). Closed challenges preview the practice result with
  rank 0: the vectors still measure, but no rank is on offer.
- `entryFeeDue` — the fee a first scored submission would owe;
  0 for a returning player or a free challenge.
- `personalBest` — the score beats the player's existing best
  (or they have none).
- `wouldRank` — rank the score would hold, in board order:
  lower first, and an existing player on the same score ranks
  ahead because they reached it earlier. A tying preview never
  promises the lead. A non-improving score changes nothing, so
  the preview reports the player's current rank.
- `gapToLeader` — gas to shave to match the leader's score
  (0 when leading or tied at the top).
- `wouldLead` — `wouldRank == 1`.

## Limits

- Practice is a view: free via `eth_call`, but a client that
  sends it as a transaction pays for the measurement like any
  other call. Nothing is recorded either way.
- The score is measured through the arena (call plus returndata
  copy), identically for everyone — see
  [scoring.md](scoring.md) for what the number means.
- A solution can behave differently when it detects it is being
  practised (e.g. by reading `gasleft()` or the caller). That
  buys nothing: the recorded score comes from `submit`, and the
  hidden round re-scores the pinned code.
