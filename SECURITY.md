# Security policy

## Status

gas-arena is **not externally audited**. It is built and tested
for local and testnet use. Do not deploy it to a chain holding
real value, and do not seed prize pools you cannot afford to
lose, until it has had an independent audit.

## What the design already defends

- Solutions run under `staticcall`: they cannot write state,
  cache answers between vectors, reenter, or move funds.
- A bytecode gate rejects oversized contracts, EIP-1167 minimal
  proxies, and DELEGATECALL/CALLCODE before any vector runs;
  every submission pins its solution's codehash in history.
- Hidden-vector commit/reveal catches overfitting to public
  vectors; a withheld reveal voids the challenge with refunds.
- Prize claims are pull-based, zeroed before transfer, and
  guarded by a reentrancy mutex. Cancellation is impossible
  once anyone has entered, so a creator cannot cancel out of
  paying a winner.
- A stateful invariant campaign re-checks ETH conservation,
  board consistency and hidden-round coherence after every
  lifecycle step (see docs/invariants.md).

Honest limits are documented per feature in `docs/` — start
with docs/scoring.md and docs/anti-cheat.md.

## Reporting a vulnerability

Please report privately rather than opening a public issue with
exploit details: use GitHub's private vulnerability reporting
for this repository (Security tab → Report a vulnerability).
Include the affected function, a minimal reproduction (a failing
Foundry test is ideal), and the impact you believe it has.
Reports about the documented limits above are still welcome —
a limit that can be narrowed is a contribution, not a nuisance.
