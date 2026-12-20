// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Challenge} from "../ArenaTypes.sol";

/// @title Creation
/// @notice External (delegatecall) library holding Arena's
///   challenge creation: validation of title, vectors, gas cap,
///   deadline and prize shares, then the storage writes and the
///   creator-index append. Extracted so Arena's runtime fits
///   EIP-170 (24,576 bytes) with the challenge-card views behind
///   the same ABI; delegatecall preserves msg.sender/msg.value,
///   so the creator and the seed are exactly Arena's caller's.
/// @dev Full NatSpec lives on the Arena wrappers, the public
///   API. Errors and events mirror Arena's signatures, so
///   selectors and topics match and the emitting address is
///   Arena. Constants mirror Arena's.
library Creation {
    uint256 internal constant MAX_VECTORS = 64;
    uint256 internal constant MAX_INPUT_BYTES = 8192;
    uint256 internal constant MAX_TITLE_BYTES = 128;
    uint256 internal constant MAX_PRIZE_RANKS = 10;
    uint256 internal constant BPS = 10_000;
    uint256 internal constant MAX_GAS_CAP_PER_VECTOR = 5_000_000;

    event ChallengeCreated(
        uint256 indexed challengeId, address indexed creator, string title, uint256 vectors, uint256 deadline
    );

    error EmptyTitle();
    error TitleTooLong();
    error NoVectors();
    error TooManyVectors();
    error VectorLengthMismatch();
    error InputTooLarge(uint256 vector);
    error ZeroGasCap();
    error GasCapTooLarge(uint256 gasCapPerVector);
    error DeadlineInPast();
    error InvalidPrizeShares();

    /// @notice Validate and store one challenge. The creator
    ///   index append and the seed-pool contribution record stay
    ///   in Arena's wrappers: passing those two mappings here
    ///   as well overflows the stack, and they are two lines
    ///   against state Arena owns.
    function create(
        Challenge[] storage challenges,
        string calldata title,
        bytes[] calldata inputs,
        bytes32[] calldata expectedReturnHashes,
        uint256 gasCapPerVector,
        uint256 deadline,
        uint256 entryFee,
        uint16[] memory prizeSharesBps
    ) external returns (uint256 challengeId) {
        _validateShares(prizeSharesBps);
        _validate(title, inputs, expectedReturnHashes, gasCapPerVector, deadline);
        Challenge storage c;
        (challengeId, c) = _store(challenges, title, inputs, expectedReturnHashes, gasCapPerVector, deadline, entryFee);
        _finish(challengeId, c, prizeSharesBps);
    }

    /// @dev The challenge record itself, in its own frame for
    ///   the same stack reason as {_finish}.
    function _store(
        Challenge[] storage challenges,
        string calldata title,
        bytes[] calldata inputs,
        bytes32[] calldata expectedReturnHashes,
        uint256 gasCapPerVector,
        uint256 deadline,
        uint256 entryFee
    ) internal returns (uint256 challengeId, Challenge storage c) {
        challengeId = challenges.length;
        c = challenges.push();
        c.creator = msg.sender;
        c.title = title;
        for (uint256 i = 0; i < inputs.length; ++i) {
            c.inputs.push(inputs[i]);
            c.expectedReturnHashes.push(expectedReturnHashes[i]);
        }
        c.gasCapPerVector = gasCapPerVector;
        c.deadline = deadline;
        c.entryFee = entryFee;
    }

    /// @dev Seed pool, shares and the creation event, in their
    ///   own frame: create's parameter list plus these locals
    ///   overflow the stack in one function.
    function _finish(uint256 challengeId, Challenge storage c, uint16[] memory prizeSharesBps) internal {
        c.prizePool = msg.value;
        for (uint256 i = 0; i < prizeSharesBps.length; ++i) {
            c.prizeSharesBps.push(prizeSharesBps[i]);
        }
        emit ChallengeCreated(challengeId, c.creator, c.title, c.inputs.length, c.deadline);
    }

    /// @dev Every bound creation enforces, checked before any
    ///   write so a rejected challenge leaves no trace. The gas
    ///   cap ceiling keeps a challenge from demanding more gas
    ///   per vector than a block holds — impossible submissions
    ///   collecting sponsor top-ups — and the input bound keeps
    ///   creation itself inside one transaction.
    function _validate(
        string calldata title,
        bytes[] calldata inputs,
        bytes32[] calldata expectedReturnHashes,
        uint256 gasCapPerVector,
        uint256 deadline
    ) internal view {
        uint256 titleBytes = bytes(title).length;
        if (titleBytes == 0) revert EmptyTitle();
        if (titleBytes > MAX_TITLE_BYTES) revert TitleTooLong();
        if (inputs.length == 0) revert NoVectors();
        if (inputs.length > MAX_VECTORS) revert TooManyVectors();
        if (inputs.length != expectedReturnHashes.length) revert VectorLengthMismatch();
        if (gasCapPerVector == 0) revert ZeroGasCap();
        if (gasCapPerVector > MAX_GAS_CAP_PER_VECTOR) revert GasCapTooLarge(gasCapPerVector);
        if (deadline <= block.timestamp) revert DeadlineInPast();
        for (uint256 i = 0; i < inputs.length; ++i) {
            if (inputs[i].length > MAX_INPUT_BYTES) revert InputTooLarge(i);
        }
    }

    /// @dev Shares are either empty (winner-take-all) or a
    ///   complete split: bounded ranks, no zero share (a paid
    ///   rank that pays nothing is a configuration mistake, not
    ///   a prize), and a sum of exactly 100% so no part of the
    ///   pool is unassigned.
    function _validateShares(uint16[] memory shares) internal pure {
        if (shares.length == 0) return;
        if (shares.length > MAX_PRIZE_RANKS) revert InvalidPrizeShares();
        uint256 sum = 0;
        for (uint256 i = 0; i < shares.length; ++i) {
            if (shares[i] == 0) revert InvalidPrizeShares();
            sum += shares[i];
        }
        if (sum != BPS) revert InvalidPrizeShares();
    }
}
