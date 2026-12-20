// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ISolution} from "../ISolution.sol";
import {Challenge} from "../ArenaTypes.sol";

/// @title VectorMeasure
/// @notice External (delegatecall) library holding Arena's measured
///   `staticcall` of a solution against one test vector, extracted
///   so Arena's runtime fits EIP-170 (24,576 bytes). The gas
///   snapshot is taken inside this library, around the solution
///   call only, so scores mean exactly what they meant when the
///   code lived in Arena: submit, practice and hidden scoring all
///   measure through this one path.
/// @dev The errors below deliberately share signatures (and thus
///   selectors) with Arena's errors of the same name, so a revert
///   from here is indistinguishable to callers.
library VectorMeasure {
    /// @dev Mirrors Arena.MAX_RETURN_BYTES.
    uint256 internal constant MAX_RETURN_BYTES = 8192;

    error VectorFailed(uint256 vector);
    error WrongAnswer(uint256 vector);
    error ReturnTooLarge(uint256 vector);

    /// @dev One measured `staticcall` against the public vectors,
    ///   reverting with the specific failure. Submission scoring is
    ///   all-or-nothing, so any vector failure kills the submission.
    function runVector(Challenge storage c, address solution, uint256 vector) external view returns (uint256 used) {
        uint8 status;
        (status, used) = measureVector(solution, c.inputs[vector], c.expectedReturnHashes[vector], c.gasCapPerVector);
        if (status == 3) revert ReturnTooLarge(vector);
        if (status == 1) revert VectorFailed(vector);
        if (status == 2) revert WrongAnswer(vector);
    }

    /// @dev The measured call itself, reporting instead of
    ///   reverting: status 0 = correct, 1 = call failed (revert or
    ///   out of gas under the cap), 2 = wrong answer, 3 = returndata
    ///   over {MAX_RETURN_BYTES}. Hidden scoring needs the report
    ///   form — a hidden failure disqualifies one player, it must
    ///   not revert the scoring transaction. The returndata size
    ///   is checked before copying so a solution returning
    ///   megabytes cannot make the arena pay unbounded copy gas
    ///   beyond the vector's cap.
    function measureVector(address solution, bytes memory input, bytes32 expectedReturnHash, uint256 gasCap)
        internal
        view
        returns (uint8 status, uint256 used)
    {
        bytes memory callData = abi.encodeCall(ISolution.solve, (input));
        bool ok;
        bool tooLarge;
        bytes memory returnData;
        // Pre-expand memory past the largest returndata copy
        // before the snapshot: otherwise the measured delta
        // includes memory-expansion gas that depends on what
        // the caller allocated earlier in the call, and the
        // same solution would score a few gas differently via
        // {submit}, {practiceScore} and {practiceBreakdown}.
        // The expansion is paid once, outside the measurement;
        // the copy itself stays inside it, identically for all.
        assembly {
            mstore(add(mload(0x40), add(MAX_RETURN_BYTES, 0x20)), 0)
        }
        uint256 before = gasleft();
        assembly {
            ok := staticcall(gasCap, solution, add(callData, 0x20), mload(callData), 0, 0)
            let size := returndatasize()
            if gt(size, MAX_RETURN_BYTES) {
                // Signal oversized returndata through a sentinel the
                // caller turns into a status; copying it first is
                // exactly what this check exists to avoid.
                returnData := 0
                tooLarge := 1
            }
            if iszero(gt(size, MAX_RETURN_BYTES)) {
                returnData := mload(0x40)
                mstore(returnData, size)
                returndatacopy(add(returnData, 0x20), 0, size)
                mstore(0x40, add(add(returnData, 0x20), size))
            }
        }
        used = before - gasleft();
        if (tooLarge) return (3, used);
        if (!ok) return (1, used);
        if (keccak256(returnData) != expectedReturnHash) return (2, used);
        return (0, used);
    }
}
