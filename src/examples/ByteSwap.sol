// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ISolution} from "../ISolution.sol";

/// @title Byte-swap challenge solutions
/// @notice Example challenge: input is `abi.encode(uint256 x)`,
///   output is `abi.encode(byteSwap(x))` — the word with its
///   thirty-two bytes in reverse order, the endianness flip
///   every cross-system encoding eventually needs. The golf
///   lesson is that reversal is a permutation, and permutations
///   compose: swap neighbouring bytes, then neighbouring pairs,
///   then quads, then halves of halves, and after five masked
///   swap steps every byte sits at its mirrored index — the
///   same divide-and-conquer shape as the bit reversal, one
///   granularity up, so no byte is ever handled on its own.

/// @notice The straightforward implementation: lift each byte
///   out of the word and place it at its mirrored position,
///   one byte at a time. Correct and easy to trust, but it pays
///   two shifts, a mask and an OR for every one of the
///   thirty-two bytes.
contract ByteSwapNaive is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 x = abi.decode(input, (uint256));
        uint256 result = 0;
        for (uint256 i = 0; i < 32; ++i) {
            result |= ((x >> (i * 8)) & 0xff) << ((31 - i) * 8);
        }
        return abi.encode(result);
    }
}

/// @notice The golfed implementation: five swap steps of
///   doubling width. Each step exchanges adjacent blocks of
///   1, 2, 4, 8 and finally 16 bytes with one mask, two shifts
///   and an OR, moving sixteen, eight, four, two and one pairs
///   at once. After the last step the byte that started at
///   index i sits at index 31 - i, because the binary
///   representation of the index has been reversed bit by bit.
///   No loop, no per-byte work, and the cost is the same for
///   every input.
contract ByteSwapOptimized is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 x = abi.decode(input, (uint256));
        // Swap neighbouring bytes.
        x = ((x & 0x00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff) << 8)
            | ((x >> 8) & 0x00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff);
        // Swap neighbouring two-byte pairs.
        x = ((x & 0x0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff) << 16)
            | ((x >> 16) & 0x0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff);
        // Swap neighbouring four-byte quads.
        x = ((x & 0x00000000ffffffff00000000ffffffff00000000ffffffff00000000ffffffff) << 32)
            | ((x >> 32) & 0x00000000ffffffff00000000ffffffff00000000ffffffff00000000ffffffff);
        // Swap neighbouring eight-byte halves of each half.
        x = ((x & 0x0000000000000000ffffffffffffffff0000000000000000ffffffffffffffff) << 64)
            | ((x >> 64) & 0x0000000000000000ffffffffffffffff0000000000000000ffffffffffffffff);
        // Swap the two sixteen-byte halves.
        x = (x << 128) | (x >> 128);
        return abi.encode(x);
    }
}
