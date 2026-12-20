// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Challenge, Submission, PlayerProfile, CreatorProfile} from "../ArenaTypes.sol";
import {Ranking} from "./Ranking.sol";

/// @title Discovery
/// @notice External (delegatecall) library holding Arena's
///   discovery views: player/creator profiles, the recent/open
///   challenge feeds and the per-challenge summary/vector/
///   roster/history reads, extracted so Arena's runtime fits
///   EIP-170
///   (24,576 bytes). Profile ranks read through the same Ranking
///   library as the leaderboard, so a profile can never disagree
///   with the board a client renders.
/// @dev Full NatSpec lives on the Arena wrappers, the public API.
library Discovery {
    /// @dev Mirrors Arena.MAX_PAGE.
    uint256 internal constant MAX_PAGE = 100;

    /// @dev Entries in the page starting at `offset`: at most
    ///   `limit` (clamped to MAX_PAGE) and never past `total`.
    function _pageSize(uint256 total, uint256 offset, uint256 limit) internal pure returns (uint256) {
        if (offset >= total || limit == 0) return 0;
        if (limit > MAX_PAGE) limit = MAX_PAGE;
        uint256 remaining = total - offset;
        return limit < remaining ? limit : remaining;
    }

    function playerProfile(
        address player,
        uint256[] storage entered,
        Challenge[] storage challenges,
        uint256 submissions,
        mapping(uint256 => mapping(address => bool)) storage disqualifiedOf,
        mapping(uint256 => mapping(address => uint256)) storage claimableOf,
        mapping(uint256 => mapping(address => uint256)) storage bestOf,
        mapping(uint256 => mapping(address => uint256)) storage finalScoreOf,
        mapping(uint256 => mapping(address => uint256)) storage bestSeq
    ) external view returns (PlayerProfile memory profile) {
        profile.entered = entered.length;
        profile.submissions = submissions;
        for (uint256 i = 0; i < entered.length; ++i) {
            _profileOne(
                profile, entered[i], player, challenges, disqualifiedOf, claimableOf, bestOf, finalScoreOf, bestSeq
            );
        }
    }

    /// @dev Fold one entered challenge into `profile`, in its own
    ///   frame: the nested-mapping parameters plus the Ranking call
    ///   overflow the stack inline in the loop.
    function _profileOne(
        PlayerProfile memory profile,
        uint256 challengeId,
        address player,
        Challenge[] storage challenges,
        mapping(uint256 => mapping(address => bool)) storage disqualifiedOf,
        mapping(uint256 => mapping(address => uint256)) storage claimableOf,
        mapping(uint256 => mapping(address => uint256)) storage bestOf,
        mapping(uint256 => mapping(address => uint256)) storage finalScoreOf,
        mapping(uint256 => mapping(address => uint256)) storage bestSeq
    ) internal view {
        Challenge storage c = challenges[challengeId];
        if (disqualifiedOf[challengeId][player]) ++profile.disqualifications;
        profile.claimable += claimableOf[challengeId][player];
        uint256 rank = _rank(c, challengeId, player, bestOf, finalScoreOf, disqualifiedOf, bestSeq);
        if (rank == 0) return;
        if (c.finalized) {
            if (!c.hiddenVoided && rank == 1) ++profile.wins;
            if (!c.hiddenVoided && rank <= 3) ++profile.podiums;
        } else if (!c.cancelled && rank == 1) {
            ++profile.leading;
        }
    }

    /// @dev The Ranking call in its own frame, for stack depth.
    function _rank(
        Challenge storage c,
        uint256 challengeId,
        address player,
        mapping(uint256 => mapping(address => uint256)) storage bestOf,
        mapping(uint256 => mapping(address => uint256)) storage finalScoreOf,
        mapping(uint256 => mapping(address => bool)) storage disqualifiedOf,
        mapping(uint256 => mapping(address => uint256)) storage bestSeq
    ) internal view returns (uint256 rank) {
        (rank,,) = Ranking.rankOf(
            c, player, bestOf[challengeId], finalScoreOf[challengeId], disqualifiedOf[challengeId], bestSeq[challengeId]
        );
    }

    function creatorProfile(
        address creator,
        uint256[] storage created,
        uint256 seasons,
        Challenge[] storage challenges,
        mapping(uint256 => mapping(address => uint256)) storage contributionOf,
        mapping(uint256 => mapping(address => uint256)) storage claimableOf
    ) external view returns (CreatorProfile memory profile) {
        profile.challenges = created.length;
        profile.seasons = seasons;
        for (uint256 i = 0; i < created.length; ++i) {
            uint256 challengeId = created[i];
            Challenge storage c = challenges[challengeId];
            profile.totalContributed += contributionOf[challengeId][creator];
            profile.claimable += claimableOf[challengeId][creator];
            if (c.cancelled) {
                ++profile.cancelled;
            } else if (c.finalized) {
                ++profile.finalized;
            } else if (block.timestamp <= c.deadline) {
                ++profile.open;
            } else {
                ++profile.awaitingFinalization;
            }
        }
    }

    function recentChallenges(uint256 total, uint256 offset, uint256 limit)
        external
        pure
        returns (uint256[] memory page)
    {
        uint256 count = _pageSize(total, offset, limit);
        page = new uint256[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = total - 1 - offset - i;
        }
    }

    function openChallenges(Challenge[] storage challenges, uint256 offset, uint256 limit)
        external
        view
        returns (uint256[] memory page, uint256 totalOpen)
    {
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
        page = new uint256[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = open[offset + i];
        }
    }

    /// @notice Challenge summary without the vector arrays.
    function challengeSummary(Challenge storage c)
        external
        view
        returns (
            address creator,
            string memory title,
            uint256 vectors,
            uint256 gasCapPerVector,
            uint256 deadline,
            address leader,
            uint256 bestScore,
            uint256 submissions
        )
    {
        return (
            c.creator, c.title, c.inputs.length, c.gasCapPerVector, c.deadline, c.leader, c.bestScore, c.submissions
        );
    }

    /// @notice One test vector's input and expected return hash.
    function vector(Challenge storage c, uint256 index)
        external
        view
        returns (bytes memory input, bytes32 expectedReturnHash)
    {
        return (c.inputs[index], c.expectedReturnHashes[index]);
    }

    /// @notice Pool contributors in first-contribution order,
    ///   paged; empty past the end, limit clamped.
    function sponsors(Challenge storage c, uint256 offset, uint256 limit)
        external
        view
        returns (address[] memory page)
    {
        return _pageAddresses(c.sponsors, offset, limit);
    }

    /// @notice Players in first-submission order, paged like
    ///   {sponsors}.
    function players(Challenge storage c, uint256 offset, uint256 limit) external view returns (address[] memory page) {
        return _pageAddresses(c.players, offset, limit);
    }

    /// @notice One history entry by index (0 = first submission);
    ///   out-of-bounds index panics, like any array read.
    function submission(Challenge storage c, uint256 index) external view returns (Submission memory) {
        return c.history[index];
    }

    /// @notice Submission history in chronological order, paged
    ///   like {players}.
    function history(Challenge storage c, uint256 offset, uint256 limit)
        external
        view
        returns (Submission[] memory page)
    {
        uint256 count = _pageSize(c.history.length, offset, limit);
        page = new Submission[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = c.history[offset + i];
        }
    }

    function _pageAddresses(address[] storage list, uint256 offset, uint256 limit)
        internal
        view
        returns (address[] memory page)
    {
        uint256 count = _pageSize(list.length, offset, limit);
        page = new address[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = list[offset + i];
        }
    }
}
