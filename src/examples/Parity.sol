// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ISolution} from "../ISolution.sol";

/// @title Parity challenge solutions
/// @notice Example challenge: input is `abi.encode(uint256 x)`,
///   output is `abi.encode(parity(x))` — 1 when x has an odd
///   number of set bits, 0 when it has an even number (zero
///   included). The golf lesson is that parity never needs the
///   count itself: XOR is addition modulo two, so folding the
///   word onto itself — top half onto bottom half, then quarters,
///   then eighths — XORs every bit into the low position in eight
///   steps, where counting first and taking the remainder, or
///   testing bits one at a time, pays for information the answer
///   throws away.

/// @notice The straightforward implementation: test every one of
///   the 256 bits and flip the answer for each set bit. Correct
///   and easy to trust, but it pays a shift, a mask and a branch
///   per bit position whether the bit is set or not.
contract ParityNaive is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 x = abi.decode(input, (uint256));
        uint256 parity = 0;
        for (uint256 i = 0; i < 256; ++i) {
            if ((x >> i) & 1 == 1) parity ^= 1;
        }
        return abi.encode(parity);
    }
}

/// @notice The golfed implementation: XOR-fold the word in half
///   eight times. Each fold XORs every surviving bit with the
///   bit half a word above it, so after the 128, 64, 32, 16, 8,
///   4, 2 and 1 shifts the low bit holds the XOR of all 256
///   original bits — which is exactly their sum modulo two.
///   No masks are needed: bits above the low one are garbage
///   the final `& 1` discards, and they never feed back into
///   position zero because every shift moves bits down.
contract ParityOptimized is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 x = abi.decode(input, (uint256));
        x ^= x >> 128;
        x ^= x >> 64;
        x ^= x >> 32;
        x ^= x >> 16;
        x ^= x >> 8;
        x ^= x >> 4;
        x ^= x >> 2;
        x ^= x >> 1;
        return abi.encode(x & 1);
    }
}
