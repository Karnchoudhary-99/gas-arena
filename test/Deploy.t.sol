// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {PopCountOptimized} from "../src/examples/PopCount.sol";
import {SumArrayOptimized} from "../src/examples/SumArray.sol";
import {SortEightOptimized} from "../src/examples/SortEight.sol";
import {FibonacciOptimized} from "../src/examples/Fibonacci.sol";
import {SqrtOptimized} from "../src/examples/Sqrt.sol";
import {PowerOptimized} from "../src/examples/Power.sol";
import {TriangularOptimized} from "../src/examples/Triangular.sol";
import {GcdOptimized} from "../src/examples/Gcd.sol";
import {ReverseBitsOptimized} from "../src/examples/ReverseBits.sol";
import {LeadingZerosOptimized} from "../src/examples/LeadingZeros.sol";
import {Deploy} from "../script/Deploy.s.sol";

contract DeployTest is Test {
    Deploy internal deployer;

    function setUp() public {
        deployer = new Deploy();
    }

    function test_seededDeployCreatesPlayableSeason() public {
        (Arena arena, uint256[] memory ids) = deployer.deploy(true, 7, 14);
        assertEq(arena.seasonCount(), 1);
        assertEq(arena.challengeCount(), 10);
        (,, uint256 endsAt, uint256 challenges,) = arena.getSeason(ids[0]);
        assertEq(challenges, 10);
        assertEq(endsAt, block.timestamp + 14 days);

        (, string memory sumTitle,,,,,,) = arena.getChallenge(ids[1]);
        assertEq(sumTitle, "Sum the array");
        (, string memory popTitle,,,,,,) = arena.getChallenge(ids[2]);
        assertEq(popTitle, "Count the set bits");
        (, string memory sortTitle,,,,,,) = arena.getChallenge(ids[3]);
        assertEq(sortTitle, "Sort eight numbers");
        (, string memory fibTitle,,,,,,) = arena.getChallenge(ids[4]);
        assertEq(fibTitle, "Fibonacci, fast");
        (, string memory sqrtTitle,,,,,,) = arena.getChallenge(ids[5]);
        assertEq(sqrtTitle, "Square root, exactly");
        (, string memory powerTitle,,,,,,) = arena.getChallenge(ids[6]);
        assertEq(powerTitle, "Power, by squaring");
        (, string memory triangularTitle,,,,,,) = arena.getChallenge(ids[7]);
        assertEq(triangularTitle, "Triangular, closed form");
        (, string memory gcdTitle,,,,,,) = arena.getChallenge(ids[8]);
        assertEq(gcdTitle, "GCD, by remainder");
        (, string memory reverseTitle,,,,,,) = arena.getChallenge(ids[9]);
        assertEq(reverseTitle, "Reverse the bits");
        (, string memory clzTitle,,,,,,) = arena.getChallenge(ids[10]);
        assertEq(clzTitle, "Count the leading zeros");

        // Seeded challenges are free entry, no prize pool.
        (uint256 entryFee, uint256 pool,,) = arena.getPrizeInfo(ids[1]);
        assertEq(entryFee, 0);
        assertEq(pool, 0);
    }

    /// @notice Seeded challenges are tagged for topic discovery from
    ///   block one. Split from the season test above: ten titles
    ///   plus the tag assertions overflowed the compiler stack in
    ///   one frame.
    function test_seededChallengesAreTagged() public {
        (Arena arena, uint256[] memory ids) = deployer.deploy(true, 7, 14);
        // Seeded challenges are tagged for topic discovery.
        assertTrue(arena.hasTag(ids[1], "arrays"));
        assertTrue(arena.hasTag(ids[1], "calldata"));
        assertTrue(arena.hasTag(ids[2], "bit-tricks"));
        assertTrue(arena.hasTag(ids[3], "sorting"));
        assertTrue(arena.hasTag(ids[4], "arithmetic"));
        assertTrue(arena.hasTag(ids[4], "algorithms"));
        assertTrue(arena.hasTag(ids[5], "arithmetic"));
        assertTrue(arena.hasTag(ids[5], "algorithms"));
        assertTrue(arena.hasTag(ids[6], "arithmetic"));
        assertTrue(arena.hasTag(ids[6], "algorithms"));
        assertTrue(arena.hasTag(ids[7], "arithmetic"));
        assertTrue(arena.hasTag(ids[7], "algorithms"));
        assertTrue(arena.hasTag(ids[8], "arithmetic"));
        assertTrue(arena.hasTag(ids[8], "algorithms"));
        assertTrue(arena.hasTag(ids[9], "bit-tricks"));
        assertTrue(arena.hasTag(ids[9], "algorithms"));
        assertTrue(arena.hasTag(ids[10], "bit-tricks"));
        assertTrue(arena.hasTag(ids[10], "algorithms"));
        assertEq(
            arena.tagChallengeCount("arithmetic"),
            6,
            "PopCount, Fibonacci, Square root, Power, Triangular and GCD share the arithmetic feed"
        );
        assertEq(arena.tagChallengeCount("arrays"), 2, "SumArray and SortEight share the arrays feed");
        assertEq(
            arena.tagChallengeCount("bit-tricks"), 3, "PopCount, ReverseBits and LeadingZeros share the bit-tricks feed"
        );
        (uint256[] memory arraysFeed, uint256 arraysTotal) = arena.openChallengesByTag("arrays", 0, 10);
        assertEq(arraysTotal, 2);
        assertEq(arraysFeed.length, 2);
    }

    /// @notice Every seeded challenge accepts its golfed solution
    ///   immediately — a fresh deployment is playable, not just
    ///   well-labelled. Split from the season test above because
    ///   holding every id plus ten submissions in one frame
    ///   overflowed the compiler stack.
    function test_seededChallengesAreImmediatelyPlayable() public {
        (Arena arena, uint256[] memory ids) = deployer.deploy(true, 7, 14);
        address player = makeAddr("player");
        vm.prank(player);
        assertGt(arena.submit(ids[1], address(new SumArrayOptimized())), 0);
        vm.prank(player);
        assertGt(arena.submit(ids[2], address(new PopCountOptimized())), 0);
        vm.prank(player);
        assertGt(arena.submit(ids[3], address(new SortEightOptimized())), 0);
        vm.prank(player);
        assertGt(arena.submit(ids[4], address(new FibonacciOptimized())), 0);
        vm.prank(player);
        assertGt(arena.submit(ids[5], address(new SqrtOptimized())), 0);
        vm.prank(player);
        assertGt(arena.submit(ids[6], address(new PowerOptimized())), 0);
        vm.prank(player);
        assertGt(arena.submit(ids[7], address(new TriangularOptimized())), 0);
        vm.prank(player);
        assertGt(arena.submit(ids[8], address(new GcdOptimized())), 0);
        vm.prank(player);
        assertGt(arena.submit(ids[9], address(new ReverseBitsOptimized())), 0);
        vm.prank(player);
        assertGt(arena.submit(ids[10], address(new LeadingZerosOptimized())), 0);
    }

    function test_unseededDeployIsBareArena() public {
        (Arena arena, uint256[] memory ids) = deployer.deploy(false, 7, 14);
        assertEq(arena.seasonCount(), 0);
        assertEq(arena.challengeCount(), 0);
        assertEq(ids.length, 11);
        for (uint256 i = 0; i < ids.length; ++i) {
            assertEq(ids[i], type(uint256).max);
        }
    }

    function test_seededDeployRejectsImpossibleWindows() public {
        vm.expectRevert(abi.encodeWithSelector(Deploy.InvalidWindow.selector, 0, 14));
        deployer.deploy(true, 0, 14);
        // A season shorter than its challenges can never settle.
        vm.expectRevert(abi.encodeWithSelector(Deploy.InvalidWindow.selector, 14, 7));
        deployer.deploy(true, 14, 7);
    }
}
