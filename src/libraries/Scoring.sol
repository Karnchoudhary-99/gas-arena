// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Challenge, Submission, Season} from "../ArenaTypes.sol";
import {BytecodeGate} from "./BytecodeGate.sol";
import {VectorMeasure} from "./VectorMeasure.sol";
import {SeasonStandings} from "./SeasonStandings.sol";

/// @title Scoring
/// @notice External (delegatecall) library holding Arena's
///   submission path: the bytecode gate, the entry-fee fence,
///   measured scoring over every vector, and the registry,
///   best, leader and history writes a scored submission makes.
///   Extracted so Arena's runtime fits EIP-170 (24,576 bytes)
///   with the challenge-card views behind the same ABI;
///   delegatecall preserves msg.sender/msg.value, so the fee
///   and the player are exactly who Arena's caller was.
/// @dev Full NatSpec lives on the Arena wrapper, the public API.
///   Errors and the event mirror Arena's signatures, so
///   selectors and topics match and the emitting address is
///   Arena. Measurement and the gate stay in VectorMeasure and
///   BytecodeGate — the same code practice and hidden scoring
///   read, so a practice score is still the score submit
///   records.
library Scoring {
    /// @dev Mirrors Arena.MAX_SOLUTION_BYTES.
    uint256 internal constant MAX_SOLUTION_BYTES = 24_576;

    event SubmissionScored(
        uint256 indexed challengeId,
        address indexed player,
        address solution,
        bytes32 codeHash,
        uint256 score,
        bool personalBest,
        bool newLeader
    );

    error ChallengeClosed(uint256 challengeId);
    error ChallengeIsCancelled(uint256 challengeId);
    error SolutionNotContract();
    error SolutionTooLarge(uint256 size);
    error ProxySolution();
    error ForbiddenOpcode(uint8 opcode);
    error WrongEntryFee(uint256 expected, uint256 sent);

    /// @notice Gate, measure and record one submission.
    ///   `firstSubmission` tells {afterSubmit} to join the
    ///   player (and season) registries; keeping those mappings
    ///   out of this call is what keeps the frame compilable.
    function submit(
        uint256 challengeId,
        Challenge storage c,
        address solution,
        mapping(address => uint256) storage best,
        mapping(address => address) storage bestSolution,
        mapping(address => bytes32) storage bestCodeHash,
        mapping(address => uint256) storage bestSeq
    ) external returns (uint256 score, bool firstSubmission) {
        _gate(challengeId, c, solution, best);
        for (uint256 i = 0; i < c.inputs.length; ++i) {
            score += VectorMeasure.runVector(c, solution, i);
        }
        firstSubmission = _record(challengeId, c, solution, score, best, bestSolution, bestCodeHash, bestSeq);
    }

    /// @dev Lifecycle, bytecode gate and entry-fee fence, in
    ///   their own frame: submit's parameter list plus the
    ///   recording locals overflow the stack in one function.
    ///   The fee is exact — first scored submission pays it,
    ///   improvements pay nothing, overpayment reverts so no
    ///   wei is stranded — and a failed run reverts whole, fee
    ///   included, so nobody pays for a solution that never
    ///   scored.
    function _gate(uint256 challengeId, Challenge storage c, address solution, mapping(address => uint256) storage best)
        internal
        view
    {
        if (c.cancelled) revert ChallengeIsCancelled(challengeId);
        if (block.timestamp > c.deadline) revert ChallengeClosed(challengeId);
        if (solution.code.length == 0) revert SolutionNotContract();
        if (solution.code.length > MAX_SOLUTION_BYTES) revert SolutionTooLarge(solution.code.length);
        if (BytecodeGate.isMinimalProxy(solution)) revert ProxySolution();
        uint8 forbidden = BytecodeGate.forbiddenOpcode(solution);
        if (forbidden != 0) revert ForbiddenOpcode(forbidden);
        uint256 expectedFee = best[msg.sender] == 0 ? c.entryFee : 0;
        if (msg.value != expectedFee) revert WrongEntryFee(expectedFee, msg.value);
    }

    /// @dev Every write a scored submission makes: pool, counts,
    ///   registries, best, leader, history, event.
    function _record(
        uint256 challengeId,
        Challenge storage c,
        address solution,
        uint256 score,
        mapping(address => uint256) storage best,
        mapping(address => address) storage bestSolution,
        mapping(address => bytes32) storage bestCodeHash,
        mapping(address => uint256) storage bestSeq
    ) internal returns (bool firstSubmission) {
        if (msg.value > 0) c.prizePool += msg.value;
        c.submissions += 1;
        uint256 previousBest = best[msg.sender];
        firstSubmission = previousBest == 0;
        if (firstSubmission) {
            // First scored submission: join the player registry.
            // best is only ever written with a positive score, so
            // zero reliably means "not registered yet".
            // {afterSubmit} joins the arena-wide registries on
            // the returned flag.
            c.players.push(msg.sender);
        }
        bool personalBest = firstSubmission || score < previousBest;
        if (personalBest) {
            best[msg.sender] = score;
            bestSeq[msg.sender] = c.submissions;
            bestSolution[msg.sender] = solution;
            bestCodeHash[msg.sender] = solution.codehash;
        }
        bool newLeader = c.leader == address(0) || score < c.bestScore;
        if (newLeader) {
            c.leader = msg.sender;
            c.bestScore = score;
        }

        c.history
            .push(
                Submission({
                    player: msg.sender,
                    solution: solution,
                    codeHash: solution.codehash,
                    score: score,
                    timestamp: uint64(block.timestamp),
                    personalBest: personalBest,
                    newLeader: newLeader
                })
            );

        emit SubmissionScored(challengeId, msg.sender, solution, solution.codehash, score, personalBest, newLeader);
    }

    /// @notice Arena-side registries after a scored submission:
    ///   the player's submission count always, and on a first
    ///   submission the player-challenge index plus the season
    ///   player registry, so standings include everyone who
    ///   showed up — even a player who never reaches the points
    ///   ranks. Separate frame from {submit}: its parameter list
    ///   plus these mappings overflow the stack in one function.
    function afterSubmit(
        uint256 challengeId,
        Challenge storage c,
        bool firstSubmission,
        Season[] storage seasons,
        mapping(address => uint256[]) storage playerChallenges,
        mapping(uint256 => mapping(address => uint256)) storage seasonPlayerIndex,
        mapping(address => uint256) storage submissionsOf
    ) external {
        submissionsOf[msg.sender] += 1;
        if (!firstSubmission) return;
        playerChallenges[msg.sender].push(challengeId);
        if (c.inSeason) {
            SeasonStandings.registerSeasonPlayer(seasons[c.seasonId], seasonPlayerIndex[c.seasonId], msg.sender);
        }
    }
}
