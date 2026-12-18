// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Script, console} from "forge-std/Script.sol";
import {Arena} from "../src/Arena.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";

/// @notice Local walkthrough: deploy the arena, register the SumArray
///   challenge, submit the naive and the golfed solution, and print
///   both scores. Simulation only unless run with --broadcast against
///   a local anvil:
///     forge script script/Demo.s.sol
contract Demo is Script {
    function run() external {
        Arena arena = new Arena();
        SumArrayNaive naive = new SumArrayNaive();
        SumArrayOptimized optimized = new SumArrayOptimized();

        uint256[] memory small = new uint256[](3);
        small[0] = 1;
        small[1] = 2;
        small[2] = 3;
        uint256[] memory large = new uint256[](64);
        uint256 largeSum = 0;
        for (uint256 i = 0; i < large.length; ++i) {
            large[i] = i + 1;
            largeSum += i + 1;
        }

        bytes[] memory inputs = new bytes[](2);
        inputs[0] = abi.encode(small);
        inputs[1] = abi.encode(large);
        bytes32[] memory expected = new bytes32[](2);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
        expected[1] = arena.expectedHash(abi.encode(largeSum));

        uint256 challengeId =
            arena.createChallenge("Sum the array", inputs, expected, 200_000, block.timestamp + 1 days);
        uint256 naiveScore = arena.submit(challengeId, address(naive));
        uint256 optimizedScore = arena.submit(challengeId, address(optimized));

        console.log("challenge", challengeId);
        console.log("naive score    ", naiveScore);
        console.log("optimized score", optimizedScore);
        console.log("gas saved      ", naiveScore - optimizedScore);
    }
}
