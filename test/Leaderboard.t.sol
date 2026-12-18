// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";

/// @notice Player registry, submission history, leaderboard and rank
///   views. Scores come from the real SumArray solutions: the naive
///   one is always slower than the optimized one on the same vectors,
///   which gives tests a reliable better/worse pair without mocks.
contract LeaderboardTest is Test {
    Arena internal arena;
    SumArrayNaive internal naive;
    SumArrayOptimized internal optimized;
    uint256 internal challengeId;
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal carol = makeAddr("carol");

    function setUp() public {
        arena = new Arena();
        naive = new SumArrayNaive();
        optimized = new SumArrayOptimized();

        uint256[] memory a = new uint256[](3);
        a[0] = 1;
        a[1] = 2;
        a[2] = 3;
        uint256[] memory b = new uint256[](5);
        for (uint256 i = 0; i < 5; ++i) {
            b[i] = (i + 1) * 10;
        }
        bytes[] memory inputs = new bytes[](2);
        inputs[0] = abi.encode(a);
        inputs[1] = abi.encode(b);
        bytes32[] memory expected = new bytes32[](2);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
        expected[1] = arena.expectedHash(abi.encode(uint256(150)));
        challengeId = arena.createChallenge("Sum the array", inputs, expected, 200_000, block.timestamp + 1 days);
    }

    function _submitAs(address player, address solution) internal returns (uint256) {
        vm.prank(player);
        return arena.submit(challengeId, solution);
    }

    function testRegistryRecordsFirstSubmissionOrderOnce() public {
        assertEq(arena.playerCount(challengeId), 0);
        _submitAs(bob, address(naive));
        _submitAs(alice, address(optimized));
        // Resubmissions never duplicate a registry entry.
        _submitAs(bob, address(optimized));
        _submitAs(alice, address(naive));
        assertEq(arena.playerCount(challengeId), 2);
        address[] memory players = arena.getPlayers(challengeId, 0, 10);
        assertEq(players.length, 2);
        assertEq(players[0], bob);
        assertEq(players[1], alice);
    }

    function testGetPlayersPaging() public {
        _submitAs(alice, address(naive));
        _submitAs(bob, address(naive));
        _submitAs(carol, address(naive));

        address[] memory first = arena.getPlayers(challengeId, 0, 2);
        assertEq(first.length, 2);
        assertEq(first[0], alice);
        assertEq(first[1], bob);

        address[] memory rest = arena.getPlayers(challengeId, 2, 2);
        assertEq(rest.length, 1);
        assertEq(rest[0], carol);

        // Past-the-end offset and zero limit page to empty, not revert.
        assertEq(arena.getPlayers(challengeId, 3, 2).length, 0);
        assertEq(arena.getPlayers(challengeId, 0, 0).length, 0);
        // Oversized limits clamp instead of reverting.
        assertEq(arena.getPlayers(challengeId, 0, 10_000).length, 3);
    }

    function testRegistryViewsRejectUnknownChallenge() public {
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownChallenge.selector, 99));
        arena.playerCount(99);
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownChallenge.selector, 99));
        arena.getPlayers(99, 0, 10);
    }
}
