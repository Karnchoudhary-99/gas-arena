// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Challenge, Season, ClaimLock} from "../ArenaTypes.sol";
import {Ranking} from "./Ranking.sol";
import {SeasonStandings} from "./SeasonStandings.sol";

/// @title Settlement
/// @notice External (delegatecall) library holding Arena's prize
///   pool and settlement: contribution recording, sponsor
///   top-ups, prize info, cancellation refunds, finalization
///   (including the hidden-round void), season-points awards
///   and prize claims.
///   Extracted so Arena's runtime fits EIP-170 (24,576 bytes).
///   Delegatecall preserves msg.sender, so creator checks here
///   see the original caller, and events emitted here carry
///   Arena's address.
/// @dev Full NatSpec lives on the Arena wrappers, the public API.
///   Errors and events deliberately share signatures (and thus
///   selectors/topics) with Arena's of the same name.
library Settlement {
    /// @dev Mirrors Arena.MAX_POINTS_RANK.
    uint256 internal constant MAX_POINTS_RANK = 10;
    /// @dev Mirrors Arena.MAX_SPONSORS.
    uint256 internal constant MAX_SPONSORS = 64;

    event ChallengeFinalized(uint256 indexed challengeId, uint256 prizePool, uint256 paidRanks);
    event ChallengeCancelled(uint256 indexed challengeId, uint256 refundedPool, uint256 refundedBond);
    event SeasonPointsAwarded(
        uint256 indexed seasonId, uint256 indexed challengeId, address indexed player, uint256 rank, uint256 points
    );
    event HiddenRoundVoided(uint256 indexed challengeId, uint256 bond, uint256 players);
    event PrizeAdded(uint256 indexed challengeId, address indexed sponsor, uint256 amount, uint256 prizePool);
    event PrizeClaimed(uint256 indexed challengeId, address indexed player, uint256 amount);

    error ChallengeClosed(uint256 challengeId);
    error ChallengeNotEnded(uint256 challengeId);
    error AlreadyFinalized(uint256 challengeId);
    error ChallengeIsCancelled(uint256 challengeId);
    error NotChallengeCreator(uint256 challengeId);
    error ChallengeHasSubmissions(uint256 challengeId);
    error HiddenNotRevealed(uint256 challengeId);
    error HiddenScoringIncomplete(uint256 challengeId, uint256 scored, uint256 players);
    error ZeroPrize();
    error PrizeClosed(uint256 challengeId);
    error TooManySponsors(uint256 challengeId);
    error UnknownChallenge(uint256 challengeId);
    error NothingToClaim(uint256 challengeId);
    error TransferFailed();
    error ReentrantClaim();

    /// @notice Record a pool contribution, registering first-time
    ///   contributors so cancellation can refund them. The cap is
    ///   on distinct contributors, not top-ups: a known sponsor
    ///   may always add more, a new one past MAX_SPONSORS may not
    ///   join (their money would make the cancellation refund
    ///   loop unbounded).
    function recordContribution(
        uint256 challengeId,
        Challenge storage c,
        address contributor,
        uint256 amount,
        mapping(address => uint256) storage contribution
    ) external {
        _recordContribution(challengeId, c, contributor, amount, contribution);
    }

    function _recordContribution(
        uint256 challengeId,
        Challenge storage c,
        address contributor,
        uint256 amount,
        mapping(address => uint256) storage contribution
    ) internal {
        if (contribution[contributor] == 0) {
            if (c.sponsors.length >= MAX_SPONSORS) revert TooManySponsors(challengeId);
            c.sponsors.push(contributor);
        }
        contribution[contributor] += amount;
    }

    /// @notice Sponsor top-up behind Arena.addPrize: anyone may
    ///   add to the pool while the challenge is open; it freezes
    ///   at the deadline so the split finalization computes is
    ///   the split players competed for.
    function addPrize(uint256 challengeId, Challenge storage c, mapping(address => uint256) storage contribution)
        external
    {
        if (msg.value == 0) revert ZeroPrize();
        if (c.cancelled) revert ChallengeIsCancelled(challengeId);
        if (block.timestamp > c.deadline || c.finalized) revert PrizeClosed(challengeId);
        _recordContribution(challengeId, c, msg.sender, msg.value, contribution);
        c.prizePool += msg.value;
        emit PrizeAdded(challengeId, msg.sender, msg.value, c.prizePool);
    }

    function getPrizeInfo(Challenge storage c)
        external
        view
        returns (uint256 entryFee, uint256 prizePool, bool finalized, uint16[] memory sharesBps)
    {
        sharesBps = _effectiveShares(c);
        return (c.entryFee, c.prizePool, c.finalized, sharesBps);
    }

    function _effectiveShares(Challenge storage c) internal view returns (uint16[] memory shares) {
        if (c.prizeSharesBps.length == 0) {
            shares = new uint16[](1);
            shares[0] = 10_000; // == BPS, as a literal to avoid a truncating cast
            return shares;
        }
        shares = new uint16[](c.prizeSharesBps.length);
        for (uint256 i = 0; i < shares.length; ++i) {
            shares[i] = c.prizeSharesBps[i];
        }
    }

    function cancelChallenge(
        uint256 challengeId,
        Challenge storage c,
        mapping(address => uint256) storage claimable,
        mapping(address => uint256) storage contribution,
        Season[] storage seasons
    ) external {
        if (msg.sender != c.creator) {
            revert NotChallengeCreator(challengeId);
        }
        if (c.cancelled) revert ChallengeIsCancelled(challengeId);
        if (block.timestamp > c.deadline) revert ChallengeClosed(challengeId);
        if (c.submissions > 0) revert ChallengeHasSubmissions(challengeId);

        c.cancelled = true;
        for (uint256 i = 0; i < c.sponsors.length; ++i) {
            address contributor = c.sponsors[i];
            claimable[contributor] += contribution[contributor];
        }
        if (c.hiddenBond > 0) claimable[c.creator] += c.hiddenBond;
        if (c.inSeason) {
            uint256[] storage ids = seasons[c.seasonId].challengeIds;
            for (uint256 i = 0; i < ids.length; ++i) {
                if (ids[i] == challengeId) {
                    ids[i] = ids[ids.length - 1];
                    ids.pop();
                    break;
                }
            }
            c.inSeason = false;
        }
        emit ChallengeCancelled(challengeId, c.prizePool, c.hiddenBond);
    }

    function finalize(
        uint256 challengeId,
        Challenge storage c,
        mapping(address => uint256) storage claimable,
        mapping(address => uint256) storage best,
        mapping(address => uint256) storage finalScore,
        mapping(address => bool) storage disqualified,
        mapping(address => uint256) storage seqOf,
        mapping(address => uint256) storage seasonPoints,
        mapping(address => uint256) storage seasonWins
    ) external {
        if (c.cancelled) revert ChallengeIsCancelled(challengeId);
        if (block.timestamp <= c.deadline) revert ChallengeNotEnded(challengeId);
        if (c.finalized) revert AlreadyFinalized(challengeId);
        if (c.hiddenCommitment != bytes32(0) && !c.hiddenRevealed) {
            // The hidden round is part of the rules players entered
            // under: before the reveal deadline finalization waits,
            // after it the challenge voids rather than crowning a
            // public-only winner the creator chose by withholding.
            if (block.timestamp <= c.revealDeadline) revert HiddenNotRevealed(challengeId);
            _voidHiddenRound(challengeId, c, claimable);
            return;
        }
        if (c.hiddenRevealed && c.hiddenScoredCount != c.players.length) {
            revert HiddenScoringIncomplete(challengeId, c.hiddenScoredCount, c.players.length);
        }
        c.finalized = true;
        // Reveal happened and the field is settled: the creator's
        // bond comes back as a claimable balance, win or lose.
        if (c.hiddenBond > 0) claimable[c.creator] += c.hiddenBond;

        (address[] memory ranked,) = Ranking.ranked(c, best, finalScore, disqualified, seqOf);
        _settle(challengeId, c, claimable, ranked, seasonPoints, seasonWins);
    }

    /// @dev Split the pool over the ranked field and award season
    ///   points, in its own frame for stack depth.
    function _settle(
        uint256 challengeId,
        Challenge storage c,
        mapping(address => uint256) storage claimable,
        address[] memory ranked,
        mapping(address => uint256) storage seasonPoints,
        mapping(address => uint256) storage seasonWins
    ) internal {
        uint256 pool = c.prizePool;
        if (ranked.length == 0) {
            if (pool > 0) claimable[c.creator] += pool;
            emit ChallengeFinalized(challengeId, pool, 0);
            return;
        }

        uint16[] memory shares = _effectiveShares(c);
        uint256 paidRanks = ranked.length < shares.length ? ranked.length : shares.length;
        uint256 filledBps = 0;
        for (uint256 i = 0; i < paidRanks; ++i) {
            filledBps += shares[i];
        }
        uint256 assigned = 0;
        for (uint256 i = 0; i < paidRanks; ++i) {
            uint256 amount = (pool * shares[i]) / filledBps;
            claimable[ranked[i]] += amount;
            assigned += amount;
        }
        // Dust from the divisions above: rank 1 takes the remainder
        // so no wei is stranded in the arena.
        if (assigned < pool) claimable[ranked[0]] += pool - assigned;
        if (c.inSeason) _awardSeasonPoints(c.seasonId, challengeId, ranked, seasonPoints, seasonWins);
        emit ChallengeFinalized(challengeId, pool, paidRanks);
    }

    function _voidHiddenRound(uint256 challengeId, Challenge storage c, mapping(address => uint256) storage claimable)
        internal
    {
        c.finalized = true;
        c.hiddenVoided = true;
        uint256 pool = c.prizePool;
        uint256 bond = c.hiddenBond;
        uint256 players = c.players.length;
        if (players == 0) {
            if (pool + bond > 0) claimable[c.creator] += pool + bond;
        } else {
            uint256 bondShare = bond / players;
            for (uint256 i = 0; i < players; ++i) {
                claimable[c.players[i]] += c.entryFee + bondShare;
            }
            claimable[c.players[0]] += bond - bondShare * players;
            uint256 creatorShare = pool - c.entryFee * players;
            if (creatorShare > 0) claimable[c.creator] += creatorShare;
        }
        emit HiddenRoundVoided(challengeId, bond, players);
        emit ChallengeFinalized(challengeId, pool, 0);
    }

    function _awardSeasonPoints(
        uint256 seasonId,
        uint256 challengeId,
        address[] memory ranked,
        mapping(address => uint256) storage seasonPoints,
        mapping(address => uint256) storage seasonWins
    ) internal {
        uint256 scoring = ranked.length < MAX_POINTS_RANK ? ranked.length : MAX_POINTS_RANK;
        for (uint256 i = 0; i < scoring; ++i) {
            uint256 points = SeasonStandings.pointsForRank(i + 1);
            seasonPoints[ranked[i]] += points;
            if (i == 0) seasonWins[ranked[i]] += 1;
            emit SeasonPointsAwarded(seasonId, challengeId, ranked[i], i + 1, points);
        }
    }

    /// @notice Withdraw the caller's claimable balance for a
    ///   challenge. Checks-effects-interactions: the balance is
    ///   zeroed before the transfer and the mutex guards
    ///   reentry, so a claiming contract cannot collect twice.
    ///   A failed transfer reverts the whole call, restoring
    ///   the balance for a later retry. Delegatecall preserves
    ///   msg.sender, so the claimer is Arena's caller and the
    ///   ETH leaves Arena's balance.
    function claim(
        Challenge[] storage challenges,
        uint256 challengeId,
        mapping(uint256 => mapping(address => uint256)) storage claimableOf,
        ClaimLock storage lock
    ) external {
        if (challengeId >= challenges.length) revert UnknownChallenge(challengeId);
        uint256 amount = claimableOf[challengeId][msg.sender];
        if (amount == 0) revert NothingToClaim(challengeId);
        if (lock.locked) revert ReentrantClaim();
        lock.locked = true;
        claimableOf[challengeId][msg.sender] = 0;
        (bool ok,) = msg.sender.call{value: amount}("");
        lock.locked = false;
        if (!ok) revert TransferFailed();
        emit PrizeClaimed(challengeId, msg.sender, amount);
    }

    /// @notice Record a creator's seed pool at challenge
    ///   creation (msg.value, possibly zero) and announce it.
    ///   Delegatecall preserves msg.sender/msg.value, so the
    ///   contributor and amount are Arena's caller's.
    function recordSeed(
        uint256 challengeId,
        Challenge[] storage challenges,
        mapping(uint256 => mapping(address => uint256)) storage contributionOf
    ) external {
        if (msg.value == 0) return;
        _recordContribution(challengeId, challenges[challengeId], msg.sender, msg.value, contributionOf[challengeId]);
        emit PrizeAdded(challengeId, msg.sender, msg.value, msg.value);
    }
}
