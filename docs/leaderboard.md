# Leaderboard and history

Everything a scoreboard UI needs is readable from arena state — no
indexer, no trusted server. This note describes the views, the
ordering rules, and why the work is split the way it is.

## What is stored

Per challenge, `submit` maintains three things beyond the leader and
each player's best score:

- **Player registry** — every address that has scored, in
  first-submission order (`playerCount`, `getPlayers`). A player is
  added on their first scored submission and never duplicated.
- **Submission history** — one entry per scored submission
  (`historyCount`, `getSubmission`, `getHistory`): player, solution
  contract, score, timestamp, and whether it was a personal best or
  took the lead. Failed submissions revert, so history only ever
  holds real scores; its length always equals the challenge's
  `submissions` count.
- **Best-set sequence** — the submission number at which each
  player's current best was set. Internal; it exists to break ties.

Storing history on-chain costs more gas per submission than emitting
events alone. That is deliberate: a fresh client can render the whole
story of a challenge with plain `eth_call`s, and the history cannot
be quietly rewritten by whoever runs a frontend. The
`SubmissionScored` event is still emitted for indexers that prefer it.

## Ordering rules

- The leaderboard ranks by best score, lowest first.
- Ties break toward whoever set their best **earliest** — the same
  rule that keeps the stored leader on a tie. Matching the leader's
  score later earns rank 2, not a shared rank 1, so ranks are always
  a strict 1..n ordering with no ambiguity for prizes to argue over.
- Improving your best moves your tie-break sequence to the improving
  submission. A worse resubmission changes nothing but history.

## Views

| View | Returns |
| --- | --- |
| `leaderboard(id, offset, limit)` | Ranked `(players, scores)` page; `offset 0` + small limit is top-N |
| `rankOf(id, player)` | `(rank, bestScore, gapToLeader)`; rank 0 if never scored |
| `getPlayers(id, offset, limit)` | Registry page, first-submission order |
| `getHistory(id, offset, limit)` | History page, chronological |
| `getSubmission(id, index)` | One history entry |
| `playerCount(id)` / `historyCount(id)` | Page totals |

All paged views share one contract: an offset past the end or a limit
of 0 returns an empty page (clients page until empty), and limits
clamp to `MAX_PAGE` (100) instead of reverting.

## Why sorting lives in a view

`submit` stays O(1) in the player count: it appends to the registry
and history and updates two mappings. The alternative — maintaining a
sorted array on every submission — would make each new player's
submission more expensive than the last and let a crowd grief the
gas cost of competing.

Instead `leaderboard` copies the registry into memory and insertion
sorts it inside the view. That is O(n²) in the player count, paid by
whoever reads the board — free through `eth_call`, which is how
scoreboards read. The sort must never be called from a
state-changing path; if a future feature (prize payout) needs ranks
on-chain, it should settle a bounded top-N rather than sort everyone.
`rankOf` avoids sorting entirely: it counts how many players rank
strictly before the given one, O(n) in a view.

## Limits

- A challenge with tens of thousands of players makes a full-board
  `eth_call` heavy for the node serving it. Paging bounds the
  response size, not the sort; top-N reads still sort everyone.
  Acceptable at this scale, noted here so nobody is surprised.
- History grows forever. That is the point of an on-chain record,
  and the per-submission cost is the player's own.
