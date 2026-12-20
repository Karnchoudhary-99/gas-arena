// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {Submission} from "../src/ArenaTypes.sol";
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

    function testHistoryRecordsEveryScoredSubmission() public {
        uint256 aliceNaive = _submitAs(alice, address(naive));
        vm.warp(block.timestamp + 1 hours);
        uint256 bobOptimized = _submitAs(bob, address(optimized));
        uint256 aliceWorse = _submitAs(alice, address(naive));

        assertEq(arena.historyCount(challengeId), 3);
        (,,,,,,, uint256 submissions) = arena.getChallenge(challengeId);
        assertEq(submissions, 3);

        Submission memory first = arena.getSubmission(challengeId, 0);
        assertEq(first.player, alice);
        assertEq(first.solution, address(naive));
        assertEq(first.score, aliceNaive);
        assertTrue(first.personalBest);
        assertTrue(first.newLeader);

        Submission memory second = arena.getSubmission(challengeId, 1);
        assertEq(second.player, bob);
        assertEq(second.score, bobOptimized);
        assertEq(second.timestamp, uint64(block.timestamp));
        assertTrue(second.personalBest);
        assertTrue(second.newLeader);

        // A worse resubmission is recorded honestly: neither a
        // personal best nor a new leader, and bestOf is untouched.
        Submission memory third = arena.getSubmission(challengeId, 2);
        assertEq(third.score, aliceWorse);
        assertFalse(third.personalBest);
        assertFalse(third.newLeader);
        assertEq(arena.bestOf(challengeId, alice), aliceNaive);
    }

    function testGetHistoryPaging() public {
        _submitAs(alice, address(naive));
        _submitAs(bob, address(naive));
        _submitAs(carol, address(optimized));

        Submission[] memory page = arena.getHistory(challengeId, 1, 10);
        assertEq(page.length, 2);
        assertEq(page[0].player, bob);
        assertEq(page[1].player, carol);
        assertEq(arena.getHistory(challengeId, 3, 10).length, 0);
        assertEq(arena.getHistory(challengeId, 0, 0).length, 0);
    }

    function testHistoryViewsRejectUnknownChallenge() public {
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownChallenge.selector, 99));
        arena.historyCount(99);
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownChallenge.selector, 99));
        arena.getHistory(99, 0, 10);
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownChallenge.selector, 99));
        arena.getSubmission(99, 0);
    }

    function testLeaderboardRanksByBestScore() public {
        uint256 aliceScore = _submitAs(alice, address(naive));
        uint256 bobScore = _submitAs(bob, address(optimized));
        uint256 carolScore = _submitAs(carol, address(naive));
        assertLt(bobScore, aliceScore);
        // Same solution, same vectors: identical scores, so alice and
        // carol tie and the earlier best (alice) ranks first.
        assertEq(carolScore, aliceScore);

        (address[] memory players, uint256[] memory scores) = arena.leaderboard(challengeId, 0, 10);
        assertEq(players.length, 3);
        assertEq(players[0], bob);
        assertEq(scores[0], bobScore);
        assertEq(players[1], alice);
        assertEq(scores[1], aliceScore);
        assertEq(players[2], carol);
        assertEq(scores[2], carolScore);
        // The board's head is the stored leader.
        (,,,,, address leader, uint256 bestScore,) = arena.getChallenge(challengeId);
        assertEq(leader, players[0]);
        assertEq(bestScore, scores[0]);
    }

    function testLeaderboardTopNAndPaging() public {
        _submitAs(alice, address(naive));
        _submitAs(bob, address(optimized));
        _submitAs(carol, address(naive));

        (address[] memory top, uint256[] memory topScores) = arena.leaderboard(challengeId, 0, 1);
        assertEq(top.length, 1);
        assertEq(top[0], bob);
        assertEq(topScores[0], arena.bestOf(challengeId, bob));

        (address[] memory rest,) = arena.leaderboard(challengeId, 1, 10);
        assertEq(rest.length, 2);
        assertEq(rest[0], alice);
        assertEq(rest[1], carol);

        (address[] memory empty, uint256[] memory emptyScores) = arena.leaderboard(challengeId, 3, 10);
        assertEq(empty.length, 0);
        assertEq(emptyScores.length, 0);
    }

    function testLeaderboardReordersOnImprovement() public {
        _submitAs(alice, address(naive));
        _submitAs(bob, address(naive));
        // Bob improves to the optimized score and takes the top; his
        // tie-break sequence moves to the improving submission.
        _submitAs(bob, address(optimized));
        (address[] memory players,) = arena.leaderboard(challengeId, 0, 10);
        assertEq(players[0], bob);
        assertEq(players[1], alice);

        // Alice matches bob's score later: bob keeps the top on the
        // earlier-best tie-break, and stays the stored leader.
        _submitAs(alice, address(optimized));
        (players,) = arena.leaderboard(challengeId, 0, 10);
        assertEq(players[0], bob);
        assertEq(players[1], alice);
        (,,,,, address leader,,) = arena.getChallenge(challengeId);
        assertEq(leader, bob);
    }

    function testLeaderboardEmptyChallenge() public {
        (address[] memory players, uint256[] memory scores) = arena.leaderboard(challengeId, 0, 10);
        assertEq(players.length, 0);
        assertEq(scores.length, 0);
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownChallenge.selector, 99));
        arena.leaderboard(99, 0, 10);
    }

    function testRankOfStandingAndGap() public {
        uint256 aliceScore = _submitAs(alice, address(naive));
        uint256 bobScore = _submitAs(bob, address(optimized));
        _submitAs(carol, address(naive));

        (uint256 rank, uint256 score, uint256 gap) = arena.rankOf(challengeId, bob);
        assertEq(rank, 1);
        assertEq(score, bobScore);
        assertEq(gap, 0);

        (rank, score, gap) = arena.rankOf(challengeId, alice);
        assertEq(rank, 2);
        assertEq(score, aliceScore);
        assertEq(gap, aliceScore - bobScore);

        // Carol ties alice but set her best later, so she ranks third
        // with the same gap.
        (rank, score, gap) = arena.rankOf(challengeId, carol);
        assertEq(rank, 3);
        assertEq(score, aliceScore);
        assertEq(gap, aliceScore - bobScore);
    }

    function testRankOfUnscoredPlayer() public {
        _submitAs(alice, address(naive));
        (uint256 rank, uint256 score, uint256 gap) = arena.rankOf(challengeId, carol);
        assertEq(rank, 0);
        assertEq(score, 0);
        assertEq(gap, 0);
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownChallenge.selector, 99));
        arena.rankOf(99, alice);
    }

    /// @dev Whatever order a crowd submits in, the board comes back
    ///   sorted, every rankOf agrees with the board position, and
    ///   history holds exactly one entry per submission.
    function testFuzzLeaderboardSortedAndRanksAgree(uint256 seed) public {
        uint256 crowd = 12;
        uint256 submissions = 0;
        for (uint256 i = 0; i < crowd; ++i) {
            address player = address(uint160(0xA000 + i));
            bool optimizedRun = (seed >> i) & 1 == 1;
            _submitAs(player, optimizedRun ? address(optimized) : address(naive));
            ++submissions;
            // A quarter of the crowd also resubmits the other solution.
            if ((seed >> (32 + i)) & 3 == 0) {
                _submitAs(player, optimizedRun ? address(naive) : address(optimized));
                ++submissions;
            }
        }
        assertEq(arena.playerCount(challengeId), crowd);
        assertEq(arena.historyCount(challengeId), submissions);

        (address[] memory players, uint256[] memory scores) = arena.leaderboard(challengeId, 0, 100);
        assertEq(players.length, crowd);
        for (uint256 i = 0; i < crowd; ++i) {
            assertEq(scores[i], arena.bestOf(challengeId, players[i]));
            if (i > 0) assertLe(scores[i - 1], scores[i]);
            (uint256 rank, uint256 score,) = arena.rankOf(challengeId, players[i]);
            assertEq(rank, i + 1);
            assertEq(score, scores[i]);
        }
    }
}
