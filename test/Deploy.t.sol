// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {PopCountOptimized} from "../src/examples/PopCount.sol";
import {SumArrayOptimized} from "../src/examples/SumArray.sol";
import {SortEightOptimized} from "../src/examples/SortEight.sol";
import {Deploy} from "../script/Deploy.s.sol";

contract DeployTest is Test {
    Deploy internal deployer;

    function setUp() public {
        deployer = new Deploy();
    }

    function test_seededDeployCreatesPlayableSeason() public {
        (Arena arena, uint256 seasonId, uint256 sumId, uint256 popId, uint256 sortId) = deployer.deploy(true, 7, 14);
        assertEq(arena.seasonCount(), 1);
        assertEq(arena.challengeCount(), 3);
        (,, uint256 endsAt, uint256 challenges,) = arena.getSeason(seasonId);
        assertEq(challenges, 3);
        assertEq(endsAt, block.timestamp + 14 days);

        (, string memory sumTitle,,,,,,) = arena.getChallenge(sumId);
        assertEq(sumTitle, "Sum the array");
        (, string memory popTitle,,,,,,) = arena.getChallenge(popId);
        assertEq(popTitle, "Count the set bits");
        (, string memory sortTitle,,,,,,) = arena.getChallenge(sortId);
        assertEq(sortTitle, "Sort eight numbers");

        // Seeded challenges are tagged for topic discovery.
        assertTrue(arena.hasTag(sumId, "arrays"));
        assertTrue(arena.hasTag(sumId, "calldata"));
        assertTrue(arena.hasTag(popId, "bit-tricks"));
        assertTrue(arena.hasTag(sortId, "sorting"));
        assertEq(arena.tagChallengeCount("arrays"), 2, "SumArray and SortEight share the arrays feed");
        (uint256[] memory arraysFeed, uint256 arraysTotal) = arena.openChallengesByTag("arrays", 0, 10);
        assertEq(arraysTotal, 2);
        assertEq(arraysFeed.length, 2);

        // Seeded challenges are free and immediately playable.
        (uint256 entryFee, uint256 pool,,) = arena.getPrizeInfo(sumId);
        assertEq(entryFee, 0);
        assertEq(pool, 0);
        address player = makeAddr("player");
        vm.prank(player);
        assertGt(arena.submit(sumId, address(new SumArrayOptimized())), 0);
        vm.prank(player);
        assertGt(arena.submit(popId, address(new PopCountOptimized())), 0);
        vm.prank(player);
        assertGt(arena.submit(sortId, address(new SortEightOptimized())), 0);
    }

    function test_unseededDeployIsBareArena() public {
        (Arena arena, uint256 seasonId, uint256 sumId, uint256 popId, uint256 sortId) = deployer.deploy(false, 7, 14);
        assertEq(arena.seasonCount(), 0);
        assertEq(arena.challengeCount(), 0);
        assertEq(seasonId, type(uint256).max);
        assertEq(sumId, type(uint256).max);
        assertEq(popId, type(uint256).max);
        assertEq(sortId, type(uint256).max);
    }

    function test_seededDeployRejectsImpossibleWindows() public {
        vm.expectRevert(abi.encodeWithSelector(Deploy.InvalidWindow.selector, 0, 14));
        deployer.deploy(true, 0, 14);
        // A season shorter than its challenges can never settle.
        vm.expectRevert(abi.encodeWithSelector(Deploy.InvalidWindow.selector, 14, 7));
        deployer.deploy(true, 14, 7);
    }
}
