# Discovery and profiles

The arena's promise is that chain state alone is enough: a fresh
client should not need an event indexer to render a home screen, a
creator page or a player record. Discovery is the set of indexes and
aggregating views that keep that promise.

## Indexes

Three append-only indexes are maintained as a side effect of the
actions themselves, each appended exactly once, so creation and
`submit` stay O(1):

- **Creator challenges** — appended in `createChallenge`.
  `creatorChallengeCount(creator)` and
  `getCreatorChallenges(creator, offset, limit)` (creation order).
- **Creator seasons** — appended in `createSeason`.
  `creatorSeasonCount(creator)` and `getCreatorSeasons(...)`.
- **Player challenges** — appended on a player's *first* scored
  submission to a challenge; improvements never re-enter.
  `playerChallengeCount(player)` and `getPlayerChallenges(...)`
  (first-entry order). `submissionsOf(player)` counts every scored
  submission across all challenges; rejected submissions revert and
  count nowhere, matching the history rule.

All list views page like the rest of the arena: an offset past the
end or a limit of 0 returns an empty page, and limits clamp to
`MAX_PAGE` (100). Unknown addresses are not errors — they have empty
indexes.

## Feeds

- `recentChallenges(offset, limit)` — newest challenge first. The
  home-screen feed.
- `openChallenges(offset, limit)` — challenges accepting submissions
  right now, soonest deadline first (ties by creation order),
  returning the page plus the total open count for "page 1 of N".
  Open means exactly what `submit` accepts: not cancelled, not
  finalized, and `block.timestamp <= deadline` — the deadline second
  itself still counts. The scan and sort happen in memory inside the
  view, like `leaderboard`, so the cost falls on the reader
  (free via `eth_call`) and no state-changing path pays it.

## Player profile

`playerProfile(player)` aggregates the entered challenges in one
call: `entered`, `submissions`, `leading` (unsettled challenges
currently ranked first), `wins` and `podiums` (finalized ranks 1 and
1–3), `disqualifications`, and unclaimed `claimable` wei.

Ranks read the board that counts per challenge — the same `_rankOf`
behind `rankOf` — so once a hidden round completes, a disqualified
overfitter's public lead counts as neither leading nor a win, and a
voided challenge (withheld reveal) crowns nobody while its bond
split still shows in `claimable`. A stranger gets an all-zero
profile, not a revert.

## Creator profile

`creatorProfile(creator)` aggregates the created challenges:
`challenges`, `seasons`, and a lifecycle partition — `open`,
`awaitingFinalization` (deadline passed, hidden reveal/scoring may
still be pending), `finalized`, `cancelled` — which always sums to
the total. `totalContributed` is the creator's seed plus any sponsor
top-ups to their own challenges (entry fees excluded);
`claimable` is unclaimed wei on their own challenges: returned
hidden bonds, cancellation refunds and no-player pools.

## Limits

Profiles and feeds walk stored lists inside views. That is free for
`eth_call` readers and bounded in practice by how much one address
has done, but these views are not meant to be called from
state-changing paths, and a client rendering thousands of entries
should page the indexes rather than aggregate blindly. Nothing here
changes scoring, prizes or settlement — discovery only reads the
state the rest of the arena already maintains, plus the three
indexes above.

Topic browsing lives in [tags.md](tags.md): creator-set canonical
slugs, a per-tag archive and an open-by-tag feed, built on the
same append-only index discipline as the indexes above.
