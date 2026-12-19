# Invariant campaign

Unit and fuzz tests check one scenario at a time. The stateful
invariant campaign in `test/Invariant.t.sol` checks the properties
that must hold after *every* step of *any* interleaving of the
arena lifecycle — the class of bug where two individually-correct
features (say, cancellation refunds and hidden-round bonds) compose
into stranded or double-counted ETH.

## How it works

A handler contract drives the arena from a fixed actor set (four
pranked EOAs plus the handler itself as challenge creator) with ten
actions: create a challenge, sponsor it, submit a solution, enable
a hidden round, reveal the hidden vectors, score the hidden round,
cancel, finalize, claim, and let time pass. Every arena call is
wrapped in `try/catch`, because attempting an illegal move
(finalizing early, cancelling after entries, revealing after the
window shut) is part of the state space — it must revert cleanly
and leave the invariants intact.

Four solutions enter the field: the optimized and naive SumArray
examples, a deliberately slow correct solution, and the hardcoded
overfitter, which passes the handler's public vectors and fails its
hidden vector. Entry fees, prize shares, seeds, bonds and
deadlines are drawn from small menus so settlement paths stay
reachable within a run.

Foundry re-checks every invariant after each handler call.
`foundry.toml` bounds the default campaign (48 runs × 64 calls) so
`forge test` stays fast; CI runs the `ci` profile (128 × 80).

## The invariants

1. **ETH conservation.** The arena balance equals unsettled prize
   pools plus hidden bonds plus unclaimed claimable balances,
   summed over every challenge and every actor. Inside the same
   campaign: each pool is exactly creator/sponsor contributions
   plus one entry fee per registered player; claimable is zero
   before settlement; after settlement, claimable plus everything
   already claimed (a ghost total the handler tracks, since the
   arena zeroes balances on payout) equals pool + bond to the wei.
   The prize split, the void refund and the cancellation refund
   all have to land on that total.
2. **Board consistency.** History length equals the submission
   count; each player's stored best is the minimum of their history
   entries and the `personalBest` flags mark exactly the entries
   that lowered it; the leader holds the lowest best; the
   leaderboard is sorted, duplicate-free, and sized correctly for
   public vs final (post-hidden) boards; `rankOf` agrees with
   leaderboard position, score and gap, and reads rank 0 for
   disqualified players.
3. **Hidden-round coherence.** A bond exists exactly when a round
   is enabled; reveal and void are mutually exclusive; the scored
   counter equals the number of players flagged scored;
   disqualification zeroes hidden and final scores; a qualified
   final score is exactly public best + hidden; nothing is
   hidden-scored before reveal; a finalized hidden challenge is
   either fully scored or voided — never settled on public scores
   alone; cancelled is never finalized or voided.

## Reachability

Invariants over a campaign that never settles anything would pass
vacuously, so the handler keeps ghost counters for each successful
lifecycle transition and `test_seededWalkReachesSettlement` drives
800 seeded pseudo-random handler actions asserting submissions,
hidden rounds, reveals, finalizations, cancellations and claims
all actually happened. (The first version of that walk caught a
real campaign-design flaw: warp steps jumped over the reveal
window, so reveals never landed. The handler's time bounds and
action weights were fixed accordingly.)

## Limits

- The campaign covers challenges, prizes, hidden rounds,
  cancellation and claims. Seasons are covered by their unit/fuzz
  suite (`test/Seasons.t.sol`), not by this handler — season points
  move only inside `finalize`, whose money side is invariant-checked
  here.
- Actors are EOAs plus the handler; a claiming contract that
  reenters or rejects ETH is covered by dedicated tests in
  `test/Prizes.t.sol`.
- Forced ETH (selfdestruct) is excluded by design: the arena's
  accounting never counts it, so conservation is stated over
  accounted ETH. See `docs/prizes.md`.
- This is testing, not an audit. It raises confidence in the
  accounting and state machine; it proves nothing about gas
  measurement fairness or bytecode-gate completeness, which have
  their own specs in `docs/scoring.md` and `docs/anti-cheat.md`.
