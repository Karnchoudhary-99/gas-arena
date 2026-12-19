// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ISolution} from "../ISolution.sol";

/// @title PopCount challenge solutions
/// @notice Example challenge: input is `abi.encode(uint256 value)`,
///   output is `abi.encode(count)` where count is the number of set
///   bits in value. The EVM has no POPCOUNT opcode, so this is the
///   classic bit-trick golf: a 256-iteration loop against a fixed
///   handful of SWAR (SIMD-within-a-register) operations.

/// @notice The straightforward implementation: test every bit.
contract PopCountNaive is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 value = abi.decode(input, (uint256));
        uint256 count = 0;
        for (uint256 i = 0; i < 256; ++i) {
            if ((value >> i) & 1 == 1) ++count;
        }
        return abi.encode(count);
    }
}

/// @notice The golfed implementation: SWAR population count. Adjacent
///   bit fields are summed in parallel — 1-bit fields into 2-bit,
///   2 into 4, 4 into 8 — then horizontal adds fold the byte counts
///   together. Constant time, no loop, no branches. The final mask
///   is 9 bits wide because a full word holds 256 set bits.
contract PopCountOptimized is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 x = abi.decode(input, (uint256));
        unchecked {
            x = x - ((x >> 1) & 0x5555555555555555555555555555555555555555555555555555555555555555);
            x = (x & 0x3333333333333333333333333333333333333333333333333333333333333333)
                + ((x >> 2) & 0x3333333333333333333333333333333333333333333333333333333333333333);
            x = (x + (x >> 4)) & 0x0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f;
            x += x >> 8;
            x += x >> 16;
            x += x >> 32;
            x += x >> 64;
            x += x >> 128;
        }
        return abi.encode(x & 0x1ff);
    }
}
