// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ISolution} from "../ISolution.sol";

/// @title Trailing-zeros challenge solutions
/// @notice Example challenge: input is `abi.encode(uint256 x)`,
///   output is `abi.encode(ctz(x))` — the count of zero bits
///   below the lowest set bit, so ctz of any odd word is 0,
///   ctz(2^k) is k, and ctz(0) is 256 by convention (the whole
///   word is trailing zeros). The golf lesson is that finding
///   the lowest set bit is a search, and search halves: instead
///   of inspecting bits one at a time from the bottom, ask
///   eight halving questions — are the low 128 bits all zero?
///   then the next 64? — and shift the surviving bits down as
///   each answer lands. The loop pays one iteration per zero,
///   so its cost is the answer itself; the halving search pays
///   eight comparisons however high the first set bit sits.

/// @notice The straightforward implementation: walk up from the
///   bottom bit until a set bit is found. Correct and easy to
///   trust, but a word whose lowest set bit sits high pays for
///   every empty bit below it — ctz(2^255) is 256 iterations
///   to report 255, and zero walks the whole word before the
///   convention can be returned.
contract TrailingZerosNaive is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 x = abi.decode(input, (uint256));
        for (uint256 i = 0; i < 256; ++i) {
            if ((x >> i) & 1 == 1) {
                return abi.encode(i);
            }
        }
        return abi.encode(uint256(256));
    }
}

/// @notice The golfed implementation: eight halving questions.
///   Each stage asks whether the low `s` bits of the (already
///   shifted) word are all zero; if so, those `s` zeros are
///   counted and the word shifts down by `s`, bringing the
///   next block to the bottom. The block sizes halve — 128,
///   64, 32, 16, 8, 4, 2, 1 — so after the last stage the
///   lowest set bit sits at the very bottom and the
///   accumulated count is exact. Zero is handled first: every
///   block would test empty and the count would stop at 255,
///   one short of the 256 convention. No loop, and the cost is
///   the same for every input.
contract TrailingZerosOptimized is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 x = abi.decode(input, (uint256));
        if (x == 0) return abi.encode(uint256(256));
        uint256 count = 0;
        if (x & ((uint256(1) << 128) - 1) == 0) {
            count += 128;
            x >>= 128;
        }
        if (x & ((uint256(1) << 64) - 1) == 0) {
            count += 64;
            x >>= 64;
        }
        if (x & ((uint256(1) << 32) - 1) == 0) {
            count += 32;
            x >>= 32;
        }
        if (x & ((uint256(1) << 16) - 1) == 0) {
            count += 16;
            x >>= 16;
        }
        if (x & ((uint256(1) << 8) - 1) == 0) {
            count += 8;
            x >>= 8;
        }
        if (x & ((uint256(1) << 4) - 1) == 0) {
            count += 4;
            x >>= 4;
        }
        if (x & ((uint256(1) << 2) - 1) == 0) {
            count += 2;
            x >>= 2;
        }
        if (x & 1 == 0) {
            count += 1;
        }
        return abi.encode(count);
    }
}
