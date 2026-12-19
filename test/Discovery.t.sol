// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {ISolution} from "../src/ISolution.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";
import {HardcodedSumSolution} from "../src/examples/HardcodedSum.sol";

/// @dev Always wrong: a failed submission must leave no trace in
///   the player index or the submission counter.
contract DiscoveryWrong is ISolution {
    function solve(bytes calldata) external pure returns (bytes memory) {
        return abi.encode(uint256(999));
    }
}

/// @notice Discovery indexes and profiles: a fresh client must be
///   able to find creators, players, open challenges and records
///   from chain state alone, with no event indexer.
contract DiscoveryTest is Test {
    Arena internal arena;
    SumArrayNaive internal naive;
    SumArrayOptimized internal optimized;
    HardcodedSumSolution internal hardcoded;
    DiscoveryWrong internal wrong;
    address internal creator = makeAddr("creator");
    address internal otherCreator = makeAddr("otherCreator");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    bytes32 internal salt = keccak256("discovery-test-salt");

    receive() external payable {}

    function setUp() public {
        arena = new Arena();
        naive = new SumArrayNaive();
        optimized = new SumArrayOptimized();
        hardcoded = new HardcodedSumSolution();
        wrong = new DiscoveryWrong();
        vm.deal(address(this), 100 ether);
        vm.deal(creator, 100 ether);
        vm.deal(otherCreator, 100 ether);
        vm.deal(alice, 10 ether);
        vm.deal(bob, 10 ether);
    }

    function _vectors() internal view returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[] memory a = new uint256[](3);
        a[0] = 1;
        a[1] = 2;
        a[2] = 3;
        uint256[] memory b = new uint256[](5);
        for (uint256 i = 0; i < 5; ++i) {
            b[i] = (i + 1) * 10;
        }
        inputs = new bytes[](2);
        inputs[0] = abi.encode(a);
        inputs[1] = abi.encode(b);
        expected = new bytes32[](2);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
        expected[1] = arena.expectedHash(abi.encode(uint256(150)));
    }

    function _create(address who, uint256 deadline) internal returns (uint256) {
        (bytes[] memory inputs, bytes32[] memory expected) = _vectors();
        vm.prank(who);
        return arena.createChallenge("Sum the array", inputs, expected, 200_000, deadline);
    }

    function _createSeeded(address who, uint256 deadline, uint256 seed) internal returns (uint256) {
        (bytes[] memory inputs, bytes32[] memory expected) = _vectors();
        uint16[] memory shares = new uint16[](0);
        vm.prank(who);
        return arena.createChallenge{value: seed}("Sum the array", inputs, expected, 200_000, deadline, 0, shares);
    }

    function testCreatorIndexOrderAndPaging() public {
        uint256 first = _create(creator, block.timestamp + 1 days);
        uint256 other = _create(otherCreator, block.timestamp + 1 days);
        uint256 second = _create(creator, block.timestamp + 2 days);
        uint256 third = _create(creator, block.timestamp + 3 days);

        assertEq(arena.creatorChallengeCount(creator), 3);
        assertEq(arena.creatorChallengeCount(otherCreator), 1);
        assertEq(arena.creatorChallengeCount(alice), 0);

        uint256[] memory page = arena.getCreatorChallenges(creator, 0, 100);
        assertEq(page.length, 3);
        assertEq(page[0], first);
        assertEq(page[1], second);
        assertEq(page[2], third);
        assertEq(arena.getCreatorChallenges(otherCreator, 0, 10)[0], other);

        uint256[] memory tail = arena.getCreatorChallenges(creator, 2, 100);
        assertEq(tail.length, 1);
        assertEq(tail[0], third);
        assertEq(arena.getCreatorChallenges(creator, 3, 10).length, 0);
        assertEq(arena.getCreatorChallenges(creator, 0, 0).length, 0);
    }

    function testCreatorSeasonIndex() public {
        vm.startPrank(creator);
        uint256 s1 = arena.createSeason("Season 1", block.timestamp + 30 days);
        uint256 s2 = arena.createSeason("Season 2", block.timestamp + 60 days);
        vm.stopPrank();
        vm.prank(otherCreator);
        uint256 s3 = arena.createSeason("Other", block.timestamp + 30 days);

        assertEq(arena.creatorSeasonCount(creator), 2);
        uint256[] memory page = arena.getCreatorSeasons(creator, 0, 10);
        assertEq(page[0], s1);
        assertEq(page[1], s2);
        assertEq(arena.getCreatorSeasons(otherCreator, 0, 10)[0], s3);
        assertEq(arena.getCreatorSeasons(alice, 0, 10).length, 0);
    }

    function testPlayerIndexFirstEntryOnly() public {
        uint256 a = _create(creator, block.timestamp + 1 days);
        uint256 b = _create(creator, block.timestamp + 1 days);

        vm.startPrank(alice);
        arena.submit(a, address(naive));
        arena.submit(a, address(optimized)); // improvement, not a re-entry
        arena.submit(b, address(optimized));
        vm.stopPrank();
        vm.prank(bob);
        arena.submit(a, address(optimized));

        assertEq(arena.playerChallengeCount(alice), 2);
        uint256[] memory page = arena.getPlayerChallenges(alice, 0, 10);
        assertEq(page[0], a);
        assertEq(page[1], b);
        assertEq(arena.submissionsOf(alice), 3);
        assertEq(arena.submissionsOf(bob), 1);
        assertEq(arena.playerChallengeCount(bob), 1);
    }

    function testRejectedSubmissionLeavesNoIndexTrace() public {
        uint256 a = _create(creator, block.timestamp + 1 days);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Arena.WrongAnswer.selector, 0));
        arena.submit(a, address(wrong));
        assertEq(arena.playerChallengeCount(alice), 0);
        assertEq(arena.submissionsOf(alice), 0);
    }

    function testRecentChallengesNewestFirst() public {
        assertEq(arena.recentChallenges(0, 10).length, 0);
        uint256 a = _create(creator, block.timestamp + 1 days);
        uint256 b = _create(otherCreator, block.timestamp + 1 days);
        uint256 c = _create(creator, block.timestamp + 1 days);

        uint256[] memory page = arena.recentChallenges(0, 2);
        assertEq(page.length, 2);
        assertEq(page[0], c);
        assertEq(page[1], b);
        uint256[] memory tail = arena.recentChallenges(2, 10);
        assertEq(tail.length, 1);
        assertEq(tail[0], a);
        assertEq(arena.recentChallenges(3, 10).length, 0);
    }

    function testOpenChallengesSoonestDeadlineFirst() public {
        uint256 late = _create(creator, block.timestamp + 3 days);
        uint256 soon = _create(creator, block.timestamp + 1 days);
        uint256 mid = _create(otherCreator, block.timestamp + 2 days);
        uint256 cancelled = _create(creator, block.timestamp + 12 hours);
        vm.prank(creator);
        arena.cancelChallenge(cancelled);

        (uint256[] memory page, uint256 total) = arena.openChallenges(0, 10);
        assertEq(total, 3);
        assertEq(page[0], soon);
        assertEq(page[1], mid);
        assertEq(page[2], late);

        (uint256[] memory second, uint256 totalAgain) = arena.openChallenges(2, 10);
        assertEq(totalAgain, 3);
        assertEq(second.length, 1);
        assertEq(second[0], late);
        (uint256[] memory past,) = arena.openChallenges(3, 10);
        assertEq(past.length, 0);
    }

    function testOpenChallengesDeadlineSecondStillOpenThenClosed() public {
        uint256 deadline = block.timestamp + 1 days;
        uint256 a = _create(creator, deadline);
        vm.warp(deadline); // submit still accepts at the deadline second
        (uint256[] memory page, uint256 total) = arena.openChallenges(0, 10);
        assertEq(total, 1);
        assertEq(page[0], a);
        vm.warp(deadline + 1);
        (, total) = arena.openChallenges(0, 10);
        assertEq(total, 0);
    }

    function testOpenChallengesFinalizedExcluded() public {
        uint256 a = _create(creator, block.timestamp + 1 days);
        vm.warp(block.timestamp + 1 days + 1);
        arena.finalize(a);
        (, uint256 total) = arena.openChallenges(0, 10);
        assertEq(total, 0);
    }
}
