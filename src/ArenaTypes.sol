// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

/// @title ArenaTypes
/// @notice Shared storage and view types for {Arena} and its linked
///   libraries. File-level structs let external libraries take
///   `Challenge storage` / `Season storage` parameters (delegatecall
///   against Arena's storage) without circular imports. The ABI is
///   unchanged: these structs encode as the same tuples they did
///   when nested inside Arena.

struct Challenge {
    address creator;
    string title;
    bytes[] inputs;
    bytes32[] expectedReturnHashes;
    uint256 gasCapPerVector;
    uint256 deadline;
    address leader;
    uint256 bestScore;
    uint256 submissions;
    /// @dev Every player who has scored, in first-submission
    ///   order. The leaderboard sorts a copy of this in memory;
    ///   keeping it unsorted makes `submit` O(1) no matter how
    ///   many players a challenge attracts.
    address[] players;
    /// @dev Every scored submission in order; index i is the
    ///   (i+1)-th submission. Failed submissions revert, so they
    ///   never appear here — history only holds real scores.
    Submission[] history;
    /// @notice Wei a player pays on their first scored submission
    ///   (0 = free challenge). Improvements are always free:
    ///   charging per attempt would punish the iteration the
    ///   arena exists to encourage.
    uint256 entryFee;
    /// @notice Wei held for prizes: creator seed + sponsor
    ///   top-ups + entry fees. Internal accounting only — ETH
    ///   forced in via selfdestruct is not counted and cannot be
    ///   paid out.
    uint256 prizePool;
    /// @notice Prize share per rank in basis points, rank 1
    ///   first, summing to {BPS}. Empty means winner-take-all.
    uint16[] prizeSharesBps;
    /// @notice True once the pool has been split into claimable
    ///   balances; finalization happens exactly once.
    bool finalized;
    /// @notice True once the creator cancelled the challenge
    ///   before any submission (see {cancelChallenge}). A
    ///   cancelled challenge never finalizes; its pool and
    ///   hidden bond were refunded to their contributors as
    ///   claimable balances at cancellation time.
    bool cancelled;
    /// @dev Every distinct contributor to the prize pool —
    ///   the creator's seed first when present, then sponsors
    ///   in first-top-up order. Cancellation walks this list
    ///   to refund each contributor exactly what they put in,
    ///   so a creator can never cancel to pocket sponsor money.
    address[] sponsors;
    /// @notice Season this challenge belongs to, meaningful only
    ///   when `inSeason` is true (season ids start at 0, so the
    ///   flag is what separates "season 0" from "no season").
    uint256 seasonId;
    bool inSeason;
    /// @notice Commitment to the hidden vectors, or zero when
    ///   the challenge has no hidden round. Set by
    ///   {enableHiddenRound} before any submission, so the
    ///   hidden vectors are fixed before anyone's solution is
    ///   known — the creator cannot tailor them to the field.
    bytes32 hiddenCommitment;
    /// @notice Last moment the hidden vectors may be revealed:
    ///   after `deadline` (revealing earlier would leak them
    ///   while submissions are open) and at most
    ///   {MAX_REVEAL_WINDOW} past it.
    uint256 revealDeadline;
    /// @notice Creator bond for revealing on time, held apart
    ///   from the prize pool. Returned to the creator when the
    ///   round settles; split among the players if the reveal
    ///   never comes and the challenge voids.
    uint256 hiddenBond;
    bool hiddenRevealed;
    /// @notice True when finalization voided the challenge
    ///   because the hidden vectors were never revealed.
    bool hiddenVoided;
    /// @dev Hidden vectors, stored only at reveal time so the
    ///   whole round is auditable from chain state afterwards.
    bytes[] hiddenInputs;
    bytes32[] hiddenExpectedReturnHashes;
    /// @notice Players whose best solution has been re-scored
    ///   (or disqualified) on the hidden vectors.
    uint256 hiddenScoredCount;
    /// @notice Canonical tag slugs set once by the creator before
    ///   anyone enters (see {Arena-setChallengeTags}); empty means
    ///   untagged. Immutable once set, so the per-tag discovery
    ///   index built from them never needs removal or rewriting.
    string[] tags;
}

/// @notice A season: a creator's series of challenges whose
///   finishers earn championship points, so a player who is
///   consistently near the top outranks a one-challenge winner.
struct Season {
    address creator;
    string title;
    /// @notice Unix time the season ends. Every attached
    ///   challenge must have its deadline at or before this, so
    ///   the whole series settles inside the season window.
    uint256 endsAt;
    /// @dev Attached challenges in attach order.
    uint256[] challengeIds;
    /// @dev Every player who has scored in a season challenge,
    ///   in first-score order. Standings sort a copy in memory;
    ///   the stored order is the final tie-break.
    address[] players;
}

