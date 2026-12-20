# Challenge tags

Discovery answers "what is open?" and "what did this creator
publish?". Tags answer "what is this about?" — a creator labels a
challenge with up to five topic slugs (`arrays`, `bit-tricks`,
`sorting`), and any client can browse a topic from chain state
alone, with no indexer and no off-chain catalogue to trust.

## Canonical slugs

A tag is a slug, not free text:

- 2–24 bytes;
- lowercase ASCII letters, digits and hyphens only;
- starts and ends with a letter or digit;
- no two hyphens in a row.

`isValidTag(tag)` is the public check clients run before setting.
Uppercase is **invalid, never folded**: `Arrays` does not become
`arrays`. One tag has exactly one spelling, so the index cannot
fragment across variants a client would have to guess between.
Tags are labels, not descriptions — five per challenge at most
(`MAX_TAGS`), duplicates in one list revert, and the offending
index is reported (`InvalidTag(i)` / `DuplicateTag(i)`) so a
client can point at the exact entry to fix.

## Setting tags: once, before anyone enters

`setChallengeTags(challengeId, tags)` is creator-only and fenced
like season attachment and hidden rounds:

- exactly once — a second call reverts `TagsAlreadySet`;
- only before the first scored submission
  (`ChallengeHasSubmissions` afterwards);
- only while submissions are open, deadline second included
  (`ChallengeClosed` after);
- never on a cancelled challenge (`ChallengeIsCancelled`).

Tags are immutable afterwards. A challenge cannot be relabelled
once players have entered under the original labels, and the
per-tag index built in the same call therefore never needs
removal or rewriting — it is append-only like every other
discovery index. A failed set (bad slug, duplicate, too many)
leaves the challenge untagged, so the creator fixes the list and
retries. `ChallengeTagged(challengeId, tags)` records the set for
indexers that want it; nobody needs the event to read the state.

`getChallengeTags(challengeId)` returns the stored slugs in set
order (empty when untagged) and `hasTag(challengeId, tag)` probes
one label — an invalid or unknown tag is simply absent, never a
revert.

## Browsing a topic

- `tagChallengeCount(tag)` — how many challenges carry the tag.
- `challengesByTag(tag, offset, limit)` — the topic archive in
  tagging order, every lifecycle state included, paged with the
  total for "page 1 of N".
- `openChallengesByTag(tag, offset, limit)` — the playable
  subset: open means exactly what `submit` accepts (not
  cancelled, not finalized, `block.timestamp <= deadline`),
  soonest deadline first, ties in tagging order, with the total
  open count. This is the `openChallenges` rule narrowed to one
  tag, so the scan is bounded by the tag's popularity rather
  than the whole arena.

Paging matches the rest of the arena: offset past the end or
limit 0 returns an empty page, limits clamp to `MAX_PAGE` (100).
An unknown or non-canonical tag counts zero and pages empty — it
was never indexable, so it was never indexed.

The seeded Season 1 challenges are tagged at deploy time
(SumArray `arrays`/`calldata`, PopCount
`bit-tricks`/`arithmetic`, SortEight `sorting`/`arrays`), so a
fresh deployment's `arrays` feed already holds two challenges.
`script/TagsDemo.s.sol` walks the whole flow.

## Limits

Tags are creator-chosen labels: the arena enforces their form,
not their honesty — a creator can tag a sorting challenge
`arrays`, and the board, prizes and settlement neither know nor
care. There is no tag registry, no renaming and no deletion, by
design: the vocabulary stays whatever creators converge on, and
immutability is what keeps the index trustworthy. Tag feeds are
views; like the other discovery views they are priced for
`eth_call` readers, not state-changing paths.
