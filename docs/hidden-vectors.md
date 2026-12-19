# Hidden vectors

Public test vectors can be overfit: a solution that recognises the
known inputs and returns canned answers burns almost no gas and
tops the board without solving anything (see
`src/examples/HardcodedSum.sol`). A hidden round closes that hole
with commit/reveal: the creator commits to extra vectors before
anyone enters, reveals them after submissions close, and every
player's best solution is re-scored on inputs it has never seen.

## Timeline

1. **Commit.** Before any submission, the creator calls
   `enableHiddenRound(challengeId, commitment, revealDeadline)`
   with a bond as `msg.value`. The commitment is
   `hiddenCommitmentFor(hiddenInputs, hiddenExpectedHashes, salt)`
   — `keccak256(abi.encode(inputs, hashes, salt))`. The salt must
   be a full-entropy random `bytes32` kept secret until reveal:
   with a guessable salt anyone could brute-force likely hidden
   inputs against the commitment and overfit to them anyway.
   Because the commitment predates every submission, the creator
   cannot tailor the hidden vectors to the field either.
2. **Compete.** Submissions work exactly as before, scored on the
   public vectors. The arena pins each player's best solution
   address and its codehash (`bestSolutionOf`, `bestCodeHashOf`) —
   that exact code is what the hidden round will re-score.
3. **Reveal.** After the submission deadline and no later than
   `revealDeadline` (at most 30 days past the deadline, and inside
   the season window for season challenges), anyone holding the
   vectors and salt calls `revealHiddenVectors`. Revealing early
   is rejected — it would leak the vectors while entries are open.
   Revealed vectors are stored on-chain (`getHiddenVector`), so
   the round is auditable afterwards. The caller need not be the
   creator: the commitment binds the vectors, so a creator can
   hand the reveal to a backup.
4. **Hidden scoring.** Anyone may call `scoreHidden(challengeId,
   player)` or page the field with `scoreHiddenBatch` — scoring
   is permissionless so settlement cannot be held hostage. Each
   player's pinned best solution is re-run on the hidden vectors
   under the same per-vector gas cap:
   - code at the address no longer matches the pinned codehash →
     disqualified (`DQ_CODE_CHANGED`);
   - any hidden vector fails (wrong answer, revert, gas cap,
     oversized return) → disqualified (`DQ_VECTOR_FAILED`, with
     the vector index in the event);
   - all pass → `finalScore = public best + hidden gas`.
5. **Settle.** Once every player is hidden-scored, the
   leaderboard and `rankOf` flip — once, atomically — to final
   scores with disqualified players removed. `finalize` then pays
   prizes and season points on that final board exactly as it
   would on the public board, and the creator's bond returns as a
   claimable balance.

## If the reveal never comes

The hidden round is part of the rules players entered under, so
withholding the reveal cannot crown a public-only winner.
`finalize` before the reveal deadline reverts
(`HiddenNotRevealed`); after it, the challenge **voids**: entry
fees refund to the players, the creator's bond splits equally
among them (dust to the first player), the remaining pool (seed
and sponsor money) returns to the creator, and no season points
are awarded. With no players, pool and bond both return to the
creator. The bond is what makes this more than a shrug — a
creator who might not reveal should post a bond worth caring
about, and players can read it in `hiddenStatus` before entering.

## Design choices and limits

- **Opt-in per challenge.** Plain challenges settle at the
  deadline as before; `enableHiddenRound` works on free, prize
  and season challenges alike, but only before the first
  submission — nobody's rules change mid-game.
- **Final score adds public and hidden gas**, so both rounds
  count and a solution must be genuinely cheap, not just correct
  on unseen inputs. Ties still break toward the earliest public
  best.
- **The creator knows the hidden vectors.** Nothing stops a
  creator from leaking them to a favoured player off-chain; the
  commitment only proves the vectors were fixed in advance. This
  is the same trust every judged competition carries, made
  explicit: check the creator and the bond before entering.
- **Bond sizing is the creator's choice** (any positive amount).
  A dust bond on a large pool is a visible red flag, not a
  protocol failure.
- **Hidden vectors obey the public bounds** (≤ 64 vectors, ≤ 8 KB
  inputs, same gas cap), so hidden scoring costs what public
  scoring cost, per player, whoever calls it.