/// @notice One scored submission, kept forever so a challenge's
///   whole story is readable from chain state alone (events are
///   cheaper, but a fresh client should not need an indexer to
///   show who submitted what, when, and whether it mattered).
struct Submission {
    address player;
    address solution;
    /// @notice keccak256 of the solution's bytecode at scoring
    ///   time. Pins the score to exact code: if the address
    ///   later holds different code (upgrade, metamorphic
    ///   redeploy), {verifySubmissionCode} says so instead of
    ///   the history silently describing code that is gone.
    bytes32 codeHash;
    uint256 score;
    uint64 timestamp;
    bool personalBest;
    bool newLeader;
}

/// @notice One player's arena-wide record, aggregated by
///   {playerProfile} from the challenges they entered.
struct PlayerProfile {
    uint256 entered;
    uint256 submissions;
    /// @dev Unsettled challenges where the player currently
    ///   ranks first on the board that counts (final board
    ///   once a hidden round completes).
    uint256 leading;
    /// @dev Finalized, non-voided challenges ranked first.
    uint256 wins;
    /// @dev Finalized, non-voided challenges ranked 1-3
    ///   (wins included).
    uint256 podiums;
    uint256 disqualifications;
    /// @dev Unclaimed wei across entered challenges.
    uint256 claimable;
}

/// @notice One creator's arena-wide record, aggregated by
///   {creatorProfile} from the challenges they created.
struct CreatorProfile {
    uint256 challenges;
    uint256 seasons;
    /// @dev Accepting submissions right now.
    uint256 open;
    /// @dev Deadline passed, not yet finalized or cancelled
    ///   (hidden reveal/scoring may still be pending).
    uint256 awaitingFinalization;
    uint256 finalized;
    uint256 cancelled;
    /// @dev Seed plus any sponsor top-ups the creator made to
    ///   their own challenges (entry fees excluded).
    uint256 totalContributed;
    /// @dev Unclaimed wei on their own challenges: returned
    ///   hidden bonds, cancellation refunds, no-player pools.
    uint256 claimable;
}

/// @notice What Arena.previewSubmission reports: the practice
///   result plus what submit would do with it right now.
struct SubmissionPreview {
    bool passes;
    uint256 score;
    uint8 failure;
    bool submittable;
    uint256 entryFeeDue;
    uint256 wouldRank;
    uint256 gapToLeader;
    bool wouldLead;
    bool personalBest;
}

/// @notice One challenge as a client renders it in a list: every
///   field a home-screen or topic-feed card needs, in one call,
///   instead of stitching getChallenge + getPrizeInfo +
///   playerCount + getChallengeTags + lifecycle flags together
///   per id. `leader`/`bestScore` read the board that counts —
///   final scores once a hidden round completes, so a
///   disqualified overfitter never headlines a card — and are
///   zero when nobody leads (no players yet, cancelled, or
///   voided: a voided challenge crowns nobody). `state` is one
///   of Arena's CARD_* codes: open, awaiting finalization,
///   finalized, cancelled, voided.
struct ChallengeCard {
    uint256 id;
    address creator;
    string title;
    uint256 deadline;
    uint256 vectors;
    uint256 gasCapPerVector;
    uint256 entryFee;
    uint256 prizePool;
    uint256 players;
    uint256 submissions;
    address leader;
    uint256 bestScore;
    uint8 state;
    bool inSeason;
    uint256 seasonId;
    bool hasHiddenRound;
    string[] tags;
}

/// @notice One season as a client renders it in a list: the
///   season-level twin of {ChallengeCard}, so a seasons screen
///   needs no per-field stitching either. `leader` is the top of
///   the standings order (points, then wins, then first-score
///   registry order — the same order {Arena-seasonStandings}
///   returns) and is zero only when nobody has scored in the
///   season yet; before any challenge finalizes the leader is
///   simply the first scorer, on zero points, exactly as
///   {Arena-seasonChampion} reports the provisional leader.
///   `championDecided` mirrors that call's `decided`: the season
///   has ended and every attached challenge has finalized, so
///   the leader can no longer move. `state` is one of Arena's
///   SEASON_CARD_* codes: open, awaiting settlement, settled.
struct SeasonCard {
    uint256 id;
    address creator;
    string title;
    uint256 endsAt;
    uint256 challenges;
    /// @dev Attached challenges still accepting submissions
    ///   (not cancelled/finalized, deadline not passed) — the
    ///   same open rule a challenge card reports.
    uint256 openChallenges;
    /// @dev Attached challenges already settled (finalized,
    ///   voided included: a void settles through finalize).
    uint256 finalizedChallenges;
    uint256 players;
    address leader;
    uint256 leaderPoints;
    uint256 leaderWins;
    bool championDecided;
    uint8 state;
}

/// @notice Reentrancy mutex for Arena.claimPrize, the arena's
///   only outbound transfer. A struct so the Settlement library
///   can take it as a storage parameter (a bare bool cannot be
///   passed by storage reference to an external library).
///   Claimable is also zeroed before paying, so the guard is
///   defence in depth, not the only line.
struct ClaimLock {
    bool locked;
}
