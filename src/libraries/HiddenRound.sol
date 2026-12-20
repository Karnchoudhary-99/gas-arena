// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Challenge, Season} from "../ArenaTypes.sol";
import {VectorMeasure} from "./VectorMeasure.sol";

/// @title HiddenRound
/// @notice External (delegatecall) library holding Arena's
///   hidden-vector round: commitment, enable, reveal, status and
///   hidden scoring. Extracted so Arena's runtime fits EIP-170
///   (24,576 bytes) with margin. Delegatecall preserves
///   msg.sender/msg.value, so the creator check and reveal bond
///   behave exactly as in Arena, and events carry Arena's address.
/// @dev Full NatSpec lives on the Arena wrappers, the public API.
///   Errors and events deliberately share signatures (and thus
///   selectors/topics) with Arena's of the same name. Constants
///   mirror Arena's.
library HiddenRound {
    uint256 internal constant MAX_VECTORS = 64;
    uint256 internal constant MAX_INPUT_BYTES = 8192;
    uint256 internal constant MAX_PAGE = 100;
    uint256 internal constant MAX_REVEAL_WINDOW = 30 days;
    uint8 internal constant DQ_CODE_CHANGED = 1;
    uint8 internal constant DQ_VECTOR_FAILED = 2;

    event HiddenRoundEnabled(uint256 indexed challengeId, bytes32 commitment, uint256 revealDeadline, uint256 bond);
    event HiddenVectorsRevealed(uint256 indexed challengeId, uint256 vectors);
    event HiddenScored(uint256 indexed challengeId, address indexed player, uint256 hiddenScore, uint256 finalScore);
    event HiddenDisqualified(uint256 indexed challengeId, address indexed player, uint8 reason, uint256 vector);

    error NoVectors();
    error TooManyVectors();
    error VectorLengthMismatch();
    error InputTooLarge(uint256 vector);
    error ChallengeClosed(uint256 challengeId);
    error ChallengeIsCancelled(uint256 challengeId);
    error NotChallengeCreator(uint256 challengeId);
    error ChallengeHasSubmissions(uint256 challengeId);
    error HiddenAlreadyEnabled(uint256 challengeId);
    error HiddenCommitmentEmpty();
    error HiddenBondRequired();
    error RevealDeadlineInvalid(uint256 challengeId);
    error HiddenNotEnabled(uint256 challengeId);
    error HiddenAlreadyRevealed(uint256 challengeId);
    error RevealTooEarly(uint256 challengeId);
    error RevealWindowClosed(uint256 challengeId);
    error CommitmentMismatch(uint256 challengeId);
    error HiddenNotRevealed(uint256 challengeId);
    error PlayerNotScored(uint256 challengeId, address player);
    error AlreadyHiddenScored(uint256 challengeId, address player);

    /// @dev Entries in the page starting at `offset`: at most
    ///   `limit` (clamped to MAX_PAGE) and never past `total`.
    function _pageSize(uint256 total, uint256 offset, uint256 limit) internal pure returns (uint256) {
        if (offset >= total || limit == 0) return 0;
        if (limit > MAX_PAGE) limit = MAX_PAGE;
        uint256 remaining = total - offset;
        return limit < remaining ? limit : remaining;
    }

    /// @dev The commitment formula, shared by reveal here and
    ///   Arena.hiddenCommitmentFor (inlined there for size).
    function hiddenCommitmentFor(bytes[] memory inputs, bytes32[] memory expectedReturnHashes, bytes32 salt)
        internal
        pure
        returns (bytes32)
    {
        return keccak256(abi.encode(inputs, expectedReturnHashes, salt));
    }

    function enableHiddenRound(
        uint256 challengeId,
        Challenge storage c,
        bytes32 commitment,
        uint256 revealDeadline,
        Season[] storage seasons
    ) external {
        if (msg.sender != c.creator) revert NotChallengeCreator(challengeId);
        if (c.cancelled) revert ChallengeIsCancelled(challengeId);
        if (c.hiddenCommitment != bytes32(0)) revert HiddenAlreadyEnabled(challengeId);
        if (commitment == bytes32(0)) revert HiddenCommitmentEmpty();
        if (msg.value == 0) revert HiddenBondRequired();
        if (c.submissions > 0) revert ChallengeHasSubmissions(challengeId);
        if (block.timestamp > c.deadline) revert ChallengeClosed(challengeId);
        if (revealDeadline <= c.deadline || revealDeadline > c.deadline + MAX_REVEAL_WINDOW) {
            revert RevealDeadlineInvalid(challengeId);
        }
        if (c.inSeason && revealDeadline > seasons[c.seasonId].endsAt) {
            revert RevealDeadlineInvalid(challengeId);
        }
        c.hiddenCommitment = commitment;
        c.revealDeadline = revealDeadline;
        c.hiddenBond = msg.value;
        emit HiddenRoundEnabled(challengeId, commitment, revealDeadline, msg.value);
    }

    function hiddenStatus(Challenge storage c)
        external
        view
        returns (
            bool enabled,
            bytes32 commitment,
            uint256 revealDeadline,
            uint256 bond,
            bool revealed,
            bool voided,
            uint256 hiddenVectors,
            uint256 scoredPlayers,
            uint256 totalPlayers
        )
    {
        enabled = c.hiddenCommitment != bytes32(0);
        commitment = c.hiddenCommitment;
        revealDeadline = c.revealDeadline;
        bond = c.hiddenBond;
        revealed = c.hiddenRevealed;
        voided = c.hiddenVoided;
        hiddenVectors = c.hiddenInputs.length;
        scoredPlayers = c.hiddenScoredCount;
        totalPlayers = c.players.length;
    }

    function revealHiddenVectors(
        uint256 challengeId,
        Challenge storage c,
        bytes[] calldata inputs,
        bytes32[] calldata expectedReturnHashes,
        bytes32 salt
    ) external {
        if (c.cancelled) revert ChallengeIsCancelled(challengeId);
        if (c.hiddenCommitment == bytes32(0)) revert HiddenNotEnabled(challengeId);
        if (c.hiddenRevealed) revert HiddenAlreadyRevealed(challengeId);
        if (block.timestamp <= c.deadline) revert RevealTooEarly(challengeId);
        if (block.timestamp > c.revealDeadline) revert RevealWindowClosed(challengeId);
        if (inputs.length == 0) revert NoVectors();
        if (inputs.length > MAX_VECTORS) revert TooManyVectors();
        if (inputs.length != expectedReturnHashes.length) revert VectorLengthMismatch();
        for (uint256 i = 0; i < inputs.length; ++i) {
            if (inputs[i].length > MAX_INPUT_BYTES) revert InputTooLarge(i);
        }
        if (hiddenCommitmentFor(inputs, expectedReturnHashes, salt) != c.hiddenCommitment) {
            revert CommitmentMismatch(challengeId);
        }
        for (uint256 i = 0; i < inputs.length; ++i) {
            c.hiddenInputs.push(inputs[i]);
            c.hiddenExpectedReturnHashes.push(expectedReturnHashes[i]);
        }
        c.hiddenRevealed = true;
        emit HiddenVectorsRevealed(challengeId, inputs.length);
    }

    function getHiddenVector(uint256 challengeId, Challenge storage c, uint256 vector)
        external
        view
        returns (bytes memory input, bytes32 expectedReturnHash)
    {
        if (!c.hiddenRevealed) revert HiddenNotRevealed(challengeId);
        return (c.hiddenInputs[vector], c.hiddenExpectedReturnHashes[vector]);
    }

    function scoreHidden(
        uint256 challengeId,
        Challenge storage c,
        address player,
        uint256 publicBest,
        address solution,
        bytes32 codeHash,
        mapping(address => uint256) storage hiddenScoreOf,
        mapping(address => uint256) storage finalScoreOf,
        mapping(address => bool) storage disqualified
    ) external returns (bool qualified) {
        if (!c.hiddenRevealed) revert HiddenNotRevealed(challengeId);
        if (publicBest == 0) revert PlayerNotScored(challengeId, player);
        (uint8 outcome, uint256 hiddenScore, uint256 failedVector) = _scoreHidden(c, solution, codeHash);
        if (outcome != 0) {
            disqualified[player] = true;
            emit HiddenDisqualified(challengeId, player, outcome, failedVector);
            return false;
        }
        hiddenScoreOf[player] = hiddenScore;
        uint256 finalScore = publicBest + hiddenScore;
        finalScoreOf[player] = finalScore;
        emit HiddenScored(challengeId, player, hiddenScore, finalScore);
        return true;
    }

    /// @dev The hidden re-score itself, reporting an outcome for
    ///   the caller to record: 0 = qualified, DQ_CODE_CHANGED,
    ///   or DQ_VECTOR_FAILED with the failing vector. Code identity
    ///   is checked first: the pinned codehash must still be the
    ///   code at the best solution's address, or the player is
    ///   disqualified without running a vector. Exactly-once is
    ///   enforced by Arena, which sets the scored flag and count
    ///   before delegating here (a revert here rolls both back).
    function _scoreHidden(Challenge storage c, address solution, bytes32 codeHash)
        internal
        view
        returns (uint8 outcome, uint256 hiddenScore, uint256 failedVector)
    {
        if (solution.codehash != codeHash) {
            return (DQ_CODE_CHANGED, 0, 0);
        }
        bool passed;
        (passed, hiddenScore, failedVector) = _measureHidden(c, solution);
        if (!passed) return (DQ_VECTOR_FAILED, 0, failedVector);
        return (0, hiddenScore, 0);
    }

    /// @dev Run every hidden vector, in its own frame for stack
    ///   depth. On failure `failedVector` names the vector that
    ///   stopped the run and `hiddenScore` is the partial sum.
    function _measureHidden(Challenge storage c, address solution)
        internal
        view
        returns (bool passed, uint256 hiddenScore, uint256 failedVector)
    {
        for (uint256 i = 0; i < c.hiddenInputs.length; ++i) {
            (uint8 status, uint256 used) = VectorMeasure.measureVector(
                solution, c.hiddenInputs[i], c.hiddenExpectedReturnHashes[i], c.gasCapPerVector
            );
            if (status != 0) return (false, hiddenScore, i);
            hiddenScore += used;
        }
        return (true, hiddenScore, 0);
    }
}
