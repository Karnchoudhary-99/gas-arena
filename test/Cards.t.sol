// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {ChallengeCard} from "../src/ArenaTypes.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";
import {HardcodedSumSolution} from "../src/examples/HardcodedSum.sol";

/// @notice Challenge cards: the one-call list rendering of a
///   challenge. A card must never disagree with the views it
///   replaces — getChallenge, getPrizeInfo, the leaderboard —
///   and never headline a cancelled, voided or disqualified
///   leader.
contract CardsTest is Test {
    Arena internal arena;
    SumArrayNaive internal naive;
    SumArrayOptimized internal optimized;
    HardcodedSumSolution internal hardcoded;
    address internal creator = makeAddr("creator");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    bytes32 internal salt = keccak256("cards-test-salt");

    receive() external payable {}

    function setUp() public {
        arena = new Arena();
        naive = new SumArrayNaive();
        optimized = new SumArrayOptimized();
        hardcoded = new HardcodedSumSolution();
        vm.deal(creator, 100 ether);
        vm.deal(alice, 10 ether);
        vm.deal(bob, 10 ether);
    }

    function _inputs() internal pure returns (bytes[] memory inputs) {
        uint256[] memory a = new uint256[](3);
        a[0] = 1;
        a[1] = 2;
        a[2] = 3;
        inputs = new bytes[](1);
        inputs[0] = abi.encode(a);
    }

    function _expected() internal view returns (bytes32[] memory expected) {
        expected = new bytes32[](1);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
    }

    function _create(string memory title, uint256 deadline) internal returns (uint256) {
        // Build vectors before pranking: _expected() calls the
        // arena, and a prank only covers the very next call.
        bytes[] memory inputs = _inputs();
        bytes32[] memory expected = _expected();
        vm.prank(creator);
        return arena.createChallenge(title, inputs, expected, 200_000, deadline);
    }

    function testCardFields() public {
        uint256 deadline = block.timestamp + 1 days;
        uint16[] memory shares = new uint16[](0);
        bytes[] memory inputs = _inputs();
        bytes32[] memory expected = _expected();
        vm.prank(creator);
        uint256 id = arena.createChallenge{value: 1 ether}(
            "Sum the array", inputs, expected, 200_000, deadline, 0.1 ether, shares
        );
        string[] memory tags = new string[](2);
        tags[0] = "arrays";
        tags[1] = "calldata";
        vm.prank(creator);
        arena.setChallengeTags(id, tags);
        vm.prank(creator);
        uint256 seasonId = arena.createSeason("Season 1", deadline + 7 days);
        vm.prank(creator);
        arena.attachToSeason(seasonId, id);

        ChallengeCard memory card = arena.challengeCard(id);
        assertEq(card.id, id);
        assertEq(card.creator, creator);
        assertEq(card.title, "Sum the array");
        assertEq(card.deadline, deadline);
        assertEq(card.vectors, 1);
        assertEq(card.gasCapPerVector, 200_000);
        assertEq(card.entryFee, 0.1 ether);
        assertEq(card.prizePool, 1 ether);
        assertEq(card.players, 0);
        assertEq(card.submissions, 0);
        assertEq(card.leader, address(0), "empty board has no leader");
        assertEq(card.bestScore, 0);
        assertEq(card.state, 0, "open");
        assertTrue(card.inSeason);
        assertEq(card.seasonId, seasonId);
        assertFalse(card.hasHiddenRound);
        assertEq(card.tags.length, 2);
        assertEq(card.tags[0], "arrays");
        assertEq(card.tags[1], "calldata");
    }

    function testCardLeaderTracksBoard() public {
        uint256 id = _create("Sum the array", block.timestamp + 1 days);
        vm.prank(alice);
        uint256 aliceScore = arena.submit(id, address(naive));
        ChallengeCard memory card = arena.challengeCard(id);
        assertEq(card.leader, alice);
        assertEq(card.bestScore, aliceScore);
        assertEq(card.players, 1);
        assertEq(card.submissions, 1);

        vm.prank(bob);
        uint256 bobScore = arena.submit(id, address(optimized));
        assertLt(bobScore, aliceScore);
        card = arena.challengeCard(id);
        assertEq(card.leader, bob);
        assertEq(card.bestScore, bobScore);
        assertEq(card.players, 2);
        assertEq(card.submissions, 2);
        // The card and the leaderboard name the same leader.
        (address[] memory board, uint256[] memory scores) = arena.leaderboard(id, 0, 1);
        assertEq(card.leader, board[0]);
        assertEq(card.bestScore, scores[0]);
    }

    function testCardStates() public {
        uint256 deadline = block.timestamp + 1 days;
        uint256 id = _create("Sum the array", deadline);
        uint256 cancelled = _create("Mistyped vectors", deadline);
        vm.prank(creator);
        arena.cancelChallenge(cancelled);
        ChallengeCard memory card = arena.challengeCard(cancelled);
        assertEq(card.state, 3, "cancelled");
        assertEq(card.leader, address(0));

        vm.warp(deadline + 1);
        card = arena.challengeCard(id);
        assertEq(card.state, 1, "awaiting finalization");
        arena.finalize(id);
        card = arena.challengeCard(id);
        assertEq(card.state, 2, "finalized");
    }

    function _hiddenChallenge() internal returns (uint256 id, uint256 deadline, uint256 revealDeadline) {
        deadline = block.timestamp + 1 days;
        revealDeadline = deadline + 2 days;
        id = _create("Sum the array", deadline);
        uint256[] memory hidden = new uint256[](2);
        hidden[0] = 40;
        hidden[1] = 2;
        bytes[] memory inputs = new bytes[](1);
        inputs[0] = abi.encode(hidden);
        bytes32[] memory expected = new bytes32[](1);
        expected[0] = arena.expectedHash(abi.encode(uint256(42)));
        bytes32 commitment = arena.hiddenCommitmentFor(inputs, expected, salt);
        vm.prank(creator);
        arena.enableHiddenRound{value: 0.5 ether}(id, commitment, revealDeadline);
    }

    function testCardHiddenFlagAndVoidedState() public {
        (uint256 id,, uint256 revealDeadline) = _hiddenChallenge();
        ChallengeCard memory card = arena.challengeCard(id);
        assertTrue(card.hasHiddenRound);
        vm.prank(alice);
        arena.submit(id, address(optimized));
        assertEq(arena.challengeCard(id).leader, alice);

        // Reveal never comes: finalizing voids the challenge and
        // the card crowns nobody.
        vm.warp(revealDeadline + 1);
        arena.finalize(id);
        card = arena.challengeCard(id);
        assertEq(card.state, 4, "voided");
        assertEq(card.leader, address(0), "voided crowns nobody");
        assertEq(card.bestScore, 0);
    }

    function testCardLeaderAfterHiddenDisqualification() public {
        (uint256 id, uint256 deadline,) = _hiddenChallenge();
        vm.prank(alice);
        arena.submit(id, address(hardcoded));
        vm.prank(bob);
        arena.submit(id, address(optimized));
        // The overfitter headlines the public board...
        assertEq(arena.challengeCard(id).leader, alice);

        vm.warp(deadline + 1);
        uint256[] memory hidden = new uint256[](2);
        hidden[0] = 40;
        hidden[1] = 2;
        bytes[] memory inputs = new bytes[](1);
        inputs[0] = abi.encode(hidden);
        bytes32[] memory expected = new bytes32[](1);
        expected[0] = arena.expectedHash(abi.encode(uint256(42)));
        vm.prank(creator);
        arena.revealHiddenVectors(id, inputs, expected, salt);
        assertFalse(arena.scoreHidden(id, alice), "overfitter disqualified");
        assertTrue(arena.scoreHidden(id, bob));

        // ...but once the hidden round completes, the card reads
        // the final board: honest leader, final score.
        ChallengeCard memory card = arena.challengeCard(id);
        assertEq(card.leader, bob);
        assertEq(card.bestScore, arena.finalScoreOf(id, bob));
    }

    function testUnknownCardReverts() public {
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownChallenge.selector, 7));
        arena.challengeCard(7);
    }

    function testBatchCardsOrderDuplicatesAndBounds() public {
        uint256 a = _create("First", block.timestamp + 1 days);
        uint256 b = _create("Second", block.timestamp + 2 days);
        uint256[] memory ids = new uint256[](3);
        ids[0] = b;
        ids[1] = a;
        ids[2] = b;
        ChallengeCard[] memory cards = arena.challengeCards(ids);
        assertEq(cards.length, 3);
        assertEq(cards[0].title, "Second");
        assertEq(cards[1].title, "First");
        assertEq(cards[2].id, b, "duplicates answered as asked");

        assertEq(arena.challengeCards(new uint256[](0)).length, 0, "empty batch, empty answer");

        uint256[] memory tooMany = new uint256[](arena.MAX_CARDS() + 1);
        vm.expectRevert(abi.encodeWithSelector(Arena.TooManyCards.selector, tooMany.length));
        arena.challengeCards(tooMany);

        uint256[] memory withUnknown = new uint256[](2);
        withUnknown[0] = a;
        withUnknown[1] = 99;
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownChallenge.selector, 99));
        arena.challengeCards(withUnknown);
    }

    function testOpenAndRecentCardFeeds() public {
        uint256 late = _create("Late", block.timestamp + 3 days);
        uint256 soon = _create("Soon", block.timestamp + 1 days);
        uint256 cancelled = _create("Cancelled", block.timestamp + 2 days);
        vm.prank(creator);
        arena.cancelChallenge(cancelled);

        (ChallengeCard[] memory open, uint256 totalOpen) = arena.openChallengeCards(0, 10);
        assertEq(totalOpen, 2);
        assertEq(open.length, 2);
        assertEq(open[0].id, soon, "soonest deadline first");
        assertEq(open[1].id, late);
        // Same ids, same order as the id feed it renders.
        (uint256[] memory openIds, uint256 openTotal) = arena.openChallenges(0, 10);
        assertEq(openTotal, totalOpen);
        assertEq(open[0].id, openIds[0]);
        assertEq(open[1].id, openIds[1]);

        (ChallengeCard[] memory secondPage, uint256 totalAgain) = arena.openChallengeCards(1, 1);
        assertEq(totalAgain, 2);
        assertEq(secondPage.length, 1);
        assertEq(secondPage[0].id, late);
        (ChallengeCard[] memory pastEnd,) = arena.openChallengeCards(5, 10);
        assertEq(pastEnd.length, 0, "past the end pages empty");

        ChallengeCard[] memory recent = arena.recentChallengeCards(0, 10);
        assertEq(recent.length, 3, "archive includes cancelled");
        assertEq(recent[0].id, cancelled, "newest first");
        assertEq(recent[0].state, 3);
        assertEq(recent[1].id, soon);
        assertEq(recent[2].id, late);
        assertEq(arena.recentChallengeCards(3, 10).length, 0);
        assertEq(arena.recentChallengeCards(0, 0).length, 0, "limit 0 pages empty");
    }

    /// @notice Whatever page a client asks for, the card feeds
    ///   must render exactly the ids the id feeds return, in
    ///   order — the two surfaces can never drift.
    function testFuzzCardFeedsAgreeWithIdFeeds(uint256 offset, uint256 limit) public {
        for (uint256 i = 0; i < 5; ++i) {
            _create("Challenge", block.timestamp + (i + 1) * 1 days);
        }
        offset = bound(offset, 0, 8);
        limit = bound(limit, 0, 120);

        (ChallengeCard[] memory openCards, uint256 cardTotal) = arena.openChallengeCards(offset, limit);
        (uint256[] memory openIds, uint256 idTotal) = arena.openChallenges(offset, limit);
        assertEq(cardTotal, idTotal);
        assertEq(openCards.length, openIds.length);
        for (uint256 i = 0; i < openIds.length; ++i) {
            assertEq(openCards[i].id, openIds[i]);
            assertEq(openCards[i].state, 0, "open feed only holds open cards");
        }

        ChallengeCard[] memory recentCards = arena.recentChallengeCards(offset, limit);
        uint256[] memory recentIds = arena.recentChallenges(offset, limit);
        assertEq(recentCards.length, recentIds.length);
        for (uint256 i = 0; i < recentIds.length; ++i) {
            assertEq(recentCards[i].id, recentIds[i]);
        }
    }

    /// @notice A batch card is the single card: batching must not
    ///   render a different challenge than asking one by one.
    function testFuzzBatchAgreesWithSingle(uint256 pick) public {
        uint256[] memory created = new uint256[](4);
        for (uint256 i = 0; i < 4; ++i) {
            created[i] = _create("Challenge", block.timestamp + (i + 1) * 1 days);
        }
        uint256 id = created[bound(pick, 0, 3)];
        uint256[] memory ids = new uint256[](1);
        ids[0] = id;
        ChallengeCard memory batched = arena.challengeCards(ids)[0];
        ChallengeCard memory single = arena.challengeCard(id);
        assertEq(batched.id, single.id);
        assertEq(batched.title, single.title);
        assertEq(batched.deadline, single.deadline);
        assertEq(batched.state, single.state);
        assertEq(batched.leader, single.leader);
    }
}
