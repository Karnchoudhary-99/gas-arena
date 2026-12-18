// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ISolution} from "../ISolution.sol";

/// @title SumArray challenge solutions
/// @notice Example challenge: input is `abi.encode(uint256[] values)`,
///   output is `abi.encode(sum)`. Two solutions to the same task show
///   the gas gap the arena exists to measure.

/// @notice The straightforward implementation: decode to memory, loop
///   with checked arithmetic and bounds checks.
contract SumArrayNaive is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256[] memory values = abi.decode(input, (uint256[]));
        uint256 sum = 0;
        for (uint256 i = 0; i < values.length; ++i) {
            sum += values[i];
        }
        return abi.encode(sum);
    }
}

/// @notice The golfed implementation: read elements straight from
///   calldata (no memory copy), skip bounds checks by walking the
///   calldata pointer, and use unchecked arithmetic — the sum of a
///   test vector is the creator's responsibility to keep in range,
///   exactly the trade-off gas golfing is about.
contract SumArrayOptimized is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 sum;
        assembly {
            // input layout: [offset=0x20][length][elements...]
            let length := calldataload(add(input.offset, 0x20))
            let ptr := add(input.offset, 0x40)
            let end := add(ptr, mul(length, 0x20))
            for {} lt(ptr, end) { ptr := add(ptr, 0x20) } { sum := add(sum, calldataload(ptr)) }
        }
        return abi.encode(sum);
    }
}
