// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ISolution} from "../ISolution.sol";

/// @title Triangular challenge solutions
/// @notice Example challenge: input is `abi.encode(uint256 n)`,
///   output is `abi.encode(1 + 2 + ... + n)`, the nth triangular
///   number, with the empty sum defining n = 0 as 0. The answer
///   fits in a uint256 exactly while n stays at or below
///   481231938336009023090067544955250113853 (about 1.41 * 2^128);
///   past that there is no correct answer to return and the
///   golfed solution reverts rather than wraps. The golf lesson
///   is the closed form: pairing the first term with the last,
///   the second with the second-last, and so on turns an O(n)
///   accumulation into one multiplication, O(1) however large n
///   is — the widest gap of any bundled example, because the
///   loop's cost is the input itself.

/// @notice The straightforward implementation: add every term.
///   Correct and easy to trust, but the cost is n itself — the
///   n = 2_000 vector pays for two thousand additions, and a
///   hostile n near the domain edge would need more iterations
///   than any gas cap allows. The loop knows nothing about the
///   structure of the sum.
contract TriangularNaive is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 n = abi.decode(input, (uint256));
        uint256 result = 0;
        for (uint256 i = 1; i <= n; ++i) {
            result += i;
        }
        return abi.encode(result);
    }
}

/// @notice The golfed implementation: Gauss's pairing. The terms
///   pair up as (1 + n), (2 + (n - 1)), ... — n / 2 pairs each
///   summing to n + 1 — so the total is n * (n + 1) / 2, one
///   multiplication regardless of n.
///
///   The division is applied to whichever factor is even, before
///   multiplying. That ordering is the whole subtlety: computing
///   n * (n + 1) first overflows for n above about 2^128 even
///   though the halved answer still fits for n up to about
///   1.41 * 2^128. Dividing first makes the single product
///   exactly the answer, so checked arithmetic reverts precisely
///   when the answer itself does not fit — never earlier, never
///   a wrapped result.
contract TriangularOptimized is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 n = abi.decode(input, (uint256));
        uint256 result = n % 2 == 0 ? (n / 2) * (n + 1) : n * ((n + 1) / 2);
        return abi.encode(result);
    }
}
