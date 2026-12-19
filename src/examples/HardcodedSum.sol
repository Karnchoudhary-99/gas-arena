// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ISolution} from "../ISolution.sol";

/// @notice The overfitter, kept as a cautionary example: it never
///   sums anything, it recognises the demo challenge's two public
///   vectors by length and returns their known answers. It tops
///   the public leaderboard for almost no gas — and the hidden
///   round disqualifies it on the first input it has not seen.
///   This is exactly the cheat hidden-vector commit/reveal exists
///   to catch (see docs/hidden-vectors.md).
contract HardcodedSumSolution is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 length;
        assembly {
            length := calldataload(add(input.offset, 0x20))
        }
        if (length == 3) return abi.encode(uint256(6));
        if (length == 5) return abi.encode(uint256(150));
        return abi.encode(uint256(0));
    }
}
