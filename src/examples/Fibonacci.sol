// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ISolution} from "../ISolution.sol";

/// @title Fibonacci challenge solutions
/// @notice Example challenge: input is `abi.encode(uint256 n)`,
///   output is `abi.encode(fib(n))` with fib(0) = 0 and fib(1) = 1.
///   The domain stops at n = 370: fib(370) is the largest Fibonacci
///   number that fits in a uint256, so a larger n has no correct
///   answer to return and both solutions revert rather than wrap.
///   The golf lesson is algorithmic — the naive loop is O(n), fast
///   doubling is O(log n) — so the gap widens with every vector
///   instead of being a fixed percentage.

/// @notice The straightforward implementation: iterate the
///   recurrence. Checked arithmetic is the domain guard here: the
///   addition that would produce fib(371) overflows and reverts,
///   and it is reached after at most 371 iterations however large
///   n is, so a hostile n cannot make this loop run away. The loop
///   stops one step early and returns b, so fib(370) itself is
///   reachable — carrying the pair one step further would compute
///   the unrepresentable fib(371) as a side effect and overflow
///   on a legal input.
contract FibonacciNaive is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 n = abi.decode(input, (uint256));
        if (n == 0) return abi.encode(uint256(0));
        uint256 a = 0;
        uint256 b = 1;
        for (uint256 i = 1; i < n; ++i) {
            (a, b) = (b, a + b);
        }
        return abi.encode(b);
    }
}

/// @notice The golfed implementation: fast doubling. From the pair
///   (fib(k), fib(k+1)) the identities
///     fib(2k)   = fib(k) * (2 * fib(k+1) - fib(k))
///     fib(2k+1) = fib(k)^2 + fib(k+1)^2
///   jump straight to double the index, so scanning the bits of n
///   from the top reaches fib(n) in log2(n) steps — 9 steps for
///   the largest legal input, against the naive loop's 370.
///
///   The arithmetic is unchecked on purpose. The pair carried
///   alongside the answer is fib(n+1), which for n = 370 does not
///   fit in a uint256; the identities hold modulo 2^256, so the
///   wrapped companion value never corrupts fib(n) itself, and
///   the explicit domain guard is what keeps fib(n) exact.
contract FibonacciOptimized is ISolution {
    /// @notice Largest n whose Fibonacci number fits in uint256.
    uint256 internal constant MAX_N = 370;

    error FibonacciOverflow(uint256 n);

    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 n = abi.decode(input, (uint256));
        if (n > MAX_N) revert FibonacciOverflow(n);
        uint256 a = 0; // fib(k)
        uint256 b = 1; // fib(k + 1)
        unchecked {
            // Highest power of two not above n (1 when n is 0, in
            // which case the single step below is a no-op doubling
            // of k = 0 and a stays fib(0)).
            uint256 mask = 1;
            while (mask <= n / 2) {
                mask <<= 1;
            }
            for (; mask != 0; mask >>= 1) {
                uint256 c = a * ((b << 1) - a); // fib(2k)
                uint256 d = a * a + b * b; // fib(2k + 1)
                if (n & mask != 0) {
                    a = d;
                    b = c + d; // fib(2k + 2)
                } else {
                    a = c;
                    b = d;
                }
            }
        }
        return abi.encode(a);
    }
}
