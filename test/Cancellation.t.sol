// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";

contract CancellationTest is Test {
    Arena internal arena;
    SumArrayNaive internal naive;
    SumArrayOptimized internal optimized;
    address internal creator = makeAddr("creator");
    address internal alice = makeAddr("alice");
    address internal sponsor = makeAddr("sponsor");
    address internal sponsor2 = makeAddr("sponsor2");

    receive() external payable {}

    function setUp() public {
        arena = new Arena();
        naive = new SumArrayNaive();
        optimized = new SumArrayOptimized();
        vm.deal(creator, 100 ether);
        vm.deal(alice, 10 ether);
        vm.deal(sponsor, 10 ether);
        vm.deal(sponsor2, 10 ether);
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

    function _challenge(uint256 entryFee, uint256 seed) internal returns (uint256 challengeId) {
        (bytes[] memory inputs, bytes32[] memory expected) = _vectors();
        uint16[] memory noShares = new uint16[](0);
        vm.prank(creator);
        challengeId = arena.createChallenge{value: seed}(
            "Sum the array", inputs, expected, 1_000_000, block.timestamp + 1 days, entryFee, noShares
        );
    }

    function testSeedIsCreatorsContribution() public {
        uint256 id = _challenge(0, 1 ether);
        assertEq(arena.contributionOf(id, creator), 1 ether);
        assertEq(arena.sponsorCount(id), 1);
        address[] memory page = arena.getSponsors(id, 0, 10);
        assertEq(page.length, 1);
        assertEq(page[0], creator);
    }

    function testNoSeedNoSponsors() public {
        uint256 id = _challenge(0, 0);
        assertEq(arena.sponsorCount(id), 0);
        assertEq(arena.getSponsors(id, 0, 10).length, 0);
    }

    function testTopUpsAccumulatePerSponsorInOrder() public {
        uint256 id = _challenge(0, 1 ether);
        vm.prank(sponsor);
        arena.addPrize{value: 0.5 ether}(id);
        vm.prank(sponsor2);
        arena.addPrize{value: 0.25 ether}(id);
        vm.prank(sponsor);
        arena.addPrize{value: 0.5 ether}(id);
        // Creator topping up their own challenge adds to the seed
        // record instead of registering twice.
        vm.prank(creator);
        arena.addPrize{value: 2 ether}(id);

        assertEq(arena.contributionOf(id, creator), 3 ether);
        assertEq(arena.contributionOf(id, sponsor), 1 ether);
        assertEq(arena.contributionOf(id, sponsor2), 0.25 ether);
        assertEq(arena.sponsorCount(id), 3);
        address[] memory page = arena.getSponsors(id, 0, 10);
        assertEq(page[0], creator);
        assertEq(page[1], sponsor);
        assertEq(page[2], sponsor2);
        // Paging past the end is empty, like every other list view.
        assertEq(arena.getSponsors(id, 3, 10).length, 0);
        assertEq(arena.getSponsors(id, 1, 1)[0], sponsor);
    }

    function testEntryFeeIsNotAContribution() public {
        uint256 id = _challenge(0.1 ether, 1 ether);
        vm.prank(alice);
        arena.submit{value: 0.1 ether}(id, address(optimized));
        assertEq(arena.contributionOf(id, alice), 0);
        assertEq(arena.sponsorCount(id), 1);
    }

    function testSponsorCapRejectsNewContributorButNotTopUp() public {
        uint256 id = _challenge(0, 0);
        uint256 cap = arena.MAX_SPONSORS();
        for (uint256 i = 0; i < cap; ++i) {
            address who = address(uint160(0xA000 + i));
            vm.deal(who, 1 ether);
            vm.prank(who);
            arena.addPrize{value: 1 wei}(id);
        }
        assertEq(arena.sponsorCount(id), cap);

        address late = makeAddr("late");
        vm.deal(late, 1 ether);
        vm.prank(late);
        vm.expectRevert(abi.encodeWithSelector(Arena.TooManySponsors.selector, id));
        arena.addPrize{value: 1 wei}(id);

        // A known contributor may still top up at the cap.
        address first = address(uint160(0xA000));
        vm.prank(first);
        arena.addPrize{value: 1 wei}(id);
        assertEq(arena.contributionOf(id, first), 2 wei);
    }

    function testCancelRefundsEveryContributorExactly() public {
        uint256 id = _challenge(0.1 ether, 1 ether);
        vm.prank(sponsor);
        arena.addPrize{value: 0.5 ether}(id);
        vm.prank(sponsor2);
        arena.addPrize{value: 0.25 ether}(id);
        vm.prank(sponsor);
        arena.addPrize{value: 0.5 ether}(id);

        vm.expectEmit(true, false, false, true, address(arena));
        emit Arena.ChallengeCancelled(id, 2.25 ether, 0);
        vm.prank(creator);
        arena.cancelChallenge(id);

        assertTrue(arena.isCancelled(id));
        assertEq(arena.claimableOf(id, creator), 1 ether);
        assertEq(arena.claimableOf(id, sponsor), 1 ether);
        assertEq(arena.claimableOf(id, sponsor2), 0.25 ether);
        // Historical record stands after cancellation.
        assertEq(arena.contributionOf(id, sponsor), 1 ether);
    }

    function testRefundsArePulledWithClaimPrize() public {
        uint256 id = _challenge(0, 1 ether);
        vm.prank(sponsor);
        arena.addPrize{value: 0.5 ether}(id);
        vm.prank(creator);
        arena.cancelChallenge(id);

        uint256 sponsorBefore = sponsor.balance;
        vm.prank(sponsor);
        arena.claimPrize(id);
        assertEq(sponsor.balance, sponsorBefore + 0.5 ether);
        assertEq(arena.claimableOf(id, sponsor), 0);

        // Second claim has nothing left to take.
        vm.prank(sponsor);
        vm.expectRevert(abi.encodeWithSelector(Arena.NothingToClaim.selector, id));
        arena.claimPrize(id);

        uint256 creatorBefore = creator.balance;
        vm.prank(creator);
        arena.claimPrize(id);
        assertEq(creator.balance, creatorBefore + 1 ether);
        assertEq(address(arena).balance, 0);
    }

    function testCancelFreeChallengeWithNoPool() public {
        uint256 id = _challenge(0, 0);
        vm.prank(creator);
        arena.cancelChallenge(id);
        assertTrue(arena.isCancelled(id));
        assertEq(arena.claimableOf(id, creator), 0);
    }

    function testCancelReturnsHiddenBondToCreator() public {
        uint256 id = _challenge(0, 1 ether);
        (bytes[] memory inputs, bytes32[] memory expected) = _vectors();
        bytes32 commitment = arena.hiddenCommitmentFor(inputs, expected, bytes32(uint256(42)));
        vm.prank(creator);
        arena.enableHiddenRound{value: 0.3 ether}(id, commitment, block.timestamp + 2 days);

        vm.prank(creator);
        arena.cancelChallenge(id);
        // Seed refund + bond, both claimable by the creator.
        assertEq(arena.claimableOf(id, creator), 1.3 ether);
    }

    function testOnlyCreatorCanCancel() public {
        uint256 id = _challenge(0, 1 ether);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Arena.NotChallengeCreator.selector, id));
        arena.cancelChallenge(id);
        assertFalse(arena.isCancelled(id));
    }

    function testCannotCancelAfterASubmission() public {
        uint256 id = _challenge(0.1 ether, 1 ether);
        vm.prank(alice);
        arena.submit{value: 0.1 ether}(id, address(optimized));
        // Even a free improvement path is closed: once anyone has
        // entered, the creator cannot cancel out of the prize.
        vm.prank(creator);
        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeHasSubmissions.selector, id));
        arena.cancelChallenge(id);
    }

    function testCannotCancelAfterDeadline() public {
        uint256 id = _challenge(0, 1 ether);
        vm.warp(block.timestamp + 1 days + 1);
        vm.prank(creator);
        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeClosed.selector, id));
        arena.cancelChallenge(id);
        // The no-players finalize path still settles it instead.
        arena.finalize(id);
        assertEq(arena.claimableOf(id, creator), 1 ether);
    }

    function testCannotCancelTwice() public {
        uint256 id = _challenge(0, 1 ether);
        vm.prank(creator);
        arena.cancelChallenge(id);
        vm.prank(creator);
        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeIsCancelled.selector, id));
        arena.cancelChallenge(id);
        // Refund was credited once, not twice.
        assertEq(arena.claimableOf(id, creator), 1 ether);
    }

    function testCancelledChallengeRejectsEverything() public {
        uint256 id = _challenge(0, 1 ether);
        (bytes[] memory inputs, bytes32[] memory expected) = _vectors();
        bytes32 commitment = arena.hiddenCommitmentFor(inputs, expected, bytes32(uint256(7)));
        vm.prank(creator);
        arena.enableHiddenRound{value: 0.3 ether}(id, commitment, block.timestamp + 2 days);
        vm.prank(creator);
        arena.cancelChallenge(id);

        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeIsCancelled.selector, id));
        arena.submit(id, address(optimized));

        vm.prank(sponsor);
        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeIsCancelled.selector, id));
        arena.addPrize{value: 1 ether}(id);

        // Reveal after the deadline is closed too: the bond was
        // already refunded, there is nothing left to reveal for.
        vm.warp(block.timestamp + 1 days + 1);
        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeIsCancelled.selector, id));
        arena.revealHiddenVectors(id, inputs, expected, bytes32(uint256(7)));

        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeIsCancelled.selector, id));
        arena.finalize(id);
    }

    function testCancelledChallengeCannotEnableHiddenOrJoinSeason() public {
        uint256 id = _challenge(0, 0);
        vm.prank(creator);
        arena.cancelChallenge(id);

        (bytes[] memory inputs, bytes32[] memory expected) = _vectors();
        bytes32 commitment = arena.hiddenCommitmentFor(inputs, expected, bytes32(uint256(1)));
        vm.prank(creator);
        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeIsCancelled.selector, id));
        arena.enableHiddenRound{value: 0.1 ether}(id, commitment, block.timestamp + 2 days);

        vm.prank(creator);
        uint256 seasonId = arena.createSeason("Season 1", block.timestamp + 7 days);
        vm.prank(creator);
        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeIsCancelled.selector, id));
        arena.attachToSeason(seasonId, id);
    }

    function testCancelDetachesFromSeason() public {
        vm.prank(creator);
        uint256 seasonId = arena.createSeason("Season 1", block.timestamp + 7 days);
        uint256 keep = _challenge(0, 0);
        uint256 drop = _challenge(0, 0);
        uint256 keep2 = _challenge(0, 0);
        vm.startPrank(creator);
        arena.attachToSeason(seasonId, keep);
        arena.attachToSeason(seasonId, drop);
        arena.attachToSeason(seasonId, keep2);
        arena.cancelChallenge(drop);
        vm.stopPrank();

        (bool inSeason,) = arena.seasonOfChallenge(drop);
        assertFalse(inSeason);
        uint256[] memory ids = arena.getSeasonChallenges(seasonId, 0, 10);
        assertEq(ids.length, 2);
        // Swap-and-pop: the last attached challenge fills the gap.
        assertEq(ids[0], keep);
        assertEq(ids[1], keep2);
        (,,, uint256 challenges,) = arena.getSeason(seasonId);
        assertEq(challenges, 2);
    }

    function testSeasonChampionNotBlockedByCancelledChallenge() public {
        vm.prank(creator);
        uint256 seasonId = arena.createSeason("Season 1", block.timestamp + 7 days);
        uint256 played = _challenge(0, 0);
        uint256 dropped = _challenge(0, 0);
        vm.startPrank(creator);
        arena.attachToSeason(seasonId, played);
        arena.attachToSeason(seasonId, dropped);
        arena.cancelChallenge(dropped);
        vm.stopPrank();

        vm.prank(alice);
        arena.submit(played, address(optimized));

        // Past every deadline: the played challenge finalizes and
        // the cancelled one must not hold the title undecided.
        vm.warp(block.timestamp + 7 days + 1);
        arena.finalize(played);
        (address champion, uint256 points, bool decided) = arena.seasonChampion(seasonId);
        assertTrue(decided);
        assertEq(champion, alice);
        assertEq(points, 25);
    }

    /// @dev Whatever the seed, sponsor top-ups (including repeats)
    ///   and hidden bond, cancellation must hand back every wei
    ///   to whoever put it in — claimable sums to pool + bond and
    ///   each contributor's refund is exact.
    function testFuzzCancelRefundsConserveEveryWei(
        uint96 seed,
        uint96 topUp1,
        uint96 topUp2,
        uint96 topUpAgain,
        uint96 bond
    ) public {
        seed = uint96(bound(seed, 0, 10 ether));
        topUp1 = uint96(bound(topUp1, 0, 3 ether));
        topUp2 = uint96(bound(topUp2, 0, 3 ether));
        topUpAgain = uint96(bound(topUpAgain, 0, 3 ether));
        bond = uint96(bound(bond, 0, 10 ether));
        uint256 id = _challenge(0, seed);
        if (topUp1 > 0) {
            vm.prank(sponsor);
            arena.addPrize{value: topUp1}(id);
        }
        if (topUp2 > 0) {
            vm.prank(sponsor2);
            arena.addPrize{value: topUp2}(id);
        }
        if (topUpAgain > 0) {
            vm.prank(sponsor);
            arena.addPrize{value: topUpAgain}(id);
        }
        if (bond > 0) {
            (bytes[] memory inputs, bytes32[] memory expected) = _vectors();
            bytes32 commitment = arena.hiddenCommitmentFor(inputs, expected, bytes32(uint256(9)));
            vm.prank(creator);
            arena.enableHiddenRound{value: bond}(id, commitment, block.timestamp + 2 days);
        }

        (, uint256 pool,,) = arena.getPrizeInfo(id);
        vm.prank(creator);
        arena.cancelChallenge(id);

        assertEq(arena.claimableOf(id, creator), uint256(seed) + bond);
        assertEq(arena.claimableOf(id, sponsor), uint256(topUp1) + topUpAgain);
        assertEq(arena.claimableOf(id, sponsor2), uint256(topUp2));
        uint256 total =
            arena.claimableOf(id, creator) + arena.claimableOf(id, sponsor) + arena.claimableOf(id, sponsor2);
        assertEq(total, pool + bond);
        assertEq(address(arena).balance, total);
    }
}
