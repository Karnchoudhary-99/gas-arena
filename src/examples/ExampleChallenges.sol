// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

/// @title ExampleChallenges
/// @notice The canonical test vectors for the two bundled example
///   challenges, shared by the deploy script, the demos and the
///   tests so every surface registers exactly the same challenge.
///   Expected hashes follow the arena convention:
///   `keccak256(abi.encode(output))` where output is the bytes the
///   solution returns (`abi.encode(result)` for both examples).
library ExampleChallenges {
    string internal constant SUM_TITLE = "Sum the array";
    string internal constant POPCOUNT_TITLE = "Count the set bits";

    /// @dev Per-vector caps: generous for the naive solutions (the
    ///   64-element sum and the 256-iteration bit loop), tight
    ///   enough that an accidental quadratic still fails.
    uint256 internal constant SUM_GAS_CAP = 200_000;
    uint256 internal constant POPCOUNT_GAS_CAP = 100_000;

    /// @notice SumArray vectors: a small array, a 64-element array
    ///   (where the calldata walk pulls away), and the empty array
    ///   (the edge case golfed loops most often get wrong).
    function sumVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[] memory small = new uint256[](3);
        small[0] = 1;
        small[1] = 2;
        small[2] = 3;
        uint256[] memory large = new uint256[](64);
        uint256 largeSum = 0;
        for (uint256 i = 0; i < large.length; ++i) {
            large[i] = i + 1;
            largeSum += i + 1;
        }
        uint256[] memory empty = new uint256[](0);

        inputs = new bytes[](3);
        inputs[0] = abi.encode(small);
        inputs[1] = abi.encode(large);
        inputs[2] = abi.encode(empty);
        expected = new bytes32[](3);
        expected[0] = _hash(6);
        expected[1] = _hash(largeSum);
        expected[2] = _hash(0);
    }

    /// @notice PopCount vectors: zero, one, a full byte, the full
    ///   word (256 — the count that needs the 9th bit), an
    ///   alternating pattern, and an irregular word whose count is
    ///   computed by the reference loop below, never hand-typed.
    function popCountVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[6] memory values = [
            uint256(0),
            uint256(1),
            uint256(0xff),
            type(uint256).max,
            0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            0x1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef
        ];
        inputs = new bytes[](values.length);
        expected = new bytes32[](values.length);
        for (uint256 i = 0; i < values.length; ++i) {
            inputs[i] = abi.encode(values[i]);
            expected[i] = _hash(referencePopCount(values[i]));
        }
    }

    /// @notice Deliberately boring bit-by-bit count used to derive
    ///   expected outputs; correctness by inspection beats clever.
    function referencePopCount(uint256 value) internal pure returns (uint256 count) {
        while (value != 0) {
            count += value & 1;
            value >>= 1;
        }
    }

    function _hash(uint256 result) private pure returns (bytes32) {
        return keccak256(abi.encode(abi.encode(result)));
    }
}
