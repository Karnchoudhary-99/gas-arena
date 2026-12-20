// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Challenge, ChallengeCard, Season, SeasonCard} from "../ArenaTypes.sol";
import {Ranking} from "./Ranking.sol";

/// @title Cards
/// @notice External (delegatecall) library holding Arena's card
///   views: one challenge or season, a batch by id, and the
///   open/recent feeds rendered as cards, extracted so Arena's
///   runtime fits EIP-170 (24,576 bytes). The id feeds
///   (openChallenges, recentChallenges, challengesByTag) stay
///   the paging primitives; cards are what a client actually
///   draws, and without them every list screen costs one
///   eth_call per field per entry. A challenge card's leader
///   reads through the same Ranking library as the leaderboard,
///   so it can never headline a player the board has
///   disqualified; a season card's leader is the top of the
///   standings order, found by the same comparison
///   SeasonStandings sorts with.
/// @dev Full NatSpec lives on the Arena wrappers, the public API.
///   The error mirrors Arena's signature, so the selector matches
///   and callers cannot tell which side of the split reverted.
library Cards {
    /// @dev Mirrors Arena.MAX_PAGE / MAX_CARDS and the CARD_*
    ///   state codes.
    uint256 internal constant MAX_PAGE = 100;
    uint256 internal constant MAX_CARDS = 50;
    uint8 internal constant CARD_OPEN = 0;
    uint8 internal constant CARD_AWAITING_FINALIZATION = 1;
    uint8 internal constant CARD_FINALIZED = 2;
    uint8 internal constant CARD_CANCELLED = 3;
    uint8 internal constant CARD_VOIDED = 4;
    /// @dev Mirrors Arena's SEASON_CARD_* state codes.
    uint8 internal constant SEASON_CARD_OPEN = 0;
    uint8 internal constant SEASON_CARD_AWAITING_SETTLEMENT = 1;
    uint8 internal constant SEASON_CARD_SETTLED = 2;

    error UnknownChallenge(uint256 challengeId);
    error UnknownSeason(uint256 seasonId);
    error TooManyCards(uint256 requested);

    /// @notice One challenge as a card; unknown ids revert
    ///   UnknownChallenge, like every other entry point.
    function card(
        Challenge[] storage challenges,
        uint256 challengeId,
        mapping(uint256 => mapping(address => uint256)) storage bestOf,
        mapping(uint256 => mapping(address => uint256)) storage finalScoreOf,
        mapping(uint256 => mapping(address => bool)) storage disqualifiedOf,
        mapping(uint256 => mapping(address => uint256)) storage bestSeq
    ) external view returns (ChallengeCard memory) {
        return _card(challenges, challengeId, bestOf, finalScoreOf, disqualifiedOf, bestSeq);
    }

    /// @notice Cards for `ids`, in the order asked — the batch a
    ///   client makes after paging an id feed. Duplicate ids are
    ///   answered as asked (the caller owns its list); an unknown
    ///   id reverts the whole batch rather than silently
    ///   dropping a card the client expects to draw, and more
    ///   than MAX_CARDS ids revert so one call's cost stays
    ///   predictable.
    function cards(
        Challenge[] storage challenges,
        uint256[] calldata ids,
        mapping(uint256 => mapping(address => uint256)) storage bestOf,
        mapping(uint256 => mapping(address => uint256)) storage finalScoreOf,
        mapping(uint256 => mapping(address => bool)) storage disqualifiedOf,
        mapping(uint256 => mapping(address => uint256)) storage bestSeq
    ) external view returns (ChallengeCard[] memory result) {
        if (ids.length > MAX_CARDS) revert TooManyCards(ids.length);
        result = new ChallengeCard[](ids.length);
        for (uint256 i = 0; i < ids.length; ++i) {
            result[i] = _card(challenges, ids[i], bestOf, finalScoreOf, disqualifiedOf, bestSeq);
        }
    }

    /// @notice The open feed as cards: accepting submissions,
    ///   soonest deadline first (ties by creation order), paged,
    ///   with the total open count. Same scan, sort and open rule
    ///   as Discovery.openChallenges — open means exactly what
    ///   Arena.submit accepts — with each page entry rendered as
    ///   a card, so the home screen is one call.
    function openCards(
        Challenge[] storage challenges,
        uint256 offset,
        uint256 limit,
        mapping(uint256 => mapping(address => uint256)) storage bestOf,
        mapping(uint256 => mapping(address => uint256)) storage finalScoreOf,
        mapping(uint256 => mapping(address => bool)) storage disqualifiedOf,
        mapping(uint256 => mapping(address => uint256)) storage bestSeq
    ) external view returns (ChallengeCard[] memory page, uint256 totalOpen) {
        uint256[] memory open = new uint256[](challenges.length);
        for (uint256 i = 0; i < challenges.length; ++i) {
            Challenge storage c = challenges[i];
            if (!c.cancelled && !c.finalized && block.timestamp <= c.deadline) {
                open[totalOpen] = i;
                ++totalOpen;
            }
        }
        for (uint256 i = 1; i < totalOpen; ++i) {
            uint256 id = open[i];
            uint256 deadline = challenges[id].deadline;
            uint256 j = i;
            while (j > 0 && challenges[open[j - 1]].deadline > deadline) {
                open[j] = open[j - 1];
                --j;
            }
            open[j] = id;
        }
        uint256 count = _pageSize(totalOpen, offset, limit);
        page = new ChallengeCard[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = _card(challenges, open[offset + i], bestOf, finalScoreOf, disqualifiedOf, bestSeq);
        }
    }

    /// @notice The recent feed as cards: newest challenge first,
    ///   paged like Discovery.recentChallenges, every lifecycle
    ///   state included — the archive screen, one call.
    function recentCards(
        Challenge[] storage challenges,
        uint256 offset,
        uint256 limit,
        mapping(uint256 => mapping(address => uint256)) storage bestOf,
        mapping(uint256 => mapping(address => uint256)) storage finalScoreOf,
        mapping(uint256 => mapping(address => bool)) storage disqualifiedOf,
        mapping(uint256 => mapping(address => uint256)) storage bestSeq
    ) external view returns (ChallengeCard[] memory page) {
        uint256 total = challenges.length;
        uint256 count = _pageSize(total, offset, limit);
        page = new ChallengeCard[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = _card(challenges, total - 1 - offset - i, bestOf, finalScoreOf, disqualifiedOf, bestSeq);
        }
    }

    /// @notice One season as a card; unknown ids revert
    ///   UnknownSeason, like every other entry point.
    function seasonCard(
        Season[] storage seasons,
        Challenge[] storage challenges,
        uint256 seasonId,
        mapping(uint256 => mapping(address => uint256)) storage pointsOf,
        mapping(uint256 => mapping(address => uint256)) storage winsOf
    ) external view returns (SeasonCard memory) {
        return _seasonCard(seasons, challenges, seasonId, pointsOf, winsOf);
    }

    /// @notice Season cards for `ids`, in the order asked — the
    ///   batch a client makes after paging a creator's season
    ///   index. Same contract as {cards}: duplicates answered as
    ///   asked, an unknown id reverts the whole batch, more than
    ///   MAX_CARDS ids revert TooManyCards.
    function seasonCards(
        Season[] storage seasons,
        Challenge[] storage challenges,
        uint256[] calldata ids,
        mapping(uint256 => mapping(address => uint256)) storage pointsOf,
        mapping(uint256 => mapping(address => uint256)) storage winsOf
    ) external view returns (SeasonCard[] memory result) {
        if (ids.length > MAX_CARDS) revert TooManyCards(ids.length);
        result = new SeasonCard[](ids.length);
        for (uint256 i = 0; i < ids.length; ++i) {
            result[i] = _seasonCard(seasons, challenges, ids[i], pointsOf, winsOf);
        }
    }

    /// @notice The open-seasons feed as cards: seasons that have
    ///   not ended yet (attachToSeason still accepts challenges,
    ///   end second included), soonest end first (ties by
    ///   creation order), paged, with the total open count.
    function openSeasonCards(
        Season[] storage seasons,
        Challenge[] storage challenges,
        uint256 offset,
        uint256 limit,
        mapping(uint256 => mapping(address => uint256)) storage pointsOf,
        mapping(uint256 => mapping(address => uint256)) storage winsOf
    ) external view returns (SeasonCard[] memory page, uint256 totalOpen) {
        uint256[] memory open = new uint256[](seasons.length);
        for (uint256 i = 0; i < seasons.length; ++i) {
            if (block.timestamp <= seasons[i].endsAt) {
                open[totalOpen] = i;
                ++totalOpen;
            }
        }
        for (uint256 i = 1; i < totalOpen; ++i) {
            uint256 id = open[i];
            uint256 endsAt = seasons[id].endsAt;
            uint256 j = i;
            while (j > 0 && seasons[open[j - 1]].endsAt > endsAt) {
                open[j] = open[j - 1];
                --j;
            }
            open[j] = id;
        }
        uint256 count = _pageSize(totalOpen, offset, limit);
        page = new SeasonCard[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = _seasonCard(seasons, challenges, open[offset + i], pointsOf, winsOf);
        }
    }

    /// @notice The recent-seasons feed as cards: newest season
    ///   first, paged, every lifecycle state included — the
    ///   seasons archive screen, one call.
    function recentSeasonCards(
        Season[] storage seasons,
        Challenge[] storage challenges,
        uint256 offset,
        uint256 limit,
        mapping(uint256 => mapping(address => uint256)) storage pointsOf,
        mapping(uint256 => mapping(address => uint256)) storage winsOf
    ) external view returns (SeasonCard[] memory page) {
        uint256 total = seasons.length;
        uint256 count = _pageSize(total, offset, limit);
        page = new SeasonCard[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = _seasonCard(seasons, challenges, total - 1 - offset - i, pointsOf, winsOf);
        }
    }

    /// @dev Render one season. State is derived, never stored:
    ///   open while the season has not ended, then awaiting
    ///   settlement until every attached challenge has
    ///   finalized, then settled — the same condition
    ///   seasonChampion calls decided, so a settled card's
    ///   leader is the champion and an open card's is only
    ///   provisional. A season with no challenges settles the
    ///   moment it ends (nothing can move its board).
    function _seasonCard(
        Season[] storage seasons,
        Challenge[] storage challenges,
        uint256 seasonId,
        mapping(uint256 => mapping(address => uint256)) storage pointsOf,
        mapping(uint256 => mapping(address => uint256)) storage winsOf
    ) internal view returns (SeasonCard memory card) {
        if (seasonId >= seasons.length) revert UnknownSeason(seasonId);
        Season storage s = seasons[seasonId];
        card.id = seasonId;
        card.creator = s.creator;
        card.title = s.title;
        card.endsAt = s.endsAt;
        card.challenges = s.challengeIds.length;
        card.players = s.players.length;
        for (uint256 i = 0; i < s.challengeIds.length; ++i) {
            Challenge storage c = challenges[s.challengeIds[i]];
            if (c.finalized) {
                ++card.finalizedChallenges;
            } else if (!c.cancelled && block.timestamp <= c.deadline) {
                ++card.openChallenges;
            }
        }
        card.championDecided = block.timestamp > s.endsAt && card.finalizedChallenges == card.challenges;
        if (block.timestamp <= s.endsAt) {
            card.state = SEASON_CARD_OPEN;
        } else if (card.championDecided) {
            card.state = SEASON_CARD_SETTLED;
        } else {
            card.state = SEASON_CARD_AWAITING_SETTLEMENT;
        }
        // Top of the standings order by linear scan: points,
        // then wins, then first-score registry order — the
        // comparison SeasonStandings sorts with, so the card
        // leader is seasonStandings(0, 1) without paying a sort
        // for one name. Strict improvement only, so the
        // earliest-registered player keeps a full tie.
        mapping(address => uint256) storage points = pointsOf[seasonId];
        mapping(address => uint256) storage wins = winsOf[seasonId];
        for (uint256 i = 0; i < s.players.length; ++i) {
            address player = s.players[i];
            uint256 playerPoints = points[player];
            uint256 playerWins = wins[player];
            if (
                card.leader == address(0) || playerPoints > card.leaderPoints
                    || (playerPoints == card.leaderPoints && playerWins > card.leaderWins)
            ) {
                card.leader = player;
                card.leaderPoints = playerPoints;
                card.leaderWins = playerWins;
            }
        }
    }

    /// @dev Render one challenge. State is derived, never stored:
    ///   cancelled and voided are terminal labels of their own
    ///   (a voided challenge is also finalized, but "voided" is
    ///   the fact a client must show), finalized next, then open
    ///   versus awaiting-finalization by the deadline — the same
    ///   partition creatorProfile counts.
    function _card(
        Challenge[] storage challenges,
        uint256 challengeId,
        mapping(uint256 => mapping(address => uint256)) storage bestOf,
        mapping(uint256 => mapping(address => uint256)) storage finalScoreOf,
        mapping(uint256 => mapping(address => bool)) storage disqualifiedOf,
        mapping(uint256 => mapping(address => uint256)) storage bestSeq
    ) internal view returns (ChallengeCard memory card) {
        if (challengeId >= challenges.length) revert UnknownChallenge(challengeId);
        Challenge storage c = challenges[challengeId];
        card.id = challengeId;
        card.creator = c.creator;
        card.title = c.title;
        card.deadline = c.deadline;
        card.vectors = c.inputs.length;
        card.gasCapPerVector = c.gasCapPerVector;
        card.entryFee = c.entryFee;
        card.prizePool = c.prizePool;
        card.players = c.players.length;
        card.submissions = c.submissions;
        card.inSeason = c.inSeason;
        card.seasonId = c.seasonId;
        card.hasHiddenRound = c.hiddenCommitment != bytes32(0);
        card.tags = c.tags;
        if (c.cancelled) {
            card.state = CARD_CANCELLED;
        } else if (c.hiddenVoided) {
            card.state = CARD_VOIDED;
        } else if (c.finalized) {
            card.state = CARD_FINALIZED;
        } else if (block.timestamp <= c.deadline) {
            card.state = CARD_OPEN;
        } else {
            card.state = CARD_AWAITING_FINALIZATION;
        }
        // Nobody headlines a cancelled or voided card, and an
        // empty board has no leader to name. Otherwise the top
        // of the board that counts — final scores once a hidden
        // round completes — read through Ranking so the card
        // and the leaderboard can never disagree.
        if (card.state != CARD_CANCELLED && card.state != CARD_VOIDED && c.players.length > 0) {
            (card.leader, card.bestScore) = _leader(
                c, bestOf[challengeId], finalScoreOf[challengeId], disqualifiedOf[challengeId], bestSeq[challengeId]
            );
        }
    }

    /// @dev Top of the board that counts, in its own frame: the
    ///   nested-mapping parameters plus the Ranking call overflow
    ///   the stack inline in {_card}. Zero address and score when
    ///   the board is empty — every player disqualified by a
    ///   completed hidden round.
    function _leader(
        Challenge storage c,
        mapping(address => uint256) storage best,
        mapping(address => uint256) storage finalScore,
        mapping(address => bool) storage disqualified,
        mapping(address => uint256) storage seqOf
    ) internal view returns (address leader, uint256 bestScore) {
        (address[] memory top, uint256[] memory scores) =
            Ranking.leaderboard(c, 0, 1, best, finalScore, disqualified, seqOf);
        if (top.length > 0) {
            leader = top[0];
            bestScore = scores[0];
        }
    }

    /// @dev Entries in the page starting at `offset`: at most
    ///   `limit` (clamped to MAX_PAGE) and never past `total`.
    function _pageSize(uint256 total, uint256 offset, uint256 limit) internal pure returns (uint256) {
        if (offset >= total || limit == 0) return 0;
        if (limit > MAX_PAGE) limit = MAX_PAGE;
        uint256 remaining = total - offset;
        return limit < remaining ? limit : remaining;
    }
}
