# Seasons

A season is a creator's series of challenges with a championship
table across them. One challenge crowns the fastest solution that
week; a season rewards the player who is near the top every week.

## Lifecycle

1. `createSeason(title, endsAt)` opens a season. Titles follow the
   same rules as challenge titles (non-empty, at most 128 bytes);
   `endsAt` must be in the future.
2. `attachToSeason(seasonId, challengeId)` adds a challenge to the
   season, under four rules:
   - **Both must be yours.** The season creator and the challenge
     creator must be the caller — nobody can draft someone else's
     challenge into their series, or wrap their challenge in someone
     else's season.
   - **Before anyone scores.** Once a challenge has a scored
     submission it can no longer be attached: players must know the
     championship stakes before they enter, never after.
   - **Inside the window.** The challenge deadline must be at or
     before the season's `endsAt`, and attachment itself closes when
     the season ends, so the whole series settles inside the season.
   - **One season, forever.** A challenge belongs to at most one
     season, and a season holds at most `MAX_SEASON_CHALLENGES` (64)
     challenges.
3. Players submit as usual. A player's first scored submission in
   any season challenge registers them in the season, in first-score
   order — including players who never reach the points ranks.
4. When a season challenge is finalized (after its deadline, anyone
   may call `finalize`), championship points land in the same call
   that splits its prize pool. Standings therefore never move on
   provisional scores, and the once-only finalization flag is what
   makes double-awarding impossible.

## Points

Fixed table, same for every season challenge — paid or free — so no
creator can inflate their own series:

| Rank | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Points | 25 | 18 | 15 | 12 | 10 | 8 | 6 | 4 | 2 | 1 |

Ranks beyond 10 earn nothing. `pointsForRank(rank)` exposes the
table; rank 0 (never scored) is 0. Ranks are final leaderboard
ranks, so the earliest-best tie-break decides who gets the better
points when scores tie.

## Standings

`seasonStandings(seasonId, offset, limit)` returns players, points
and wins in standings order, paged like the challenge leaderboard
(empty page past the end, limit clamped to `MAX_PAGE`). The order
is total:

1. More points first.
2. More challenge wins (rank-1 finishes) breaks a points tie.
3. Earlier first score in the season breaks a wins tie.

`seasonRankOf(seasonId, player)` gives one player's rank, points,
wins and gap to the leader's points without reading the whole
board; a player who never scored in the season gets rank 0.

## Champion

`seasonChampion(seasonId)` returns the standings leader, their
points, and whether the title is **decided**. Decided requires both
the season window to have ended *and* every attached challenge to
be finalized — an unfinalized challenge can still move the board,
so before that the leader is provisional and clients must not crown
anyone. A decided season nobody scored in has champion
`address(0)`.

## Events

`SeasonCreated`, `ChallengeAttachedToSeason`, and one
`SeasonPointsAwarded(seasonId, challengeId, player, rank, points)`
per scoring finisher at finalization, so indexers can rebuild the
table without reading state.

## Limits

- Points are not tokens and carry no ETH: season prizes, if any,
  are per-challenge prize pools (see [prizes.md](prizes.md)). A
  season-level prize split is deliberately not built yet.
- There is no way to detach a challenge or cancel a season; attach
  is a commitment, which is what makes the stakes trustworthy.
- Standings sorting is an in-memory view sort, like the challenge
  leaderboard: reading is free via `eth_call`, and `submit` /
  `finalize` stay O(1) in the player count.
