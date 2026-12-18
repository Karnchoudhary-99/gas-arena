// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Script, console} from "forge-std/Script.sol";
import {Arena} from "../src/Arena.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";

/// @notice Local walkthrough: deploy the arena, register the SumArray
///   challenge, have two players submit the naive and the golfed
///   solution, and print both scores plus the leaderboard and history
///   the arena recorded. Simulation only (it pranks the two players),
///   so run it without --broadcast:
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
        address alice = makeAddr("alice");
        address bob = makeAddr("bob");
        vm.prank(alice);
        uint256 naiveScore = arena.submit(challengeId, address(naive));
        vm.prank(bob);
        uint256 optimizedScore = arena.submit(challengeId, address(optimized));
        // Alice answers with the golfed solution too, tying bob's
        // score later — the board keeps bob first (earliest best).
        vm.prank(alice);
        arena.submit(challengeId, address(optimized));

        console.log("challenge", challengeId);
        console.log("naive score    ", naiveScore);
        console.log("optimized score", optimizedScore);
        console.log("gas saved      ", naiveScore - optimizedScore);
        console.log("players", arena.playerCount(challengeId));
        console.log("submissions in history", arena.historyCount(challengeId));

        _printBoard(arena, challengeId, alice);
    }

    /// @dev Separate frame: run() already holds enough locals that
    ///   the board arrays push it past the stack limit.
    function _printBoard(Arena arena, uint256 challengeId, address alice) internal view {
        (address[] memory players, uint256[] memory scores) = arena.leaderboard(challengeId, 0, 10);
        for (uint256 i = 0; i < players.length; ++i) {
            console.log("rank", i + 1);
            console.log("  player", players[i]);
            console.log("  score ", scores[i]);
        }
        (uint256 aliceRank,, uint256 aliceGap) = arena.rankOf(challengeId, alice);
        console.log("alice rank", aliceRank);
        console.log("alice gap to leader", aliceGap);
    }
}
