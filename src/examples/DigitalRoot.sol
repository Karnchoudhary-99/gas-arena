// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ISolution} from "../ISolution.sol";

/// @title Digital-root challenge solutions
/// @notice Example challenge: input is `abi.encode(uint256 x)`,
///   output is `abi.encode(digitalRoot(x))` — sum the decimal
///   digits, then sum the digits of that sum, until one digit
///   remains, so 12345 -> 15 -> 6 and every multiple of nine
///   lands on 9, except 0 itself, whose root is 0. The golf
///   lesson is that the whole ritual is modular arithmetic in
///   disguise: because 10 is 1 modulo 9, a number and the sum of
///   its decimal digits leave the same remainder on division by
///   nine, so the root is one modulo operation away however wide
///   the input is. The digit loop pays a division and a remainder
///   for every one of up to 78 digits; the closed form pays for
///   a single remainder.

/// @notice The straightforward implementation: actually perform
///   the repeated digit sum the definition describes. Correct
///   and easy to trust, but a full-width input pays 78 divisions
///   and 78 remainders for the first pass alone, and division is
///   among the pricier arithmetic the EVM sells.
contract DigitalRootNaive is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 x = abi.decode(input, (uint256));
        while (x > 9) {
            uint256 sum = 0;
            while (x != 0) {
                sum += x % 10;
                x /= 10;
            }
            x = sum;
        }
        return abi.encode(x);
    }
}

/// @notice The golfed implementation: one remainder. For x > 0
///   the root is `1 + (x - 1) % 9` — subtracting one first maps
///   the multiples of nine, whose remainder is 0 but whose root
///   is 9, onto the right answer without a branch on the
///   remainder. Zero is the one special case: it is a multiple
///   of nine whose root is 0, not 9, and `x - 1` would underflow
///   besides.
contract DigitalRootOptimized is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 x = abi.decode(input, (uint256));
        if (x == 0) return abi.encode(uint256(0));
        return abi.encode(1 + (x - 1) % 9);
    }
}
