# Cancellation: the creator's escape hatch, before entries

A challenge is immutable once created — vectors, deadline, entry
fee and prize split are all fixed, on purpose. That makes a
mistyped expected hash or a wrong deadline expensive: without an
exit, the creator's seed (and any sponsor top-ups) would sit locked
until the deadline, then settle through the no-players finalize
path. `cancelChallenge` is that exit, fenced so it can never be
used against players. This document is the spec;
`test/Cancellation.t.sol` is the proof.

## The rules

`cancelChallenge(challengeId)` succeeds only when **all** of these
hold:

- the caller is the challenge creator (`NotChallengeCreator`),
- the challenge is not already cancelled (`ChallengeIsCancelled`),
- submissions are still open — the deadline has not passed
  (`ChallengeClosed`; after the deadline, `finalize` is the
  settlement path, including for a challenge nobody entered),
- **zero scored submissions** (`ChallengeHasSubmissions`).

The last rule is the load-bearing one. Once a single player has
entered — possibly paying an entry fee — the challenge must run its
course. A creator who could cancel after seeing the field could
cancel their way out of paying a winner, so the arena simply does
not offer that move.

## What cancellation refunds

Every wei that went in comes back to whoever put it in:

- the creator's seed returns to the creator,
- each sponsor top-up returns to that sponsor — exactly, including
  repeat top-ups summed per sponsor,
- the hidden-round reveal bond returns to the creator.

Refunds land as claimable balances, pulled with the same
`claimPrize` winners use. Nobody is pushed ETH, so a contributor
whose address rejects transfers cannot block the cancellation, and
the reentrancy guard on claims covers refunds too.

This works because the arena records contributions as they arrive:
`contributionOf(challengeId, who)` holds the creator's seed plus
each sponsor's top-ups, and `getSponsors` lists the distinct
contributors in first-contribution order. Entry fees are **not**
contributions — they are the players' stake in the split — and with
zero submissions none exist, so contributions sum to the prize pool
to the wei. A fuzz test proves claimable-after-cancel equals
pool + bond for arbitrary seeds, top-ups and bonds.

Distinct contributors are capped at `MAX_SPONSORS` (64): the
cancellation refund loop walks the contributor list, and the cap
keeps that loop's cost predictable forever. A known contributor may
always top up further; only a *new* contributor past the cap is
rejected (`TooManySponsors`).

## What a cancelled challenge refuses

Cancellation is terminal. A cancelled challenge rejects submissions,
sponsor top-ups, hidden-round setup, season attachment, hidden
reveal and finalization — all with `ChallengeIsCancelled` — and
`isCancelled(challengeId)` reports the state to clients. The
contribution record stays readable as history; the claimable
balances are the live money.

If the challenge belonged to a season, cancellation detaches it
(swap-and-pop from the season's challenge list), so
`seasonChampion` is never left undecided waiting on a challenge
that will not settle. No points are awarded for a cancelled
challenge — nobody played it.

## Honest limits

- Cancellation is creator-only and pre-entry only. There is no
  governance, no sponsor vote and no mid-challenge abort: a
  challenge with entries settles through `finalize` (or the
  hidden-round void path) whatever happens.
- Sponsors of a challenge that runs but attracts no players still
  settle through the documented no-players finalize path (pool to
  the creator — see [prizes.md](prizes.md)). Cancellation is the
  creator choosing to hand sponsor money back early; it is not a
  sponsor right to demand it back.
