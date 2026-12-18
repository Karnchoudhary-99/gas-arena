# Prizes: entry fees, pools, and payout

A challenge may carry a prize pool in ETH. Three sources feed it,
one split empties it, and winners pull their own money out. This
document is the spec; `test/Prizes.t.sol` is the proof.

## Configuring a prize challenge

The prize overload of `createChallenge` adds two parameters and
accepts the seed pool as `msg.value`:

- `entryFee` — wei charged on a player's **first scored
  submission**. Later submissions from that player must carry no
  value at all: improvements are free, because charging per attempt
  would punish the iteration the arena exists to encourage.
  `0` means a free challenge (the original `createChallenge`
  signature is exactly that).
- `prizeSharesBps` — the share of the pool per rank in basis
  points, rank 1 first: `[7000, 3000]` pays 70% / 30%. At most
  `MAX_PRIZE_RANKS` (10) ranks, every share positive, and the sum
  exactly 10,000 — a split that leaves part of the pool unassigned
  is rejected at creation, not discovered at payout. An **empty
  array means winner-take-all**, and `getPrizeInfo` reads it back
  as `[10000]` so clients never special-case it.

## Where the pool comes from

1. **Creator seed** — `msg.value` at creation.
2. **Sponsor top-ups** — anyone may call `addPrize(challengeId)`
   with value while the challenge is open. The pool freezes at the
   deadline, so the split that finalizes is the split players
   competed for.
3. **Entry fees** — each player's first scored submission adds
   exactly `entryFee`. The fee must match exactly
   (`WrongEntryFee(expected, sent)` otherwise): overpayment is an
   error, never stranded wei. A first attempt that fails any vector
   reverts whole, fee included — nobody pays for a solution that
   never scored.

Pool accounting is internal. ETH forced into the arena by
`selfdestruct` is not counted in any pool and cannot be paid out;
that is a deliberate choice, since counting raw balance would let
anyone inflate (or confuse) a specific challenge's prize.

## Finalization

After the deadline anyone may call `finalize(challengeId)`, exactly
once. It pays the leaderboard order the board already shows — both
read the same `_ranked` helper, so payout order and displayed order
cannot disagree — and writes **claimable balances** instead of
pushing ETH:

- **Fewer players than paid ranks:** the filled ranks' shares
  renormalize proportionally. Two players under a 50/30/20 split
  take 62.5% / 37.5% (500/300 of an 800-wei pool), not 400/240 with
  160 stranded. The whole pool always goes to the people who
  showed up.
- **Division dust** goes to rank 1, so claimable balances sum to
  the pool to the wei (100 wei under 3333/3333/3334 pays
  34/33/33). A fuzz test asserts conservation for arbitrary pools.
- **No players at all:** the pool becomes claimable by the creator.
  Entry fees cannot exist without a scored submission, so this only
  returns seed and sponsor money — sponsors accept that by topping
  up a challenge nobody entered.

## Claiming

`claimPrize(challengeId)` is pull-based: the balance is zeroed
before the transfer (checks-effects-interactions) and a mutex
guards reentry across challenges, so a claiming contract cannot
collect twice. If the transfer itself fails — a winner whose
address rejects ETH — the call reverts and the balance is restored
for a later retry; one rejecting winner never blocks anyone else.

## What this does not do

- **No seasons yet.** A "season" today is one challenge with a
  deadline; recurring seasons with standings across challenges are
  future work.
- **No token prizes.** ETH only; ERC-20 pools would need transfer
  accounting per token.
- **No refunds for entered players.** Once your first submission
  scores, the fee is in the pool and the split decides where it
  goes. That is the game; the fee and split are public before you
  enter (`getPrizeInfo`).
