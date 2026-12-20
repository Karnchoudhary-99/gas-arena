// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Challenge, Season} from "../ArenaTypes.sol";

/// @title SeasonStandings
/// @notice External (delegatecall) library holding Arena's season
///   administration (create, attach, player registry), standings
///   ordering, single-player season rank, champion check and the
///   points table, extracted so Arena's runtime fits EIP-170
///   (24,576 bytes). Ordering rules are unchanged: points, then
///   wins, then first-score registry order.
/// @dev Full NatSpec lives on the Arena wrappers, the public API.
library SeasonStandings {
    /// @dev Mirrors Arena.MAX_PAGE.
    uint256 internal constant MAX_PAGE = 100;
    /// @dev Mirrors Arena.MAX_TITLE_BYTES / MAX_SEASON_CHALLENGES.
    uint256 internal constant MAX_TITLE_BYTES = 128;
    uint256 internal constant MAX_SEASON_CHALLENGES = 64;

    // Mirrors of Arena's season events/errors: same signatures, so
    // topics and selectors match (see docs/architecture.md).
    event SeasonCreated(uint256 indexed seasonId, address indexed creator, string title, uint256 endsAt);
    event ChallengeAttachedToSeason(uint256 indexed seasonId, uint256 indexed challengeId);

    error EmptyTitle();
    error TitleTooLong();
    error SeasonEndInPast();
    error SeasonEnded(uint256 seasonId);
    error SeasonFull(uint256 seasonId);
    error NotSeasonCreator(uint256 seasonId);
    error NotChallengeCreator(uint256 challengeId);
    error ChallengeAlreadyInSeason(uint256 challengeId);
    error ChallengeHasSubmissions(uint256 challengeId);
    error DeadlineAfterSeasonEnd(uint256 challengeId);
    error ChallengeIsCancelled(uint256 challengeId);
    error UnknownSeason(uint256 seasonId);
    error UnknownChallenge(uint256 challengeId);

    /// @dev Storage pointer to a season, reverting for unknown
    ///   ids so every entry point reports them the same way.
    function _season(Season[] storage seasons, uint256 seasonId) internal view returns (Season storage s) {
        if (seasonId >= seasons.length) revert UnknownSeason(seasonId);
        s = seasons[seasonId];
    }

    function createSeason(
        Season[] storage seasons,
        mapping(address => uint256[]) storage creatorSeasons,
        address creator,
        string calldata title,
        uint256 endsAt
    ) external returns (uint256 seasonId) {
        uint256 titleBytes = bytes(title).length;
        if (titleBytes == 0) revert EmptyTitle();
        if (titleBytes > MAX_TITLE_BYTES) revert TitleTooLong();
        if (endsAt <= block.timestamp) revert SeasonEndInPast();

        seasonId = seasons.length;
        Season storage s = seasons.push();
        s.creator = creator;
        s.title = title;
        s.endsAt = endsAt;
        creatorSeasons[creator].push(seasonId);
        emit SeasonCreated(seasonId, s.creator, s.title, s.endsAt);
    }

    function attachToSeason(
        Season[] storage seasons,
        Challenge[] storage challenges,
        uint256 seasonId,
        uint256 challengeId
    ) external {
        Season storage s = _season(seasons, seasonId);
        if (challengeId >= challenges.length) revert UnknownChallenge(challengeId);
        Challenge storage c = challenges[challengeId];
        if (msg.sender != s.creator) revert NotSeasonCreator(seasonId);
        if (msg.sender != c.creator) revert NotChallengeCreator(challengeId);
        if (block.timestamp > s.endsAt) revert SeasonEnded(seasonId);
        if (c.cancelled) revert ChallengeIsCancelled(challengeId);
        if (c.inSeason) revert ChallengeAlreadyInSeason(challengeId);
        if (c.submissions > 0) revert ChallengeHasSubmissions(challengeId);
        // A hidden round settles at its reveal deadline, not the
        // submission deadline, so that is what must fit the season.
        uint256 settlesBy = c.hiddenCommitment != bytes32(0) ? c.revealDeadline : c.deadline;
        if (settlesBy > s.endsAt) revert DeadlineAfterSeasonEnd(challengeId);
        if (s.challengeIds.length >= MAX_SEASON_CHALLENGES) revert SeasonFull(seasonId);

        c.inSeason = true;
        c.seasonId = seasonId;
        s.challengeIds.push(challengeId);
        emit ChallengeAttachedToSeason(seasonId, challengeId);
    }

    /// @notice Add a player to a season's registry on their first
    ///   scored submission in any of its challenges. Later scores
    ///   find the index already set and keep the original
    ///   position — registry order is the final standings
    ///   tie-break, so it must never move.
    function registerSeasonPlayer(Season storage s, mapping(address => uint256) storage indexPlusOne, address player)
        external
    {
        if (indexPlusOne[player] != 0) return;
        s.players.push(player);
        indexPlusOne[player] = s.players.length; // 1-based
    }

    /// @dev Entries in the page starting at `offset`: at most
    ///   `limit` (clamped to MAX_PAGE) and never past `total`.
    function _pageSize(uint256 total, uint256 offset, uint256 limit) internal pure returns (uint256) {
        if (offset >= total || limit == 0) return 0;
        if (limit > MAX_PAGE) limit = MAX_PAGE;
        uint256 remaining = total - offset;
        return limit < remaining ? limit : remaining;
    }

    function seasonStandings(
        Season[] storage seasons,
        uint256 seasonId,
        uint256 offset,
        uint256 limit,
        mapping(uint256 => mapping(address => uint256)) storage pointsOf,
        mapping(uint256 => mapping(address => uint256)) storage winsOf
    ) external view returns (address[] memory players, uint256[] memory points, uint256[] memory wins) {
        return _standingsPage(_season(seasons, seasonId), offset, limit, pointsOf[seasonId], winsOf[seasonId]);
    }

    function _standingsPage(
        Season storage s,
        uint256 offset,
        uint256 limit,
        mapping(address => uint256) storage pointsOf,
        mapping(address => uint256) storage winsOf
    ) internal view returns (address[] memory players, uint256[] memory points, uint256[] memory wins) {
        uint256 total = s.players.length;
        uint256 count = _pageSize(total, offset, limit);
        players = new address[](count);
        points = new uint256[](count);
        wins = new uint256[](count);
        if (count == 0) return (players, points, wins);

        (address[] memory ranked, uint256[] memory rankedPoints, uint256[] memory rankedWins) =
            _seasonRanked(s, pointsOf, winsOf);
        for (uint256 i = 0; i < count; ++i) {
            players[i] = ranked[offset + i];
            points[i] = rankedPoints[offset + i];
            wins[i] = rankedWins[offset + i];
        }
    }

    function _seasonRanked(
        Season storage s,
        mapping(address => uint256) storage pointsOf,
        mapping(address => uint256) storage winsOf
    ) internal view returns (address[] memory ranked, uint256[] memory rankedPoints, uint256[] memory rankedWins) {
        uint256 total = s.players.length;
        ranked = new address[](total);
        rankedPoints = new uint256[](total);
        rankedWins = new uint256[](total);
        uint256[] memory rankedIndex = new uint256[](total);
        for (uint256 i = 0; i < total; ++i) {
            address player = s.players[i];
            ranked[i] = player;
            rankedPoints[i] = pointsOf[player];
            rankedWins[i] = winsOf[player];
            rankedIndex[i] = i;
        }
        for (uint256 i = 1; i < total; ++i) {
            address player = ranked[i];
            uint256 points = rankedPoints[i];
            uint256 wins = rankedWins[i];
            uint256 index = rankedIndex[i];
            uint256 j = i;
            while (
                j > 0
                    && _seasonRanksBefore(
                        points, wins, index, rankedPoints[j - 1], rankedWins[j - 1], rankedIndex[j - 1]
                    )
            ) {
                ranked[j] = ranked[j - 1];
                rankedPoints[j] = rankedPoints[j - 1];
                rankedWins[j] = rankedWins[j - 1];
                rankedIndex[j] = rankedIndex[j - 1];
                --j;
            }
            ranked[j] = player;
            rankedPoints[j] = points;
            rankedWins[j] = wins;
            rankedIndex[j] = index;
        }
    }

    function _seasonRanksBefore(
        uint256 pointsA,
        uint256 winsA,
        uint256 indexA,
        uint256 pointsB,
        uint256 winsB,
        uint256 indexB
    ) internal pure returns (bool) {
        if (pointsA != pointsB) return pointsA > pointsB;
        if (winsA != winsB) return winsA > winsB;
        return indexA < indexB;
    }

    function seasonRankOf(
        Season[] storage seasons,
        uint256 seasonId,
        address player,
        mapping(uint256 => mapping(address => uint256)) storage pointsOf,
        mapping(uint256 => mapping(address => uint256)) storage winsOf,
        mapping(uint256 => mapping(address => uint256)) storage playerIndex
    ) external view returns (uint256 rank, uint256 points, uint256 wins, uint256 gapToLeader) {
        return _rankOf(_season(seasons, seasonId), player, pointsOf[seasonId], winsOf[seasonId], playerIndex[seasonId]);
    }

    function _rankOf(
        Season storage s,
        address player,
        mapping(address => uint256) storage pointsOf,
        mapping(address => uint256) storage winsOf,
        mapping(address => uint256) storage playerIndex
    ) internal view returns (uint256 rank, uint256 points, uint256 wins, uint256 gapToLeader) {
        uint256 indexPlusOne = playerIndex[player];
        if (indexPlusOne == 0) return (0, 0, 0, 0);
        points = pointsOf[player];
        wins = winsOf[player];
        uint256 leaderPoints;
        (rank, leaderPoints) = _seasonRankAndLeader(s, points, wins, indexPlusOne - 1, pointsOf, winsOf);
        gapToLeader = leaderPoints - points;
    }

    function _seasonRankAndLeader(
        Season storage s,
        uint256 points,
        uint256 wins,
        uint256 index,
        mapping(address => uint256) storage pointsOf,
        mapping(address => uint256) storage winsOf
    ) internal view returns (uint256 rank, uint256 leaderPoints) {
        rank = 1;
        leaderPoints = points;
        for (uint256 i = 0; i < s.players.length; ++i) {
            if (i == index) continue;
            address other = s.players[i];
            uint256 otherPoints = pointsOf[other];
            if (otherPoints > leaderPoints) leaderPoints = otherPoints;
            if (_seasonRanksBefore(otherPoints, winsOf[other], i, points, wins, index)) {
                ++rank;
            }
        }
    }

    function seasonChampion(
        Season[] storage seasons,
        uint256 seasonId,
        Challenge[] storage challenges,
        mapping(uint256 => mapping(address => uint256)) storage pointsOf,
        mapping(uint256 => mapping(address => uint256)) storage winsOf
    ) external view returns (address champion, uint256 points, bool decided) {
        return _champion(_season(seasons, seasonId), challenges, pointsOf[seasonId], winsOf[seasonId]);
    }

    function _champion(
        Season storage s,
        Challenge[] storage challenges,
        mapping(address => uint256) storage pointsOf,
        mapping(address => uint256) storage winsOf
    ) internal view returns (address champion, uint256 points, bool decided) {
        decided = block.timestamp > s.endsAt;
        for (uint256 i = 0; decided && i < s.challengeIds.length; ++i) {
            if (!challenges[s.challengeIds[i]].finalized) decided = false;
        }
        if (s.players.length == 0) return (address(0), 0, decided);
        (address[] memory ranked, uint256[] memory rankedPoints,) = _seasonRanked(s, pointsOf, winsOf);
        return (ranked[0], rankedPoints[0], decided);
    }

    function pointsForRank(uint256 rank) public pure returns (uint256) {
        if (rank == 1) return 25;
        if (rank == 2) return 18;
        if (rank == 3) return 15;
        if (rank == 4) return 12;
        if (rank == 5) return 10;
        if (rank == 6) return 8;
        if (rank == 7) return 6;
        if (rank == 8) return 4;
        if (rank == 9) return 2;
        if (rank == 10) return 1;
        return 0;
    }

    /// @notice Season summary: creator, title, end time, and how
    ///   many challenges and players it holds so far.
    function seasonSummary(Season[] storage seasons, uint256 seasonId)
        external
        view
        returns (address creator, string memory title, uint256 endsAt, uint256 challenges, uint256 players)
    {
        Season storage s = _season(seasons, seasonId);
        return (s.creator, s.title, s.endsAt, s.challengeIds.length, s.players.length);
    }

    /// @notice How many distinct players have scored in a season.
    function seasonPlayerCount(Season[] storage seasons, uint256 seasonId) external view returns (uint256) {
        return _season(seasons, seasonId).players.length;
    }

    /// @notice Season players in first-score order, paged;
    ///   empty past the end, limit clamped.
    function seasonPlayers(Season[] storage seasons, uint256 seasonId, uint256 offset, uint256 limit)
        external
        view
        returns (address[] memory page)
    {
        Season storage s = _season(seasons, seasonId);
        uint256 count = _pageSize(s.players.length, offset, limit);
        page = new address[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = s.players[offset + i];
        }
    }

    /// @notice A season's challenges in attach order, paged like
    ///   {seasonPlayers}.
    function seasonChallenges(Season[] storage seasons, uint256 seasonId, uint256 offset, uint256 limit)
        external
        view
        returns (uint256[] memory page)
    {
        Season storage s = _season(seasons, seasonId);
        uint256 count = _pageSize(s.challengeIds.length, offset, limit);
        page = new uint256[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = s.challengeIds[offset + i];
        }
    }
}
