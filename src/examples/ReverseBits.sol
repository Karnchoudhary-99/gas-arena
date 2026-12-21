// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ISolution} from "../ISolution.sol";

/// @title Reverse-bits challenge solutions
/// @notice Example challenge: input is `abi.encode(uint256 x)`,
///   output is `abi.encode(reverse(x))` — the 256-bit word with
///   its bits in mirror order, so bit i of the input becomes bit
///   255 - i of the output. The golf lesson is divide and
///   conquer on a whole word at once (SWAR): swapping every
///   adjacent pair of bits, then every adjacent pair of 2-bit
///   blocks, then 4, 8, ... up to the two 128-bit halves, mirrors
///   the word in eight masked stages. The bit-by-bit loop needs
///   256 iterations for what eight stages of parallel swaps do.

/// @notice The straightforward implementation: shift the answer
///   left and pull in the next input bit, 256 times. Correct and
///   easy to trust — after k iterations the low k bits of the
///   answer are the first k input bits in reverse order — but it
///   pays a loop iteration for every bit in the word, including
///   the long runs of zeros in a small input.
contract ReverseBitsNaive is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 x = abi.decode(input, (uint256));
        uint256 result = 0;
        for (uint256 i = 0; i < 256; ++i) {
            result = (result << 1) | (x & 1);
            x >>= 1;
        }
        return abi.encode(result);
    }
}

/// @notice The golfed implementation: eight masked swap stages.
///   Stage one swaps neighbouring bits (mask 0101...), stage two
///   swaps neighbouring 2-bit blocks (0011...), and so on through
///   4, 8, 16, 32 and 64-bit blocks, until the final stage swaps
///   the two 128-bit halves. Each stage is two shifts, two ANDs
///   and an OR over the whole word, so every bit moves to its
///   mirrored position having been swapped exactly once per
///   stage — the same permutation the loop performs, done in
///   parallel instead of one bit at a time.
contract ReverseBitsOptimized is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 x = abi.decode(input, (uint256));
        x = ((x & 0x5555555555555555555555555555555555555555555555555555555555555555) << 1)
            | ((x >> 1) & 0x5555555555555555555555555555555555555555555555555555555555555555);
        x = ((x & 0x3333333333333333333333333333333333333333333333333333333333333333) << 2)
            | ((x >> 2) & 0x3333333333333333333333333333333333333333333333333333333333333333);
        x = ((x & 0x0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f) << 4)
            | ((x >> 4) & 0x0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f);
        x = ((x & 0x00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff) << 8)
            | ((x >> 8) & 0x00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff);
        x = ((x & 0x0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff) << 16)
            | ((x >> 16) & 0x0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff);
        x = ((x & 0x00000000ffffffff00000000ffffffff00000000ffffffff00000000ffffffff) << 32)
            | ((x >> 32) & 0x00000000ffffffff00000000ffffffff00000000ffffffff00000000ffffffff);
        x = ((x & 0x0000000000000000ffffffffffffffff0000000000000000ffffffffffffffff) << 64)
            | ((x >> 64) & 0x0000000000000000ffffffffffffffff0000000000000000ffffffffffffffff);
        x = (x << 128) | (x >> 128);
        return abi.encode(x);
    }
}
