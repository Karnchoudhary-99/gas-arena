// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ISolution} from "../ISolution.sol";

/// @title GCD challenge solutions
/// @notice Example challenge: input is `abi.encode(uint256 a,
///   uint256 b)`, output is `abi.encode(gcd(a, b))`, the greatest
///   common divisor. Zero is handled by the usual convention:
///   gcd(a, 0) = a, gcd(0, b) = b, and gcd(0, 0) = 0. The golf
///   lesson is Euclid's algorithm in its two forms: subtracting
///   the smaller number from the larger over and over reaches the
///   same answer as taking remainders, but a single modulo does
///   the work of a whole run of subtractions at once — for a pair
///   like (5000, 4999) the subtraction form needs five thousand
///   steps where the remainder form needs three.

/// @notice The straightforward implementation: Euclid by
///   subtraction. Correct and easy to trust — the gcd of a pair
///   is the gcd of the smaller number and the difference — but
///   the cost is the sum of the quotients, so a pair whose
///   numbers are close together, or one of which is 1, pays for
///   thousands of subtractions that each shrink the problem by
///   almost nothing.
contract GcdNaive is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        (uint256 a, uint256 b) = abi.decode(input, (uint256, uint256));
        if (a == 0) return abi.encode(b);
        if (b == 0) return abi.encode(a);
        while (a != b) {
            if (a > b) {
                a -= b;
            } else {
                b -= a;
            }
        }
        return abi.encode(a);
    }
}

/// @notice The golfed implementation: Euclid by remainder.
///   gcd(a, b) = gcd(b, a mod b), and the remainder is always
///   less than half of a once the pair is ordered, so the number
///   of steps grows with the number of bits in the inputs — at
///   most a few hundred even for full 256-bit words (the worst
///   case is consecutive Fibonacci numbers), and typically a
///   handful. The zero conventions fall out of the loop: with
///   b = 0 the answer is a untouched, and (0, 0) returns 0.
contract GcdOptimized is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        (uint256 a, uint256 b) = abi.decode(input, (uint256, uint256));
        while (b != 0) {
            (a, b) = (b, a % b);
        }
        return abi.encode(a);
    }
}
