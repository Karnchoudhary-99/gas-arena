// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {SeasonCard} from "../src/ArenaTypes.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";

/// @notice Season cards: the one-call list rendering of a season.
///   A card must never disagree with the views it replaces —
///   getSeason, seasonStandings, seasonChampion — and its state
///   must track open -> awaiting settlement -> settled exactly
///   when the champion becomes decided.
contract SeasonCardsTest is Test {
    Arena internal arena;
    SumArrayNaive internal naive;
    SumArrayOptimized internal optimized;
    address internal creator = makeAddr("creator");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");

    function setUp() public {
        arena = new Arena();
        naive = new SumArrayNaive();
        optimized = new SumArrayOptimized();
        vm.deal(creator, 100 ether);
        vm.deal(alice, 10 ether);
        vm.deal(bob, 10 ether);
    }

    function _challenge(uint256 deadline) internal returns (uint256) {
        uint256[] memory a = new uint256[](3);
        a[0] = 1;
        a[1] = 2;
        a[2] = 3;
        bytes[] memory inputs = new bytes[](1);
        inputs[0] = abi.encode(a);
        bytes32[] memory expected = new bytes32[](1);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
        vm.prank(creator);
        return arena.createChallenge("Sum the array", inputs, expected, 200_000, deadline);
    }

    function _season(string memory title, uint256 endsAt) internal returns (uint256) {
        vm.prank(creator);
        return arena.createSeason(title, endsAt);
    }

    function _attach(uint256 seasonId, uint256 challengeId) internal {
        vm.prank(creator);
        arena.attachToSeason(seasonId, challengeId);
    }

    function testEmptySeasonCard() public {
        uint256 endsAt = block.timestamp + 7 days;
        uint256 id = _season("Season 1", endsAt);
        SeasonCard memory card = arena.seasonCard(id);
        assertEq(card.id, id);
        assertEq(card.creator, creator);
        assertEq(card.title, "Season 1");
        assertEq(card.endsAt, endsAt);
        assertEq(card.challenges, 0);
        assertEq(card.openChallenges, 0);
        assertEq(card.finalizedChallenges, 0);
        assertEq(card.players, 0);
        assertEq(card.leader, address(0), "nobody scored, no leader");
        assertEq(card.leaderPoints, 0);
        assertEq(card.state, 0, "open");

        // An empty season settles the moment it ends: nothing
        // can move a board with no challenges.
        vm.warp(endsAt + 1);
        card = arena.seasonCard(id);
        assertEq(card.state, 2, "settled");
        (address champion,, bool decided) = arena.seasonChampion(id);
        assertTrue(decided);
        assertEq(champion, address(0));
    }

    function testCardCountsAndProvisionalLeader() public {
        uint256 deadline = block.timestamp + 1 days;
        uint256 seasonId = _season("Season 1", deadline + 7 days);
        uint256 first = _challenge(deadline);
        uint256 second = _challenge(deadline + 1 days);
        _attach(seasonId, first);
        _attach(seasonId, second);

        vm.prank(alice);
        arena.submit(first, address(naive));
        SeasonCard memory card = arena.seasonCard(seasonId);
        assertEq(card.challenges, 2);
        assertEq(card.openChallenges, 2);
        assertEq(card.finalizedChallenges, 0);
        assertEq(card.players, 1);
        // Provisional leader: first scorer, zero points until a
        // challenge finalizes — same as seasonChampion reports.
        assertEq(card.leader, alice);
        assertEq(card.leaderPoints, 0);
        (address champion,, bool decided) = arena.seasonChampion(seasonId);
        assertEq(champion, alice);
        assertFalse(decided);
        assertEq(card.state, 0, "open");
    }

    function testCardLeaderTracksStandings() public {
        uint256 deadline = block.timestamp + 1 days;
        uint256 seasonId = _season("Season 1", deadline + 7 days);
        uint256 first = _challenge(deadline);
        uint256 second = _challenge(deadline);
        _attach(seasonId, first);
        _attach(seasonId, second);

        // Alice wins the first (25), bob second (18); bob wins
        // the second (25), alice second (18): tied 43-43 with a
        // win each, so first-score order keeps alice ahead.
        vm.prank(alice);
        arena.submit(first, address(optimized));
        vm.prank(bob);
        arena.submit(first, address(naive));
        vm.prank(bob);
        arena.submit(second, address(optimized));
        vm.prank(alice);
        arena.submit(second, address(naive));
        vm.warp(deadline + 1);
        arena.finalize(first);
        arena.finalize(second);

        SeasonCard memory card = arena.seasonCard(seasonId);
        assertEq(card.finalizedChallenges, 2);
        assertEq(card.openChallenges, 0);
        assertEq(card.players, 2);
        assertEq(card.leader, alice, "full tie keeps first scorer");
        assertEq(card.leaderPoints, 43);
        (address[] memory standings, uint256[] memory points,) = arena.seasonStandings(seasonId, 0, 1);
        assertEq(card.leader, standings[0], "card leader is standings top");
        assertEq(card.leaderPoints, points[0]);
        // Season itself has not ended: still open, not settled,
        // even with every challenge finalized.
        assertEq(card.state, 0, "open until the season ends");
    }

    function testCardStatesAwaitingThenSettled() public {
        uint256 deadline = block.timestamp + 1 days;
        uint256 endsAt = deadline + 1 days;
        uint256 seasonId = _season("Season 1", endsAt);
        uint256 id = _challenge(deadline);
        _attach(seasonId, id);
        vm.prank(alice);
        arena.submit(id, address(optimized));

        // Season ended, challenge unfinalized: awaiting, and
        // the champion is not decided yet.
        vm.warp(endsAt + 1);
        SeasonCard memory card = arena.seasonCard(seasonId);
        assertEq(card.state, 1, "awaiting settlement");
        assertEq(card.openChallenges, 0, "deadline passed");
        (,, bool decided) = arena.seasonChampion(seasonId);
        assertFalse(decided);

        arena.finalize(id);
        card = arena.seasonCard(seasonId);
        assertEq(card.state, 2, "settled");
        assertEq(card.finalizedChallenges, 1);
        assertEq(card.leader, alice);
        assertEq(card.leaderPoints, 25);
        (address champion, uint256 points, bool decidedNow) = arena.seasonChampion(seasonId);
        assertTrue(decidedNow, "settled is decided");
        assertEq(champion, card.leader);
        assertEq(points, card.leaderPoints);
    }

    function testCancelledChallengeLeavesCardCounts() public {
        uint256 deadline = block.timestamp + 1 days;
        uint256 seasonId = _season("Season 1", deadline + 7 days);
        uint256 kept = _challenge(deadline);
        uint256 cancelled = _challenge(deadline);
        _attach(seasonId, kept);
        _attach(seasonId, cancelled);
        vm.prank(creator);
        arena.cancelChallenge(cancelled);
        SeasonCard memory card = arena.seasonCard(seasonId);
        assertEq(card.challenges, 1, "cancelled detaches from the season");
        assertEq(card.openChallenges, 1);
    }

    function testUnknownSeasonCardReverts() public {
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownSeason.selector, 7));
        arena.seasonCard(7);
    }

    function testBatchSeasonCardsOrderDuplicatesAndBounds() public {
        uint256 a = _season("First", block.timestamp + 1 days);
        uint256 b = _season("Second", block.timestamp + 2 days);
        uint256[] memory ids = new uint256[](3);
        ids[0] = b;
        ids[1] = a;
        ids[2] = b;
        SeasonCard[] memory cards = arena.seasonCards(ids);
        assertEq(cards.length, 3);
        assertEq(cards[0].title, "Second");
        assertEq(cards[1].title, "First");
        assertEq(cards[2].id, b, "duplicates answered as asked");

        assertEq(arena.seasonCards(new uint256[](0)).length, 0, "empty batch, empty answer");

        uint256[] memory tooMany = new uint256[](arena.MAX_CARDS() + 1);
        vm.expectRevert(abi.encodeWithSelector(Arena.TooManyCards.selector, tooMany.length));
        arena.seasonCards(tooMany);

        uint256[] memory withUnknown = new uint256[](2);
        withUnknown[0] = a;
        withUnknown[1] = 99;
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownSeason.selector, 99));
        arena.seasonCards(withUnknown);
    }

    function testOpenSeasonCardFeed() public {
        uint256 late = _season("Late", block.timestamp + 3 days);
        uint256 soon = _season("Soon", block.timestamp + 1 days);
        uint256 ended = _season("Ended", block.timestamp + 2 days);
        vm.warp(block.timestamp + 2 days + 1);

        (SeasonCard[] memory open, uint256 totalOpen) = arena.openSeasonCards(0, 10);
        assertEq(totalOpen, 1, "only the late season is still open");
        assertEq(open.length, 1);
        assertEq(open[0].id, late);
        assertEq(open[0].state, 0);
        assertTrue(soon != ended); // both ended, neither in the feed

        (SeasonCard[] memory pastEnd, uint256 totalAgain) = arena.openSeasonCards(5, 10);
        assertEq(totalAgain, 1);
        assertEq(pastEnd.length, 0, "past the end pages empty");
        (SeasonCard[] memory zeroLimit,) = arena.openSeasonCards(0, 0);
        assertEq(zeroLimit.length, 0, "limit 0 pages empty");
    }

    function testOpenSeasonFeedSoonestEndFirst() public {
        uint256 late = _season("Late", block.timestamp + 3 days);
        uint256 soon = _season("Soon", block.timestamp + 1 days);
        uint256 middle = _season("Middle", block.timestamp + 2 days);
        (SeasonCard[] memory open, uint256 totalOpen) = arena.openSeasonCards(0, 10);
        assertEq(totalOpen, 3);
        assertEq(open[0].id, soon, "soonest end first");
        assertEq(open[1].id, middle);
        assertEq(open[2].id, late);
        (SeasonCard[] memory secondPage,) = arena.openSeasonCards(1, 1);
        assertEq(secondPage.length, 1);
        assertEq(secondPage[0].id, middle);
    }

    /// @notice Whatever page a client asks for, the open feed
    ///   holds only open seasons, soonest end first, and every
    ///   card in it is the single card for that id.
    function testFuzzOpenSeasonFeed(uint256 offset, uint256 limit) public {
        for (uint256 i = 0; i < 5; ++i) {
            _season("Season", block.timestamp + (5 - i) * 1 days);
        }
        offset = bound(offset, 0, 8);
        limit = bound(limit, 0, 120);
        (SeasonCard[] memory open, uint256 totalOpen) = arena.openSeasonCards(offset, limit);
        assertEq(totalOpen, 5);
        for (uint256 i = 0; i < open.length; ++i) {
            assertEq(open[i].state, 0, "open feed only holds open cards");
            assertEq(open[i].title, arena.seasonCard(open[i].id).title);
            if (i > 0) assertLe(open[i - 1].endsAt, open[i].endsAt, "soonest end first");
        }
    }

    /// @notice A batch card is the single card.
    function testFuzzBatchAgreesWithSingle(uint256 pick) public {
        uint256[] memory created = new uint256[](4);
        for (uint256 i = 0; i < 4; ++i) {
            created[i] = _season("Season", block.timestamp + (i + 1) * 1 days);
        }
        uint256 id = created[bound(pick, 0, 3)];
        uint256[] memory ids = new uint256[](1);
        ids[0] = id;
        SeasonCard memory batched = arena.seasonCards(ids)[0];
        SeasonCard memory single = arena.seasonCard(id);
        assertEq(batched.id, single.id);
        assertEq(batched.title, single.title);
        assertEq(batched.endsAt, single.endsAt);
        assertEq(batched.state, single.state);
        assertEq(batched.leader, single.leader);
    }
}
