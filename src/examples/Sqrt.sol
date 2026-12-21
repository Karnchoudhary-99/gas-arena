// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ISolution} from "../ISolution.sol";

/// @title Square root challenge solutions
/// @notice Example challenge: input is `abi.encode(uint256 x)`,
///   output is `abi.encode(floor(sqrt(x)))` — the exact integer
///   root, defined for every uint256 with no domain guard needed:
///   the largest answer, sqrt(2^256 - 1) = 2^128 - 1, fits easily.
///   The golf lesson is convergence rate. Binary search halves a
///   128-bit range and needs all 128 steps however small x is;
///   Newton's method doubles the number of correct bits every
///   step, so from a bit-length seed it settles in a handful of
///   iterations even at the top of the range.

/// @notice The straightforward implementation: binary search over
///   [0, 2^128). The upper bound is exclusive and exact — no
///   uint256 has a root reaching 2^128 — and every midpoint is
///   below it, so `mid * mid` can never overflow. Correct and
///   easy to trust, but it pays 128 iterations for x = 2 exactly
///   as it does for x = 2^256 - 1: the search knows nothing about
///   the size of the input.
contract SqrtNaive is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 x = abi.decode(input, (uint256));
        uint256 lo = 0;
        uint256 hi = 1 << 128;
        while (lo + 1 < hi) {
            uint256 mid = (lo + hi) / 2;
            if (mid * mid <= x) {
                lo = mid;
            } else {
                hi = mid;
            }
        }
        return abi.encode(lo);
    }
}

/// @notice The golfed implementation: Newton's method seeded from
///   the bit length of x. If x has b bits then sqrt(x) < 2^(b/2),
///   so 2^ceil(b/2) starts above the root, and each step
///   y <- (y + x / y) / 2 moves down toward it, roughly doubling
///   the correct bits per iteration. The loop stops at the first
///   y that no longer decreases, which is exactly floor(sqrt(x)):
///   from above, the iterates never undershoot the real root, and
///   integer division makes the fixed point the floor.
///
///   Nothing overflows: the seed is at most 2^128, x / y is at
///   most the seed's magnitude once y is near the root, and the
///   sum stays far below 2^256.
contract SqrtOptimized is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 x = abi.decode(input, (uint256));
        if (x == 0) return abi.encode(uint256(0));

        uint256 y = 1 << ((_bitLength(x) + 1) / 2);
        uint256 z = (y + x / y) / 2;
        while (z < y) {
            y = z;
            z = (y + x / y) / 2;
        }
        return abi.encode(y);
    }

    /// @dev Number of bits needed to represent x (x > 0), by
    ///   successive halving: each test that passes accounts for a
    ///   whole block of bits at once instead of shifting one by
    ///   one.
    function _bitLength(uint256 x) internal pure returns (uint256 bits) {
        if (x >= 1 << 128) {
            x >>= 128;
            bits += 128;
        }
        if (x >= 1 << 64) {
            x >>= 64;
            bits += 64;
        }
        if (x >= 1 << 32) {
            x >>= 32;
            bits += 32;
        }
        if (x >= 1 << 16) {
            x >>= 16;
            bits += 16;
        }
        if (x >= 1 << 8) {
            x >>= 8;
            bits += 8;
        }
        if (x >= 1 << 4) {
            x >>= 4;
            bits += 4;
        }
        if (x >= 1 << 2) {
            x >>= 2;
            bits += 2;
        }
        if (x >= 1 << 1) {
            bits += 1;
        }
        bits += 1;
    }
}
