# Contributing

## Setup

```bash
git clone --recurse-submodules <repo-url>
forge build
forge test
```

Solidity is pinned (0.8.39, optimizer 200 runs in foundry.toml)
because gas scores must be reproducible across machines and CI.
Do not bump the compiler or optimizer settings in a feature PR;
that is its own reviewed change with a regenerated gas snapshot.

## Ground rules

- **Tests alongside code.** New behaviour needs unit tests;
  anything with a correctness claim that fuzzing can check
  (a new example solution, a ranking rule) needs a fuzz test
  against an independent reference, not against itself.
- **Gas is the product.** Run `make snapshot-check`; if your
  change intentionally moves benchmark gas, run `make snapshot`
  and commit the diff in the same PR with the reason in the
  commit message.
- **Size is a release gate.** `forge build --sizes` must pass:
  Arena once exceeded EIP-170 and could not deploy at all.
  New feature clusters may need a library under `src/libraries/`
  (see docs/architecture.md) rather than more Arena bytecode.
- **Docs are part of the feature.** Each feature cluster has a
  spec in `docs/` including its honest limits. Update it, and
  the README roadmap, in the same PR.
- **Formatting:** `forge fmt` before committing; CI checks it.
- Commit messages are conventional (`feat:`, `fix:`, `test:`,
  `docs:`, `chore:`, `refactor:`), one logical unit per commit.

## Adding an example challenge

1. Naive and golfed solutions in `src/examples/`, each with a
   comment explaining the golfing lesson they teach.
2. Canonical vectors in `ExampleChallenges` with expected outputs
   derived from an independent reference implementation in the
   same library — never hand-typed, never derived from either
   solution.
3. Fuzz the golfed solution against the naive one and the
   reference; assert the golfed score beats the naive score in
   the arena itself.
4. Seed it in `script/Deploy.s.sol` (with its two topic tags),
   show it in `script/ExamplesDemo.s.sol`, and update every
   surface that counts the examples: the catalog and score table
   in docs/examples.md, the scores in docs/benchmarks.md, the
   seeded list in docs/deploy.md, the README roadmap and demo
   line, and the deploy/benchmark test counts. Counts that lag
   the seed set are the drift `make check-docs` exists to catch;
   run it (after `forge build`) before pushing.
