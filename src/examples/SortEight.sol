// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ISolution} from "../ISolution.sol";

/// @title SortEight challenge solutions
/// @notice Example challenge: input is `abi.encode(uint256[8])`,
///   output is `abi.encode(uint256[8])` sorted ascending. Fixed
///   size is the point: when the length is known at compile time,
///   a sorting network — a fixed sequence of compare-swaps with
///   no branches on the data and no loops — beats any general
///   purpose sort, and the arena measures exactly how much.

/// @notice The straightforward implementation: decode to memory
///   and bubble sort with checked indexing.
contract SortEightNaive is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256[8] memory values = abi.decode(input, (uint256[8]));
        for (uint256 i = 0; i < 8; ++i) {
            for (uint256 j = 0; j + 1 < 8 - i; ++j) {
                if (values[j] > values[j + 1]) {
                    (values[j], values[j + 1]) = (values[j + 1], values[j]);
                }
            }
        }
        return abi.encode(values);
    }
}

/// @notice The golfed implementation: Batcher's odd-even mergesort
///   network for 8 inputs — 19 compare-swaps, the known optimum
///   for this size. Values live in locals loaded straight from
///   calldata (a fixed array encodes inline, no offset word, no
///   length), so there is no memory traffic until the result is
///   encoded. Correctness does not rest on eyeballing the network:
///   the test suite fuzzes it against the naive sort.
contract SortEightOptimized is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 a0;
        uint256 a1;
        uint256 a2;
        uint256 a3;
        uint256 a4;
        uint256 a5;
        uint256 a6;
        uint256 a7;
        assembly {
            a0 := calldataload(input.offset)
            a1 := calldataload(add(input.offset, 0x20))
            a2 := calldataload(add(input.offset, 0x40))
            a3 := calldataload(add(input.offset, 0x60))
            a4 := calldataload(add(input.offset, 0x80))
            a5 := calldataload(add(input.offset, 0xa0))
            a6 := calldataload(add(input.offset, 0xc0))
            a7 := calldataload(add(input.offset, 0xe0))
        }
        // Stage 1: sort each pair.
        (a0, a1) = _swapIfGreater(a0, a1);
        (a2, a3) = _swapIfGreater(a2, a3);
        (a4, a5) = _swapIfGreater(a4, a5);
        (a6, a7) = _swapIfGreater(a6, a7);
        // Stage 2: merge pairs into sorted quads.
        (a0, a2) = _swapIfGreater(a0, a2);
        (a1, a3) = _swapIfGreater(a1, a3);
        (a4, a6) = _swapIfGreater(a4, a6);
        (a5, a7) = _swapIfGreater(a5, a7);
        (a1, a2) = _swapIfGreater(a1, a2);
        (a5, a6) = _swapIfGreater(a5, a6);
        // Stage 3: merge the quads.
        (a0, a4) = _swapIfGreater(a0, a4);
        (a1, a5) = _swapIfGreater(a1, a5);
        (a2, a6) = _swapIfGreater(a2, a6);
        (a3, a7) = _swapIfGreater(a3, a7);
        (a2, a4) = _swapIfGreater(a2, a4);
        (a3, a5) = _swapIfGreater(a3, a5);
        (a1, a2) = _swapIfGreater(a1, a2);
        (a3, a4) = _swapIfGreater(a3, a4);
        (a5, a6) = _swapIfGreater(a5, a6);
        uint256[8] memory sorted = [a0, a1, a2, a3, a4, a5, a6, a7];
        return abi.encode(sorted);
    }

    function _swapIfGreater(uint256 x, uint256 y) private pure returns (uint256, uint256) {
        return x > y ? (y, x) : (x, y);
    }
}
