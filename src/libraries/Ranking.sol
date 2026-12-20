// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Challenge} from "../ArenaTypes.sol";

/// @title Ranking
/// @notice External (delegatecall) library holding Arena's
///   leaderboard ordering: the board view, the ranked list prize
///   finalization pays, and single-player rank. One implementation
///   shared by all three, exactly as when it lived in Arena, so
///   the board a client renders is the order prizes settle in.
///   Extracted so Arena's runtime fits EIP-170 (24,576 bytes).
/// @dev Full NatSpec lives on the Arena wrappers, the public API.
library Ranking {
    /// @dev Mirrors Arena.MAX_PAGE.
    uint256 internal constant MAX_PAGE = 100;

    /// @dev True when a hidden round has fully settled the field:
    ///   revealed, and every player hidden-scored. Only then does
    ///   the board switch from public to final scores.
    function _hiddenComplete(Challenge storage c) internal view returns (bool) {
        return c.hiddenRevealed && c.hiddenScoredCount == c.players.length;
    }

    /// @dev Strict ranking order: lower score first, earlier best
    ///   breaks a tie. Sequence numbers are unique per challenge,
    ///   so the order is total.
    function _ranksBefore(uint256 scoreA, uint256 seqA, uint256 scoreB, uint256 seqB) internal pure returns (bool) {
        return scoreA < scoreB || (scoreA == scoreB && seqA < seqB);
    }

    /// @dev Entries in the page starting at `offset`: at most
    ///   `limit` (clamped to MAX_PAGE) and never past `total`.
    function _pageSize(uint256 total, uint256 offset, uint256 limit) internal pure returns (uint256) {
        if (offset >= total || limit == 0) return 0;
        if (limit > MAX_PAGE) limit = MAX_PAGE;
        uint256 remaining = total - offset;
        return limit < remaining ? limit : remaining;
    }

    function leaderboard(
        Challenge storage c,
        uint256 offset,
        uint256 limit,
        mapping(address => uint256) storage best,
        mapping(address => uint256) storage finalScore,
        mapping(address => bool) storage disqualified,
        mapping(address => uint256) storage seqOf
    ) external view returns (address[] memory players, uint256[] memory scores) {
        (address[] memory rankedPlayers, uint256[] memory rankedScores) =
            _ranked(c, best, finalScore, disqualified, seqOf);
        uint256 count = _pageSize(rankedPlayers.length, offset, limit);
        players = new address[](count);
        scores = new uint256[](count);
        if (count == 0) return (players, scores);

        for (uint256 i = 0; i < count; ++i) {
            players[i] = rankedPlayers[offset + i];
            scores[i] = rankedScores[offset + i];
        }
    }

    function ranked(
        Challenge storage c,
        mapping(address => uint256) storage best,
        mapping(address => uint256) storage finalScore,
        mapping(address => bool) storage disqualified,
        mapping(address => uint256) storage seqOf
    ) external view returns (address[] memory ranked, uint256[] memory rankedScores) {
        return _ranked(c, best, finalScore, disqualified, seqOf);
    }

    function _ranked(
        Challenge storage c,
        mapping(address => uint256) storage best,
        mapping(address => uint256) storage finalScore,
        mapping(address => bool) storage disqualified,
        mapping(address => uint256) storage seqOf
    ) internal view returns (address[] memory ranked, uint256[] memory rankedScores) {
        bool finalBoard = _hiddenComplete(c);
        uint256 total = 0;
        for (uint256 i = 0; i < c.players.length; ++i) {
            if (finalBoard && disqualified[c.players[i]]) continue;
            ++total;
        }
        ranked = new address[](total);
        rankedScores = new uint256[](total);
        uint256[] memory rankedSeqs = new uint256[](total);
        uint256 filled = 0;
        for (uint256 i = 0; i < c.players.length; ++i) {
            address player = c.players[i];
            if (finalBoard && disqualified[player]) continue;
            ranked[filled] = player;
            rankedScores[filled] = finalBoard ? finalScore[player] : best[player];
            rankedSeqs[filled] = seqOf[player];
            ++filled;
        }
        for (uint256 i = 1; i < total; ++i) {
            address player = ranked[i];
            uint256 score = rankedScores[i];
            uint256 seq = rankedSeqs[i];
            uint256 j = i;
            while (j > 0 && _ranksBefore(score, seq, rankedScores[j - 1], rankedSeqs[j - 1])) {
                ranked[j] = ranked[j - 1];
                rankedScores[j] = rankedScores[j - 1];
                rankedSeqs[j] = rankedSeqs[j - 1];
                --j;
            }
            ranked[j] = player;
            rankedScores[j] = score;
            rankedSeqs[j] = seq;
        }
    }

    function rankOf(
        Challenge storage c,
        address player,
        mapping(address => uint256) storage best,
        mapping(address => uint256) storage finalScore,
        mapping(address => bool) storage disqualified,
        mapping(address => uint256) storage seqOf
    ) external view returns (uint256 rank, uint256 score, uint256 gapToLeader) {
        return _rankOf(c, player, best, finalScore, disqualified, seqOf);
    }

    function _rankOf(
        Challenge storage c,
        address player,
        mapping(address => uint256) storage best,
        mapping(address => uint256) storage finalScore,
        mapping(address => bool) storage disqualified,
        mapping(address => uint256) storage seqOf
    ) internal view returns (uint256 rank, uint256 score, uint256 gapToLeader) {
        bool finalBoard = _hiddenComplete(c);
        score = finalBoard ? finalScore[player] : best[player];
        if (score == 0) return (0, 0, 0);
        uint256 seq = seqOf[player];
        uint256 leaderScore = score;
        rank = 1;
        for (uint256 i = 0; i < c.players.length; ++i) {
            address other = c.players[i];
            if (other == player) continue;
            if (finalBoard && disqualified[other]) continue;
            uint256 otherScore = finalBoard ? finalScore[other] : best[other];
            if (otherScore < leaderScore) leaderScore = otherScore;
            if (_ranksBefore(otherScore, seqOf[other], score, seq)) {
                ++rank;
            }
        }
        gapToLeader = score - leaderScore;
    }
}
