# Changelog

## 1.0.0 — 2026-12-23

First complete release. Everything below is on-chain in one Arena
contract (24,440 B runtime, inside the EIP-170 limit) plus external
libraries behind the same ABI; 264 Foundry tests (unit, fuzz and a
stateful invariant campaign) pass in CI.

- Challenges from public test vectors, scored by exact measured gas
  over `staticcall` under a per-vector cap; best-per-player and
  leader tracking with earliest-best tie-breaks.
- Leaderboard, rank and submission-history views readable from
  chain state alone, plus discovery feeds, challenge/season cards,
  tags and player/creator profiles — no event indexer needed.
- Prizes: creator-seeded pools, sponsor top-ups, entry fee on the
  first scored submission, basis-point splits with renormalization
  and dust to rank 1, pull-based claims.
- Seasons: championship points (25/18/15/…/1), cross-challenge
  standings and a champion decided only after every challenge
  settles.
- Anti-cheat: EIP-170 size gate, EIP-1167 proxy rejection,
  DELEGATECALL/CALLCODE opcode scan, codehash pinning.
- Hidden-vector commit/reveal rounds with a reveal bond:
  overfitters are disqualified on re-score, a withheld reveal
  voids the challenge with refunds.
- Cancellation before anyone enters, with exact contributor
  refunds; practice scoring that promises the recorded score.
- Fifteen seeded example challenges (SumArray to TrailingZeros),
  each a naive solution beside a golfed one saving 66% to 96%,
  with a benchmark suite and regression bounds in CI.
- Deploy and demo scripts for anvil and testnets; a docs guard
  (`tools/check_docs.py`) keeps counts, savings and the
  verify-contract library list in agreement with the code.

Not externally audited — local and testnet use only.
