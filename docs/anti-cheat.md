# Anti-cheat

The arena's foundation is `staticcall` scoring (see
[scoring.md](scoring.md)): a solution cannot write state, cache
answers between vectors, reenter the arena, or move funds. This
document covers the bytecode gate layered on top of it — what a
solution contract must look like before its vectors even run, and
how a recorded score stays tied to the exact code that earned it.

## The bytecode gate

`submit` checks the solution address before scoring, in this
order:

1. **It is a contract.** No code (EOA or precompile) reverts
   `SolutionNotContract`.
2. **Size ≤ 24,576 bytes** (`MAX_SOLUTION_BYTES`, the EIP-170
   limit). Anything bigger reverts `SolutionTooLarge(size)`. The
   cap also bounds the cost of the opcode scan below, which the
   submitter pays for.
3. **Not an EIP-1167 minimal proxy** (`isMinimalProxy`). A clone
   forwards every call to an implementation elsewhere; the score
   would be pinned to an address whose behaviour lives in another
   contract. Reverts `ProxySolution`.
4. **No DELEGATECALL (0xf4) or CALLCODE (0xf2) anywhere in the
   bytecode** (`forbiddenOpcode`). Either opcode executes another
   contract's code as the solution's own — a proxy by another
   name, whatever shape it takes. Reverts
   `ForbiddenOpcode(opcode)`.

The scan walks real instruction boundaries, skipping PUSH
immediates, so `0xf4` bytes inside pushed data are fine. The
Solidity metadata trailer (CBOR plus its 2-byte length) is
excluded: its hash bytes are data, and scanning them would
randomly reject honest compiled solutions. Dead code after a
`RETURN` still counts — a golfed solution has no reason to carry
forwarding opcodes anywhere. The walk is assembly because it runs
on every submission over up to 24 KB of code.

`inspectSolution(solution)` returns the whole report in one call
(size, codehash, proxy flag, forbidden opcode, eligible) so a
client can explain a rejection before the player pays for a
reverting transaction.

## Codehash pinning

Every history entry records `codeHash`, the keccak256 of the
solution's bytecode at scoring time (also in the
`SubmissionScored` event). `verifySubmissionCode(challengeId,
index)` compares it against the code at that address now:

- `true` — the address still holds byte-for-byte the code that
  scored.
- `false` — the contract was upgraded or metamorphically
  redeployed after scoring. The recorded score stands as history,
  but that address should no longer be trusted as the solution
  that earned it.

Identical bytecode submitted by two players is allowed — golf
converges on the same bytes, and pinning makes copying *visible*
(same codehash in history) rather than punishable. Ties still go
to whoever scored first.

## Challenge-side bound

`createChallenge` rejects a per-vector gas cap above
`MAX_GAS_CAP_PER_VECTOR` (5,000,000) with `GasCapTooLarge`. A cap
larger than a block could hold would make every submission
impossible while the challenge still collected sponsor top-ups.

## Known limits (honest list)

- **CALL / STATICCALL stay legal.** Precompiles (ecrecover,
  sha256, modexp, …) are legitimate golf tools, and the target of
  a call cannot be determined statically. A solution could in
  principle read precomputed answers from a mutable oracle
  contract. The mitigations are transparency (the bytecode is
  pinned and inspectable) and hidden-vector rounds, whose unseen
  inputs an oracle would have to answer live; banning all calls
  would ban precompiles too.
- **No fresh-deployment proof.** Nothing on-chain proves when a
  contract was deployed, so the arena does not pretend to require
  it. Codehash pinning is the substitute: whatever code scored is
  identified forever.
- **Public vectors can be overfit** — on a plain challenge. A
  solution can hardcode the known inputs; creators who care
  enable a hidden round (commit/reveal with a reveal bond), and
  the overfitter is disqualified on inputs it never saw. See
  [hidden-vectors.md](hidden-vectors.md).
- **The scan is a denylist of two opcodes**, not a proof of
  honesty. It removes code-forwarding; it cannot remove every
  trick. Scores are evidence, and the pinned bytecode lets anyone
  audit the evidence.
