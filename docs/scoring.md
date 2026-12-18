# Scoring spec

How the arena measures a submission, what the number means, and what
it does not prove. This is the contract the `Arena` implementation and
its tests are held to.

## Test vectors

A challenge is an ordered list of 1–64 test vectors. Each vector is:

- `input`: opaque bytes handed to `solve(bytes)` exactly as registered
  (at most 8192 bytes). The challenge defines the encoding; the
  examples use `abi.encode(...)` of the task arguments.
- `expectedReturnHash`: `keccak256` of the raw returndata a correct
  `solve` produces. Because `solve` returns `bytes`, that returndata
  is `abi.encode(output)`, and `Arena.expectedHash(output)` computes
  the registered value for creators. Hashing the raw returndata —
  rather than decoding and re-encoding — means malformed returndata
  simply fails the hash check; there is no decoder to confuse.

Vectors are public (`getVector`), so anyone can reproduce scoring
locally before submitting. Hidden vectors are a later roadmap item
(commit/reveal rounds); until then a challenge proves "fast on these
inputs", and creators should pick vectors that represent the task,
including edge cases, rather than a single easy input.

## Measurement

For each vector, in order:

1. The arena builds `solve(input)` calldata.
2. It records `gasleft()`, then `staticcall`s the solution forwarding
   exactly the challenge's `gasCapPerVector`.
3. The vector's cost is the `gasleft()` delta. This includes the call
   itself and copying the (size-capped) returndata, identically for
   every submission, so comparisons are apples-to-apples even though
   the absolute number is "gas through the arena", not "gas of the
   function in isolation".
4. Returndata larger than 8192 bytes is rejected before copying, so a
   solution cannot make the arena pay unbounded copy gas outside the
   per-vector cap.

The score is the sum over all vectors. Any vector that reverts, runs
out of gas under the cap, returns oversized data, or returns the wrong
hash reverts the whole submission: a recorded score always means
correct on every vector. There is no partial credit, because partial
credit would reward solutions that only handle the easy vectors.

## Why staticcall

`staticcall` forbids state writes, value transfers, and `CREATE` in
the callee. That removes the classic cheats by construction:

- **Caching**: a solution cannot store answers from earlier vectors
  (or earlier submissions) and replay them cheaply.
- **Reentrancy**: the solution cannot call back into the arena and
  mutate scores mid-measurement.
- **Environment tricks**: block/state reads are still possible, but
  they cost gas and the vectors are fixed, so they buy nothing.

What staticcall does not stop: a solution that hardcodes the public
vectors' answers (mitigated by representative vectors now, hidden
vectors later), and bytecode that is simply very clever — which is
the point of the arena.

## Records

- `bestOf[challengeId][player]`: the player's lowest score; only
  improvements replace it. A worse resubmission still counts in
  `submissions` but changes nothing else.
- `leader` / `bestScore`: the lowest score overall. Ties keep the
  earlier leader — reaching a score first is worth something, and it
  stops last-block tie-sniping from churning the record.
- Submissions close after the challenge deadline
  (`block.timestamp > deadline` reverts).

## Limits

- Scores are only comparable within one challenge (same vectors, same
  cap) and, strictly, on one chain's gas schedule. A hard fork that
  reprices opcodes changes what "optimal" means; old scores stay as
  history, new submissions are measured under the new schedule.
- The gas cap is per vector, so a creator who sets it too low makes
  the challenge unsolvable and too high invites griefing-by-burn
  (bounded by the submitter paying for their own transaction).
- Deployment cost is not scored. A solution with huge bytecode that
  runs cheap is legal; bytecode-size limits are a roadmap anti-cheat
  item, not a silent assumption.
