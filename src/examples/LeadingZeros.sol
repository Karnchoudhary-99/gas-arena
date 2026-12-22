// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ISolution} from "../ISolution.sol";

/// @title Leading-zeros challenge solutions
/// @notice Example challenge: input is `abi.encode(uint256 x)`,
///   output is `abi.encode(clz(x))` — the count of zero bits
///   above the highest set bit, so clz(1) is 255, clz of any word
///   with the top bit set is 0, and clz(0) is 256 by convention
///   (the whole word is leading zeros). The golf lesson is binary
///   search on the word itself: instead of inspecting bits one at
///   a time from the top, ask eight halving questions — is the top
///   half empty? then the next quarter? — and shift the surviving
///   bits up as each answer lands. Eight comparisons replace up
///   to 256 loop iterations, and the cost stops depending on how
///   small the input is.

/// @notice The straightforward implementation: walk down from the
///   top bit until a set bit is found. Correct and easy to trust,
///   but a small input pays for every empty bit above it — the
///   answer itself is the loop count, so clz(1) is the most
///   expensive input of all, 256 iterations to report 255.
contract LeadingZerosNaive is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 x = abi.decode(input, (uint256));
        for (uint256 i = 0; i < 256; ++i) {
            if ((x >> (255 - i)) & 1 == 1) {
                return abi.encode(i);
            }
        }
        return abi.encode(uint256(256));
    }
}

/// @notice The golfed implementation: eight halving questions.
///   Each stage asks whether the top `s` bits of the (already
///   shifted) word are all zero; if so, those `s` zeros are
///   counted and the word shifts up by `s`, bringing the next
///   block to the top. The block sizes halve — 128, 64, 32, 16,
///   8, 4, 2, 1 — so after the last stage the highest set bit
///   sits at the very top and the accumulated count is exact.
///   Zero is handled first: it would shift forever and never
///   produce a set bit, and its count is 256 by convention.
contract LeadingZerosOptimized is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 x = abi.decode(input, (uint256));
        if (x == 0) return abi.encode(uint256(256));
        uint256 count = 0;
        if (x < (uint256(1) << 128)) {
            count += 128;
            x <<= 128;
        }
        if (x < (uint256(1) << 192)) {
            count += 64;
            x <<= 64;
        }
        if (x < (uint256(1) << 224)) {
            count += 32;
            x <<= 32;
        }
        if (x < (uint256(1) << 240)) {
            count += 16;
            x <<= 16;
        }
        if (x < (uint256(1) << 248)) {
            count += 8;
            x <<= 8;
        }
        if (x < (uint256(1) << 252)) {
            count += 4;
            x <<= 4;
        }
        if (x < (uint256(1) << 254)) {
            count += 2;
            x <<= 2;
        }
        if (x < (uint256(1) << 255)) {
            count += 1;
        }
        return abi.encode(count);
    }
}
