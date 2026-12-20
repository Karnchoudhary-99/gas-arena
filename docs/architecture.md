# Architecture: Arena + linked libraries

`Arena` is the only stateful contract and the whole public API:
every function, event and error a client uses lives on it, with the
same ABI it had as a single contract. Feature clusters behind that
API live in external libraries under `src/libraries/`, reached by
`delegatecall`, so they execute against Arena's storage, see the
original `msg.sender`/`msg.value`, and emit events from Arena's
address.

## Why: EIP-170

As one contract, Arena's runtime reached **31,250 bytes** — past
EIP-170's 24,576-byte contract-size limit, so it could not deploy
to a real EVM chain at all. The test suite stayed green throughout:
Foundry's test EVM does not enforce EIP-170 on `new Arena()`.
Lowering `optimizer_runs` barely helped (30,932 at 1 run) and
`via_ir` hit stack-too-deep, so the fix is structural: move whole
feature clusters behind single library entry points. (Extracting
small helpers does not work — each delegatecall stub plus ABI
encode/decode at every call site eats the saving.)

After the split Arena was **23,158 bytes**; season admin, prize
top-ups and challenge tags have since joined their libraries,
the challenge-card views took three more extractions —
submission (`Scoring`), creation (`Creation`) and the
summary/roster/history/season reads — and the season-card
views took the prize claim (`Settlement.claim`), the submit
registries (`Scoring.afterSubmit`), seed recording
(`Settlement.recordSeed`), season entry points by id
(`SeasonStandings`), plus internalising the code constants
documented numerically (`PRACTICE_*`, `DQ_*`, `BPS`,
`MAX_POINTS_RANK`, `MAX_REVEAL_WINDOW` — getters for values
the docs already state as numbers). Arena is now
**24,440 bytes** (136 bytes of margin) across twelve
libraries, every one far under the limit. That margin is
deliberately thin but guarded: the next feature starts with
another extraction, not with spending it.

| Contract | Runtime (B) | Holds |
| --- | ---: | --- |
| Arena | 24,440 | State, wrappers |
| BytecodeGate | 1,401 | Minimal-proxy + forbidden-opcode gate, `inspectSolution` |
| VectorMeasure | 969 | The measured `staticcall` behind every score |
| Practice | 3,132 | `practiceScore`, `practiceBreakdown`, `previewSubmission` |
| Ranking | 2,962 | Leaderboard order, ranked list, `rankOf` |
| SeasonStandings | 6,635 | Season admin, standings/rank/champion, points table, season views |
| Discovery | 5,083 | Player/creator profiles, recent/open feeds, summary/vector/roster/history reads |
| Settlement | 5,521 | Contributions, seed, top-ups, prize info, cancellation, finalize/void, season points, claims |
| HiddenRound | 4,562 | Hidden-round enable/reveal/status/scoring |
| Tags | 3,913 | Tag validation, set-once fence, per-tag index and open feed |
| Cards | 6,615 | Challenge cards (single, batch, open/recent feeds), season cards (single, batch, open feed) |
| Scoring | 2,363 | Submission gate, measured scoring, best/leader/history writes, submit registries |
| Creation | 2,443 | Challenge creation validation and storage |

Shared structs (`Challenge`, `Season`, `Submission`, profiles,
preview, card) are file-level types in `src/ArenaTypes.sol` so libraries
can take `Challenge storage` parameters without circular imports.
They encode as exactly the tuples they did nested inside Arena;
the public ABI is unchanged (verified entry-for-entry).

## Rules the split keeps

- **One implementation per rule.** The leaderboard view, prize
  finalization and profiles all read ordering from `Ranking`;
  submit, practice and hidden scoring all measure through
  `VectorMeasure` and gate through `BytecodeGate`. A practice
  score is still the score submit records: the gas snapshot is
  taken inside `VectorMeasure`, around the solution call only.
- **Errors and events keep their identity.** Libraries define
  errors/events with the same signatures as Arena's, so selectors
  and topics match, and delegatecall makes the emitting address
  Arena. Callers cannot tell which side of the split reverted.
- **Constants are mirrored, not shared.** Libraries carry internal
  copies of the Arena constants they need (`MAX_PAGE`,
  `PRACTICE_*`, …), each marked as a mirror. Changing a bound in
  Arena means changing its mirrors — grep the constant name.
- **Size is guarded.** `test/Deployability.t.sol` asserts Arena
  and every library fit EIP-170, and CI runs
  `forge build --sizes`, which fails on any oversized contract.
  A new feature that pushes Arena back over the limit fails
  loudly instead of silently undeploying the arena again; the
  remedy is another cluster extraction, not optimizer tuning.

Deployment and library linking are covered in
[deploy.md](deploy.md).
