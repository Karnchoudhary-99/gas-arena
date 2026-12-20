# Challenge cards

The id feeds (`openChallenges`, `recentChallenges`,
`challengesByTag`, creator/player indexes) answer "which
challenges?" — but a client draws titles, pools, leaders and
tags, and stitching those together cost one `eth_call` per
field per challenge. A **card** is one challenge as a list
screen renders it, and the card views return them in one call:

- `challengeCard(id)` — one card; unknown ids revert
  `UnknownChallenge`, like every other entry point.
- `challengeCards(ids)` — a batch, in the order asked,
  duplicates answered as asked. At most `MAX_CARDS` (50) ids;
  more reverts `TooManyCards(requested)`, and an unknown id
  reverts the whole batch rather than silently dropping a card
  the client expects to draw. This is the call after paging an
  id feed: page the feed, batch the page.
- `openChallengeCards(offset, limit)` — the open feed as
  cards, soonest deadline first, with the total open count.
  Same scan, order and open rule as `openChallenges` (open is
  exactly what `submit` accepts, deadline second included):
  the home screen in one call.
- `recentChallengeCards(offset, limit)` — newest first, every
  lifecycle state included: the archive screen in one call.

Paging matches the id feeds: offset past the end and limit 0
page empty, limits clamp to `MAX_PAGE` (100). The card feeds
and id feeds are fuzz-tested to return the same ids in the
same order for every page, so the two surfaces cannot drift.

## What a card carries

`id`, `creator`, `title`, `deadline`, `vectors`,
`gasCapPerVector`, `entryFee`, `prizePool`, `players`,
`submissions`, `leader`, `bestScore`, `state`, `inSeason`,
`seasonId`, `hasHiddenRound`, `tags`.

`leader` and `bestScore` read **the board that counts** —
final scores once a hidden round completes, through the same
`Ranking` code as `leaderboard` — so a disqualified overfitter
never headlines a card, and the card and the board cannot
disagree. Nobody headlines a cancelled or voided card (a
voided challenge crowns nobody), and an empty board reports
the zero address and score 0. Note the public-board
`leader`/`bestScore` in `getChallenge` can differ after a
hidden round completes; the card is the one to render.

## State codes

Derived at read time, never stored:

| Code | State | Meaning |
| ---: | --- | --- |
| 0 | open | Accepting submissions (`block.timestamp <= deadline`) |
| 1 | awaiting finalization | Deadline passed, not settled yet |
| 2 | finalized | Prizes/points settled |
| 3 | cancelled | Creator cancelled before anyone entered |
| 4 | voided | Hidden reveal never came; refunds settled |

Cancelled and voided are terminal labels of their own — a
voided challenge is also finalized, but "voided" is the fact a
client must show, so it wins. The partition matches
`creatorProfile`'s counts.

## Cost shape

Cards are views: the scan, sort and rendering cost falls on
the reader (free via `eth_call`), and no state-changing path
pays it. `MAX_CARDS` bounds the batch because a card carries
title and tags; the feeds page at `MAX_PAGE` like the id
feeds they render. See `script/CardsDemo.s.sol` for the home
screen, a topic batch and the recent feed in one run.

## Season cards

Seasons render the same way. A **season card** is one season
as a list screen draws it:

- `seasonCard(id)` — one card; unknown ids revert
  `UnknownSeason`.
- `seasonCards(ids)` — a batch, in the order asked,
  duplicates answered as asked, at most `MAX_CARDS` (50) ids,
  unknown id reverts the whole batch. This is the call after
  paging a creator's season index (`getCreatorSeasons`), and
  with `seasonCount` it also renders the archive: batch the
  descending ids. (There is deliberately no recent-seasons
  feed — the batch covers it, and the EIP-170 margin is
  better spent elsewhere; see
  [architecture.md](architecture.md).)
- `openSeasonCards(offset, limit)` — seasons that have not
  ended yet, soonest end first (ties by creation order),
  paged, with the total open count: the seasons home screen
  in one call. Open includes the end second itself, matching
  `attachToSeason`.

A season card carries `id`, `creator`, `title`, `endsAt`,
`challenges`, `openChallenges` (attached and still accepting
submissions), `finalizedChallenges`, `players`, `leader`,
`leaderPoints`, `state`. A cancelled challenge detaches from
its season, so it never appears in the counts.

`leader` is the top of the standings order — points, then
wins, then first-score registry order, the same comparison
`seasonStandings` sorts with — found by linear scan, so the
card leader is `seasonStandings(0, 1)` without paying a sort
for one name. Before any challenge finalizes the leader is
the first scorer on zero points, exactly the provisional
leader `seasonChampion` reports; nobody scored means the
zero address.

State codes, derived at read time, never stored:

| Code | State | Meaning |
| ---: | --- | --- |
| 0 | open | Season has not ended (`block.timestamp <= endsAt`) |
| 1 | awaiting settlement | Ended, some attached challenge unfinalized |
| 2 | settled | Ended and every attached challenge finalized |

Settled is exactly `seasonChampion`'s `decided`, so a
settled card's leader is the champion and an open or awaiting
card's is only provisional — clients must not crown anyone
before state 2. A season with no challenges settles the
moment it ends. See `script/SeasonCardsDemo.s.sol` for the
open feed, a creator batch and a season settling in one run.
