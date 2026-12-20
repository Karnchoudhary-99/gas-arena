// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Challenge, SubmissionPreview} from "../ArenaTypes.sol";
import {BytecodeGate} from "./BytecodeGate.sol";
import {VectorMeasure} from "./VectorMeasure.sol";

/// @title Practice
/// @notice External (delegatecall) library holding Arena's practice
///   dry-run views (practiceScore, practiceBreakdown,
///   previewSubmission), extracted so Arena's runtime fits EIP-170
///   (24,576 bytes). Measurement goes through the same BytecodeGate
///   and VectorMeasure libraries submit uses, so a practice score
///   is the score submit would record.
/// @dev Full NatSpec lives on the Arena wrappers, the public API.
///   The PRACTICE_* constants mirror Arena's.
library Practice {
    uint8 internal constant PRACTICE_OK = 0;
    uint8 internal constant PRACTICE_VECTOR_FAILED = 5;

    /// @dev Strict ranking order, mirroring Arena's board order:
    ///   lower score first, earlier best breaks a tie.
    function _ranksBefore(uint256 scoreA, uint256 seqA, uint256 scoreB, uint256 seqB) internal pure returns (bool) {
        return scoreA < scoreB || (scoreA == scoreB && seqA < seqB);
    }

    function practiceScore(Challenge storage c, address solution)
        external
        view
        returns (bool passes, uint256 score, uint256 failedVector, uint8 failure)
    {
        return _practiceScore(c, solution);
    }

    function _practiceScore(Challenge storage c, address solution)
        internal
        view
        returns (bool passes, uint256 score, uint256 failedVector, uint8 failure)
    {
        failure = BytecodeGate.practiceGate(solution);
        if (failure != PRACTICE_OK) return (false, 0, type(uint256).max, failure);
        uint256 vectors = c.inputs.length;
        for (uint256 i = 0; i < vectors; ++i) {
            (uint8 status, uint256 used) =
                VectorMeasure.measureVector(solution, c.inputs[i], c.expectedReturnHashes[i], c.gasCapPerVector);
            score += used;
            if (status != 0) {
                // measureVector: 1 failed, 2 wrong, 3 too large.
                return (false, score, i, PRACTICE_VECTOR_FAILED + status - 1);
            }
        }
        return (true, score, type(uint256).max, PRACTICE_OK);
    }

    function practiceBreakdown(Challenge storage c, address solution)
        external
        view
        returns (uint8 failure, uint8[] memory vectorFailures, uint256[] memory gasUsed)
    {
        failure = BytecodeGate.practiceGate(solution);
        if (failure != PRACTICE_OK) {
            return (failure, new uint8[](0), new uint256[](0));
        }
        uint256 vectors = c.inputs.length;
        vectorFailures = new uint8[](vectors);
        gasUsed = new uint256[](vectors);
        failure = PRACTICE_OK;
        for (uint256 i = 0; i < vectors; ++i) {
            (uint8 status, uint256 used) =
                VectorMeasure.measureVector(solution, c.inputs[i], c.expectedReturnHashes[i], c.gasCapPerVector);
            gasUsed[i] = used;
            if (status != 0) {
                vectorFailures[i] = PRACTICE_VECTOR_FAILED + status - 1;
                if (failure == PRACTICE_OK) failure = vectorFailures[i];
            }
        }
    }

    function previewSubmission(
        uint256 challengeId,
        Challenge storage c,
        address player,
        address solution,
        mapping(uint256 => mapping(address => uint256)) storage bestOf,
        mapping(uint256 => mapping(address => uint256)) storage bestSeq
    ) external view returns (SubmissionPreview memory preview) {
        uint256 failedVector;
        (preview.passes, preview.score, failedVector, preview.failure) = _practiceScore(c, solution);
        preview.submittable = !c.cancelled && block.timestamp <= c.deadline;
        if (!preview.submittable) return preview;
        uint256 existingBest = bestOf[challengeId][player];
        preview.entryFeeDue = existingBest == 0 ? c.entryFee : 0;
        if (!preview.passes) return preview;
        preview.personalBest = existingBest == 0 || preview.score < existingBest;
        uint256 effective = preview.personalBest ? preview.score : existingBest;
        preview.wouldRank = _previewRank(challengeId, c, player, effective, preview.personalBest, bestOf, bestSeq);
        preview.gapToLeader = c.leader != address(0) && effective > c.bestScore ? effective - c.bestScore : 0;
        preview.wouldLead = preview.wouldRank == 1;
    }

    function _previewRank(
        uint256 challengeId,
        Challenge storage c,
        address player,
        uint256 effective,
        bool isNewBest,
        mapping(uint256 => mapping(address => uint256)) storage bestOf,
        mapping(uint256 => mapping(address => uint256)) storage bestSeq
    ) internal view returns (uint256 rank) {
        rank = 1;
        uint256 playerSeq = bestSeq[challengeId][player];
        for (uint256 i = 0; i < c.players.length; ++i) {
            address other = c.players[i];
            if (other == player) continue;
            uint256 otherBest = bestOf[challengeId][other];
            bool ahead;
            if (isNewBest) {
                ahead = otherBest <= effective;
            } else {
                uint256 otherSeq = bestSeq[challengeId][other];
                ahead = _ranksBefore(otherBest, otherSeq, effective, playerSeq);
            }
            if (ahead) ++rank;
        }
    }
}
