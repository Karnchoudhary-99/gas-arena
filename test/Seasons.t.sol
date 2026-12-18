// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {ISolution} from "../src/ISolution.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";

/// @dev Correct SumArray answer, but burns extra gas first so tests
///   can place it deterministically below the naive solution.
contract SeasonSlowSolution is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 acc = 0;
        for (uint256 i = 0; i < 2_000; ++i) {
            acc += i;
        }
        uint256[] memory values = abi.decode(input, (uint256[]));
        uint256 sum = 0;
        for (uint256 i = 0; i < values.length; ++i) {
            sum += values[i];
        }
        // acc is folded in multiplied by zero: the loop must run,
        // the answer must not change.
        return abi.encode(sum + acc * 0);
    }
}

contract SeasonsTest is Test {
    Arena internal arena;
    SumArrayNaive internal naive;
    SumArrayOptimized internal optimized;
    SeasonSlowSolution internal slow;
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal carol = makeAddr("carol");
    address internal dave = makeAddr("dave");

    function setUp() public {
        arena = new Arena();
        naive = new SumArrayNaive();
        optimized = new SumArrayOptimized();
        slow = new SeasonSlowSolution();
    }

    function _vectors() internal view returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[] memory a = new uint256[](3);
        a[0] = 1;
        a[1] = 2;
        a[2] = 3;
        inputs = new bytes[](1);
        inputs[0] = abi.encode(a);
        expected = new bytes32[](1);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
    }

    /// @dev A free SumArray challenge created by this contract (the
    ///   season creator in these tests) with the given deadline.
    function _challenge(uint256 deadline) internal returns (uint256 challengeId) {
        (bytes[] memory inputs, bytes32[] memory expected) = _vectors();
        challengeId = arena.createChallenge("Sum the array", inputs, expected, 1_000_000, deadline);
    }

    function _season() internal returns (uint256 seasonId) {
        seasonId = arena.createSeason("Season 1", block.timestamp + 30 days);
    }

    /// @dev Season with one attached challenge ending in a day.
    function _seasonChallenge() internal returns (uint256 seasonId, uint256 challengeId) {
        seasonId = _season();
        challengeId = _challenge(block.timestamp + 1 days);
        arena.attachToSeason(seasonId, challengeId);
    }

    function testCreateSeasonReadsBack() public {
        uint256 endsAt = block.timestamp + 30 days;
        vm.expectEmit(true, true, false, true);
        emit Arena.SeasonCreated(0, address(this), "Season 1", endsAt);
        uint256 seasonId = arena.createSeason("Season 1", endsAt);

        assertEq(seasonId, 0);
        assertEq(arena.seasonCount(), 1);
        (address creator, string memory title, uint256 readEndsAt, uint256 challenges, uint256 players) =
            arena.getSeason(seasonId);
        assertEq(creator, address(this));
        assertEq(title, "Season 1");
        assertEq(readEndsAt, endsAt);
        assertEq(challenges, 0);
        assertEq(players, 0);

        // Ids are sequential, like challenge ids.
        assertEq(arena.createSeason("Season 2", endsAt), 1);
        assertEq(arena.seasonCount(), 2);
    }

    function testCreateSeasonValidation() public {
        vm.expectRevert(Arena.EmptyTitle.selector);
        arena.createSeason("", block.timestamp + 1 days);

        string memory longTitle = new string(129);
        vm.expectRevert(Arena.TitleTooLong.selector);
        arena.createSeason(longTitle, block.timestamp + 1 days);

        vm.expectRevert(Arena.SeasonEndInPast.selector);
        arena.createSeason("Season 1", block.timestamp);

        vm.expectRevert(Arena.SeasonEndInPast.selector);
        arena.createSeason("Season 1", block.timestamp - 1);
    }

    function testUnknownSeasonReverts() public {
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownSeason.selector, 0));
        arena.getSeason(0);

        _season();
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownSeason.selector, 1));
        arena.getSeason(1);
    }

    function testAttachReadsBack() public {
        uint256 seasonId = _season();
        uint256 first = _challenge(block.timestamp + 1 days);
        uint256 second = _challenge(block.timestamp + 2 days);

        (bool inSeason, uint256 readSeason) = arena.seasonOfChallenge(first);
        assertFalse(inSeason);
        assertEq(readSeason, 0);

        vm.expectEmit(true, true, false, true);
        emit Arena.ChallengeAttachedToSeason(seasonId, first);
        arena.attachToSeason(seasonId, first);
        arena.attachToSeason(seasonId, second);

        (inSeason, readSeason) = arena.seasonOfChallenge(second);
        assertTrue(inSeason);
        assertEq(readSeason, seasonId);

        (,,, uint256 challenges,) = arena.getSeason(seasonId);
        assertEq(challenges, 2);

        uint256[] memory page = arena.getSeasonChallenges(seasonId, 0, 10);
        assertEq(page.length, 2);
        assertEq(page[0], first);
        assertEq(page[1], second);
        // Paging: past the end is an empty page, not a revert.
        assertEq(arena.getSeasonChallenges(seasonId, 2, 10).length, 0);
        assertEq(arena.getSeasonChallenges(seasonId, 1, 1)[0], second);
    }

    function testAttachRequiresBothCreators() public {
        uint256 seasonId = _season();
        uint256 challengeId = _challenge(block.timestamp + 1 days);

        // Alice owns neither: the season check fires first.
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Arena.NotSeasonCreator.selector, seasonId));
        arena.attachToSeason(seasonId, challengeId);

        // Alice's own season cannot draft this contract's challenge.
        vm.prank(alice);
        uint256 aliceSeason = arena.createSeason("Alice season", block.timestamp + 30 days);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Arena.NotChallengeCreator.selector, challengeId));
        arena.attachToSeason(aliceSeason, challengeId);
    }

    function testAttachRejectsSecondSeasonAndScoredChallenge() public {
        (uint256 seasonId, uint256 challengeId) = _seasonChallenge();
        uint256 otherSeason = arena.createSeason("Season 2", block.timestamp + 30 days);

        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeAlreadyInSeason.selector, challengeId));
        arena.attachToSeason(otherSeason, challengeId);
        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeAlreadyInSeason.selector, challengeId));
        arena.attachToSeason(seasonId, challengeId);

        // Once anyone has scored, the stakes can no longer change.
        uint256 scored = _challenge(block.timestamp + 1 days);
        vm.prank(alice);
        arena.submit(scored, address(naive));
        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeHasSubmissions.selector, scored));
        arena.attachToSeason(seasonId, scored);
    }

    function testAttachWindowRules() public {
        uint256 seasonId = arena.createSeason("Short season", block.timestamp + 7 days);

        // Deadline after the season ends: the series would settle late.
        uint256 late = _challenge(block.timestamp + 8 days);
        vm.expectRevert(abi.encodeWithSelector(Arena.DeadlineAfterSeasonEnd.selector, late));
        arena.attachToSeason(seasonId, late);

        // Deadline exactly at the season end is inside the window.
        uint256 exact = _challenge(block.timestamp + 7 days);
        arena.attachToSeason(seasonId, exact);

        // After the season ends nothing more can be attached.
        uint256 another = _challenge(block.timestamp + 7 days);
        vm.warp(block.timestamp + 7 days + 1);
        vm.expectRevert(abi.encodeWithSelector(Arena.SeasonEnded.selector, seasonId));
        arena.attachToSeason(seasonId, another);
    }

    function testAttachSeasonFull() public {
        uint256 seasonId = _season();
        for (uint256 i = 0; i < arena.MAX_SEASON_CHALLENGES(); ++i) {
            arena.attachToSeason(seasonId, _challenge(block.timestamp + 1 days));
        }
        uint256 extra = _challenge(block.timestamp + 1 days);
        vm.expectRevert(abi.encodeWithSelector(Arena.SeasonFull.selector, seasonId));
        arena.attachToSeason(seasonId, extra);
    }

    function testAttachUnknownIdsRevert() public {
        uint256 seasonId = _season();
        uint256 challengeId = _challenge(block.timestamp + 1 days);

        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownSeason.selector, 99));
        arena.attachToSeason(99, challengeId);
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownChallenge.selector, 99));
        arena.attachToSeason(seasonId, 99);
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownChallenge.selector, 99));
        arena.seasonOfChallenge(99);
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownSeason.selector, 99));
        arena.getSeasonChallenges(99, 0, 10);
    }

    function testPointsTable() public view {
        uint256[10] memory expected = [uint256(25), 18, 15, 12, 10, 8, 6, 4, 2, 1];
        for (uint256 rank = 1; rank <= 10; ++rank) {
            assertEq(arena.pointsForRank(rank), expected[rank - 1]);
        }
        // Beyond the points ranks, and rank 0 (never scored): zero.
        assertEq(arena.pointsForRank(11), 0);
        assertEq(arena.pointsForRank(100), 0);
        assertEq(arena.pointsForRank(0), 0);
        // Strictly decreasing: every place gained is worth points.
        for (uint256 rank = 1; rank < 10; ++rank) {
            assertGt(arena.pointsForRank(rank), arena.pointsForRank(rank + 1));
        }
    }

    function testSeasonPlayerRegistry() public {
        (uint256 seasonId, uint256 challengeId) = _seasonChallenge();
        uint256 second = _challenge(block.timestamp + 2 days);
        arena.attachToSeason(seasonId, second);

        assertEq(arena.seasonPlayerCount(seasonId), 0);
        vm.prank(alice);
        arena.submit(challengeId, address(naive));
        vm.prank(bob);
        arena.submit(challengeId, address(optimized));
        // Improvements and other season challenges never re-register.
        vm.prank(alice);
        arena.submit(challengeId, address(optimized));
        vm.prank(alice);
        arena.submit(second, address(naive));
        vm.prank(carol);
        arena.submit(second, address(slow));

        assertEq(arena.seasonPlayerCount(seasonId), 3);
        (,,,, uint256 players) = arena.getSeason(seasonId);
        assertEq(players, 3);
        address[] memory page = arena.getSeasonPlayers(seasonId, 0, 10);
        assertEq(page.length, 3);
        assertEq(page[0], alice);
        assertEq(page[1], bob);
        assertEq(page[2], carol);
        assertEq(arena.getSeasonPlayers(seasonId, 3, 10).length, 0);

        // A challenge outside the season registers nobody anywhere.
        uint256 outside = _challenge(block.timestamp + 1 days);
        vm.prank(dave);
        arena.submit(outside, address(naive));
        assertEq(arena.seasonPlayerCount(seasonId), 3);
    }

    function testSeasonPlayerViewsUnknownSeason() public {
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownSeason.selector, 7));
        arena.seasonPlayerCount(7);
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownSeason.selector, 7));
        arena.getSeasonPlayers(7, 0, 10);
    }

    function testPointsAwardedAtFinalize() public {
        (uint256 seasonId, uint256 challengeId) = _seasonChallenge();
        // bob optimized < alice naive < carol slow: ranks 1/2/3.
        vm.prank(alice);
        arena.submit(challengeId, address(naive));
        vm.prank(bob);
        arena.submit(challengeId, address(optimized));
        vm.prank(carol);
        arena.submit(challengeId, address(slow));

        // Nothing before settlement: standings never move early.
        assertEq(arena.seasonPointsOf(seasonId, bob), 0);

        vm.warp(block.timestamp + 1 days + 1);
        vm.expectEmit(true, true, true, true);
        emit Arena.SeasonPointsAwarded(seasonId, challengeId, bob, 1, 25);
        arena.finalize(challengeId);

        assertEq(arena.seasonPointsOf(seasonId, bob), 25);
        assertEq(arena.seasonPointsOf(seasonId, alice), 18);
        assertEq(arena.seasonPointsOf(seasonId, carol), 15);
        assertEq(arena.seasonWinsOf(seasonId, bob), 1);
        assertEq(arena.seasonWinsOf(seasonId, alice), 0);

        // Finalize is once-only, so points can never double-award.
        vm.expectRevert(abi.encodeWithSelector(Arena.AlreadyFinalized.selector, challengeId));
        arena.finalize(challengeId);
        assertEq(arena.seasonPointsOf(seasonId, bob), 25);
    }

    function testPointsAccumulateAcrossChallenges() public {
        (uint256 seasonId, uint256 first) = _seasonChallenge();
        uint256 second = _challenge(block.timestamp + 2 days);
        arena.attachToSeason(seasonId, second);

        // Challenge 1: bob wins, alice second. Challenge 2: alice
        // wins, bob second. Tied on points and wins afterwards.
        vm.prank(bob);
        arena.submit(first, address(optimized));
        vm.prank(alice);
        arena.submit(first, address(naive));
        vm.prank(alice);
        arena.submit(second, address(optimized));
        vm.prank(bob);
        arena.submit(second, address(naive));

        vm.warp(block.timestamp + 2 days + 1);
        arena.finalize(first);
        arena.finalize(second);

        assertEq(arena.seasonPointsOf(seasonId, alice), 43);
        assertEq(arena.seasonPointsOf(seasonId, bob), 43);
        assertEq(arena.seasonWinsOf(seasonId, alice), 1);
        assertEq(arena.seasonWinsOf(seasonId, bob), 1);
    }

    function testPointsStopAtRankTen() public {
        (uint256 seasonId, uint256 challengeId) = _seasonChallenge();
        // Twelve players, identical solution: earliest best ranks
        // first, so submission order is the finishing order.
        address[] memory players = new address[](12);
        for (uint256 i = 0; i < 12; ++i) {
            players[i] = makeAddr(string(abi.encodePacked("player", i)));
            vm.prank(players[i]);
            arena.submit(challengeId, address(naive));
        }
        vm.warp(block.timestamp + 1 days + 1);
        arena.finalize(challengeId);

        assertEq(arena.seasonPointsOf(seasonId, players[0]), 25);
        assertEq(arena.seasonPointsOf(seasonId, players[9]), 1);
        assertEq(arena.seasonPointsOf(seasonId, players[10]), 0);
        assertEq(arena.seasonPointsOf(seasonId, players[11]), 0);
        // Everyone is registered, points or not.
        assertEq(arena.seasonPlayerCount(seasonId), 12);
    }

    function testNoSeasonNoPointsAndEmptyChallenge() public {
        uint256 seasonId = _season();
        // A challenge outside any season finalizes without points.
        uint256 outside = _challenge(block.timestamp + 1 days);
        vm.prank(alice);
        arena.submit(outside, address(optimized));
        // A season challenge nobody entered finalizes cleanly too.
        uint256 empty = _challenge(block.timestamp + 1 days);
        arena.attachToSeason(seasonId, empty);

        vm.warp(block.timestamp + 1 days + 1);
        arena.finalize(outside);
        arena.finalize(empty);
        assertEq(arena.seasonPointsOf(seasonId, alice), 0);
        assertEq(arena.seasonPlayerCount(seasonId), 0);
    }

    function testStandingsOrderAndPaging() public {
        (uint256 seasonId, uint256 challengeId) = _seasonChallenge();
        vm.prank(carol);
        arena.submit(challengeId, address(slow));
        vm.prank(alice);
        arena.submit(challengeId, address(naive));
        vm.prank(bob);
        arena.submit(challengeId, address(optimized));
        vm.warp(block.timestamp + 1 days + 1);
        arena.finalize(challengeId);

        (address[] memory players, uint256[] memory points, uint256[] memory wins) =
            arena.seasonStandings(seasonId, 0, 10);
        assertEq(players.length, 3);
        assertEq(players[0], bob);
        assertEq(points[0], 25);
        assertEq(wins[0], 1);
        assertEq(players[1], alice);
        assertEq(points[1], 18);
        assertEq(players[2], carol);
        assertEq(points[2], 15);

        // Top-N and later pages slice the same order.
        (address[] memory top,,) = arena.seasonStandings(seasonId, 0, 1);
        assertEq(top.length, 1);
        assertEq(top[0], bob);
        (address[] memory rest,,) = arena.seasonStandings(seasonId, 1, 10);
        assertEq(rest.length, 2);
        assertEq(rest[0], alice);
        (address[] memory empty,,) = arena.seasonStandings(seasonId, 3, 10);
        assertEq(empty.length, 0);
    }

    function testStandingsWinsBreakPointsTie() public {
        (uint256 seasonId, uint256 first) = _seasonChallenge();
        uint256 second = _challenge(block.timestamp + 2 days);
        arena.attachToSeason(seasonId, second);

        // bob registers first, so registry order alone would rank
        // him ahead. Challenge 1: alice wins (25), bob second (18).
        vm.prank(bob);
        arena.submit(first, address(naive));
        vm.prank(alice);
        arena.submit(first, address(optimized));
        // Challenge 2: bob third (15), alice sixth (8). Both end on
        // 33 points; alice's win must break the tie her way.
        address f1 = makeAddr("f1");
        address f2 = makeAddr("f2");
        address f3 = makeAddr("f3");
        address f4 = makeAddr("f4");
        vm.prank(f1);
        arena.submit(second, address(optimized));
        vm.prank(f2);
        arena.submit(second, address(optimized));
        vm.prank(bob);
        arena.submit(second, address(naive));
        vm.prank(f3);
        arena.submit(second, address(naive));
        vm.prank(f4);
        arena.submit(second, address(naive));
        vm.prank(alice);
        arena.submit(second, address(slow));

        vm.warp(block.timestamp + 2 days + 1);
        arena.finalize(first);
        arena.finalize(second);
        assertEq(arena.seasonPointsOf(seasonId, alice), 33);
        assertEq(arena.seasonPointsOf(seasonId, bob), 33);

        (address[] memory players,,) = arena.seasonStandings(seasonId, 0, 10);
        // 33 points beats f1's 25; between the tied pair, alice's
        // win outranks bob's earlier registration.
        assertEq(players[0], alice);
        assertEq(players[1], bob);
        assertEq(players[2], f1);
    }

    function testStandingsRegistryBreaksFullTie() public {
        (uint256 seasonId, uint256 first) = _seasonChallenge();
        uint256 second = _challenge(block.timestamp + 2 days);
        arena.attachToSeason(seasonId, second);
        // Mirror results: 43 points and 1 win each. bob scored in
        // the season first, so he stands ahead.
        vm.prank(bob);
        arena.submit(first, address(optimized));
        vm.prank(alice);
        arena.submit(first, address(naive));
        vm.prank(alice);
        arena.submit(second, address(optimized));
        vm.prank(bob);
        arena.submit(second, address(naive));
        vm.warp(block.timestamp + 2 days + 1);
        arena.finalize(first);
        arena.finalize(second);

        (address[] memory players, uint256[] memory points,) = arena.seasonStandings(seasonId, 0, 10);
        assertEq(players[0], bob);
        assertEq(players[1], alice);
        assertEq(points[0], 43);
        assertEq(points[1], 43);
    }

    function testStandingsIncludeZeroPointPlayers() public {
        (uint256 seasonId, uint256 challengeId) = _seasonChallenge();
        vm.prank(alice);
        arena.submit(challengeId, address(optimized));
        // Scored, but the challenge has not finalized: no points
        // yet, still on the board.
        (address[] memory players, uint256[] memory points,) = arena.seasonStandings(seasonId, 0, 10);
        assertEq(players.length, 1);
        assertEq(players[0], alice);
        assertEq(points[0], 0);

        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownSeason.selector, 42));
        arena.seasonStandings(42, 0, 10);
    }

    function testSeasonRankOf() public {
        (uint256 seasonId, uint256 challengeId) = _seasonChallenge();
        vm.prank(carol);
        arena.submit(challengeId, address(slow));
        vm.prank(alice);
        arena.submit(challengeId, address(naive));
        vm.prank(bob);
        arena.submit(challengeId, address(optimized));
        vm.warp(block.timestamp + 1 days + 1);
        arena.finalize(challengeId);

        (uint256 rank, uint256 points, uint256 wins, uint256 gap) = arena.seasonRankOf(seasonId, bob);
        assertEq(rank, 1);
        assertEq(points, 25);
        assertEq(wins, 1);
        assertEq(gap, 0);

        (rank, points, wins, gap) = arena.seasonRankOf(seasonId, alice);
        assertEq(rank, 2);
        assertEq(points, 18);
        assertEq(wins, 0);
        assertEq(gap, 7);

        (rank, points,, gap) = arena.seasonRankOf(seasonId, carol);
        assertEq(rank, 3);
        assertEq(points, 15);
        assertEq(gap, 10);

        // Never scored in this season: rank 0, everything zero.
        (rank, points, wins, gap) = arena.seasonRankOf(seasonId, dave);
        assertEq(rank, 0);
        assertEq(points, 0);
        assertEq(wins, 0);
        assertEq(gap, 0);

        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownSeason.selector, 42));
        arena.seasonRankOf(42, alice);
    }

    function testSeasonRankOfAgreesWithStandings() public {
        (uint256 seasonId, uint256 first) = _seasonChallenge();
        uint256 second = _challenge(block.timestamp + 2 days);
        arena.attachToSeason(seasonId, second);
        vm.prank(bob);
        arena.submit(first, address(naive));
        vm.prank(alice);
        arena.submit(first, address(optimized));
        vm.prank(carol);
        arena.submit(second, address(optimized));
        vm.prank(alice);
        arena.submit(second, address(slow));
        vm.prank(dave);
        arena.submit(second, address(naive));
        vm.warp(block.timestamp + 2 days + 1);
        arena.finalize(first);
        arena.finalize(second);

        (address[] memory players,,) = arena.seasonStandings(seasonId, 0, 10);
        for (uint256 i = 0; i < players.length; ++i) {
            (uint256 rank,,,) = arena.seasonRankOf(seasonId, players[i]);
            assertEq(rank, i + 1);
        }
    }

    function testSeasonChampionLifecycle() public {
        uint256 seasonId = arena.createSeason("Season 1", block.timestamp + 7 days);
        uint256 first = _challenge(block.timestamp + 1 days);
        uint256 second = _challenge(block.timestamp + 7 days);
        arena.attachToSeason(seasonId, first);
        arena.attachToSeason(seasonId, second);
        vm.prank(bob);
        arena.submit(first, address(optimized));
        vm.prank(alice);
        arena.submit(first, address(naive));

        // Mid-season: provisional leader, not decided.
        (address champion, uint256 points, bool decided) = arena.seasonChampion(seasonId);
        assertEq(champion, bob);
        assertEq(points, 0);
        assertFalse(decided);

        vm.warp(block.timestamp + 1 days + 1);
        arena.finalize(first);
        (champion, points, decided) = arena.seasonChampion(seasonId);
        assertEq(champion, bob);
        assertEq(points, 25);
        assertFalse(decided);

        // Season over but second challenge unfinalized: its points
        // could still move the board, so still not decided.
        vm.warp(block.timestamp + 7 days);
        (,, decided) = arena.seasonChampion(seasonId);
        assertFalse(decided);

        arena.finalize(second);
        (champion, points, decided) = arena.seasonChampion(seasonId);
        assertEq(champion, bob);
        assertEq(points, 25);
        assertTrue(decided);
    }

    function testSeasonChampionEmptySeason() public {
        uint256 seasonId = arena.createSeason("Empty", block.timestamp + 7 days);
        (address champion, uint256 points, bool decided) = arena.seasonChampion(seasonId);
        assertEq(champion, address(0));
        assertEq(points, 0);
        assertFalse(decided);

        vm.warp(block.timestamp + 7 days + 1);
        (champion,, decided) = arena.seasonChampion(seasonId);
        assertEq(champion, address(0));
        assertTrue(decided);

        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownSeason.selector, 42));
        arena.seasonChampion(42);
    }

    /// @dev Any field size: standings come out sorted, the points
    ///   handed out sum to exactly the table for the scoring ranks,
    ///   and every player's rankOf agrees with their board position.
    function testFuzzStandingsSortedAndPointsConserved(uint256 playerCount) public {
        playerCount = bound(playerCount, 1, 14);
        (uint256 seasonId, uint256 challengeId) = _seasonChallenge();
        for (uint256 i = 0; i < playerCount; ++i) {
            vm.prank(address(uint160(0xA000 + i)));
            arena.submit(challengeId, address(naive));
        }
        vm.warp(block.timestamp + 1 days + 1);
        arena.finalize(challengeId);

        (address[] memory players, uint256[] memory points,) = arena.seasonStandings(seasonId, 0, 100);
        assertEq(players.length, playerCount);
        uint256 expectedTotal = 0;
        uint256 scoring = playerCount < 10 ? playerCount : 10;
        for (uint256 rank = 1; rank <= scoring; ++rank) {
            expectedTotal += arena.pointsForRank(rank);
        }
        uint256 total = 0;
        for (uint256 i = 0; i < players.length; ++i) {
            total += points[i];
            if (i > 0) assertGe(points[i - 1], points[i]);
            (uint256 rank,,,) = arena.seasonRankOf(seasonId, players[i]);
            assertEq(rank, i + 1);
        }
        assertEq(total, expectedTotal);
        (address champion,, bool decided) = arena.seasonChampion(seasonId);
        assertEq(champion, players[0]);
        assertFalse(decided); // season window still running
    }
}
