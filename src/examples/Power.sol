// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ISolution} from "../ISolution.sol";

/// @title Power challenge solutions
/// @notice Example challenge: input is
///   `abi.encode(uint256 base, uint256 exponent)`, output is
///   `abi.encode(base ** exponent)`. The empty product defines
///   the edge cases: anything to the power 0 is 1, including
///   0 ** 0, and 0 to any positive power is 0. Results that do
///   not fit in a uint256 revert in both solutions — checked
///   arithmetic, never a wrapped answer. The golf lesson is
///   reuse: squaring turns exponentiation from O(exponent)
///   multiplications into O(log exponent), because each squaring
///   doubles the exponent already accounted for.

/// @notice The straightforward implementation: multiply by the
///   base once per unit of exponent. Correct and easy to trust,
///   but the cost is the exponent itself — 2 ** 255 pays for 255
///   multiplications, and 1 ** 1_000_000 would pay for a million
///   multiplications by one. The loop knows nothing about the
///   structure of the exponent.
contract PowerNaive is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        (uint256 base, uint256 exponent) = abi.decode(input, (uint256, uint256));
        uint256 result = 1;
        for (uint256 i = 0; i < exponent; ++i) {
            result *= base;
        }
        return abi.encode(result);
    }
}

/// @notice The golfed implementation: exponentiation by squaring.
///   Scanning the exponent's bits from low to high, `factor`
///   holds base ** (2 ** k) at step k — one squaring per bit —
///   and each set bit folds its factor into the result. At most
///   256 squarings and 256 folds cover any exponent, and in
///   practice the count is the exponent's bit length: 2 ** 255
///   takes eight squarings and one fold.
///
///   Overflow behaviour matches the naive loop exactly. The
///   factor is squared only while higher exponent bits remain,
///   so every intermediate is a partial product of the final
///   answer and cannot overflow unless the answer itself does:
///   2 ** 255 returns exactly, 2 ** 256 reverts, and a huge base
///   to the power 1 returns the base without ever squaring it.
contract PowerOptimized is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        (uint256 base, uint256 exponent) = abi.decode(input, (uint256, uint256));
        uint256 result = 1;
        uint256 factor = base;
        uint256 remaining = exponent;
        while (remaining != 0) {
            if (remaining & 1 == 1) {
                result *= factor;
            }
            remaining >>= 1;
            if (remaining != 0) {
                factor *= factor;
            }
        }
        return abi.encode(result);
    }
}
