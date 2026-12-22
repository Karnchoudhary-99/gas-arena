// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ISolution} from "../ISolution.sol";

/// @title Power-of-two challenge solutions
/// @notice Example challenge: input is `abi.encode(uint256 x)`,
///   output is `abi.encode(isPowerOfTwo(x))` — 1 when x is a
///   power of two (1, 2, 4, ...), 0 otherwise, zero included.
///   The golf lesson is that a power of two is a word with a
///   single set bit, and subtracting one borrows through that
///   bit: x - 1 clears it and sets every bit below it, so
///   x & (x - 1) is zero exactly when there was no second set
///   bit to survive the AND. One subtraction replaces counting
///   all 256 bits just to learn whether the count was one.

/// @notice The straightforward implementation: count every set
///   bit in the word and answer whether the count is one.
///   Correct and easy to trust, but it pays a shift, a mask and
///   an add per bit position to produce a number the answer
///   only compares against one.
contract PowerOfTwoNaive is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 x = abi.decode(input, (uint256));
        uint256 count = 0;
        for (uint256 i = 0; i < 256; ++i) {
            count += (x >> i) & 1;
        }
        return abi.encode(count == 1 ? 1 : 0);
    }
}

/// @notice The golfed implementation: x is a power of two iff
///   it is non-zero and clearing its lowest set bit — which is
///   what x & (x - 1) does — leaves nothing behind. Zero needs
///   the explicit check: 0 & (0 - 1) is also zero, but zero is
///   not a power of two. Short-circuit order matters too: the
///   subtraction is only reached for non-zero x, so checked
///   arithmetic never sees the underflow.
contract PowerOfTwoOptimized is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 x = abi.decode(input, (uint256));
        return abi.encode(x != 0 && x & (x - 1) == 0 ? 1 : 0);
    }
}
