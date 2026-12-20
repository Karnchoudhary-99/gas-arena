// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Script, console} from "forge-std/Script.sol";
import {Arena} from "../src/Arena.sol";
import {CreatorProfile, PlayerProfile} from "../src/ArenaTypes.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";

/// @notice Discovery walkthrough: two creators publish challenges
///   with different deadlines, a season is opened, alice and bob
///   enter — then every question a client's home screen asks is
///   answered from chain state alone: newest first, open soonest
///   first, a creator's catalogue, a player's entries and both
///   profiles. No event indexer anywhere. Simulation only:
///     forge script script/DiscoveryDemo.s.sol
contract DiscoveryDemo is Script {
    function run() external {
        Arena arena = new Arena();
        SumArrayNaive naive = new SumArrayNaive();
        SumArrayOptimized optimized = new SumArrayOptimized();
        address creator = makeAddr("creator");
        address otherCreator = makeAddr("otherCreator");
        address alice = makeAddr("alice");
        address bob = makeAddr("bob");
        vm.deal(creator, 10 ether);

        uint256 late = _create(arena, creator, block.timestamp + 3 days, 1 ether);
        uint256 soon = _create(arena, creator, block.timestamp + 1 days, 0);
        uint256 mid = _create(arena, otherCreator, block.timestamp + 2 days, 0);
        vm.prank(creator);
        uint256 season = arena.createSeason("Season 1", block.timestamp + 30 days);

        vm.startPrank(alice);
        arena.submit(soon, address(optimized));
        arena.submit(late, address(naive));
        arena.submit(late, address(optimized));
        vm.stopPrank();
        vm.prank(bob);
        arena.submit(soon, address(naive));

        uint256[] memory recent = arena.recentChallenges(0, 10);
        console.log("recent challenges (newest first):");
        for (uint256 i = 0; i < recent.length; ++i) {
            console.log(" ", recent[i]);
        }
        require(recent[0] == mid && recent[2] == late, "recent must be newest first");

        (uint256[] memory open, uint256 totalOpen) = arena.openChallenges(0, 10);
        console.log("open challenges, soonest deadline first, total", totalOpen);
        for (uint256 i = 0; i < open.length; ++i) {
            console.log(" ", open[i]);
        }
        require(totalOpen == 3 && open[0] == soon && open[2] == late, "open must sort by deadline");

        console.log("creator challenges", arena.creatorChallengeCount(creator));
        console.log("creator seasons", arena.creatorSeasonCount(creator));
        require(arena.getCreatorSeasons(creator, 0, 10)[0] == season, "season index");
        console.log("alice entered", arena.playerChallengeCount(alice));
        console.log("alice submissions", arena.submissionsOf(alice));
        require(arena.playerChallengeCount(alice) == 2, "improvement is not a re-entry");
        require(arena.submissionsOf(alice) == 3, "every scored submission counts");

        PlayerProfile memory aliceProfile = arena.playerProfile(alice);
        console.log("alice leading", aliceProfile.leading);
        console.log("alice wins", aliceProfile.wins);
        require(aliceProfile.leading == 2, "alice leads both she entered");

        CreatorProfile memory creatorProfile = arena.creatorProfile(creator);
        console.log("creator open", creatorProfile.open);
        console.log("creator contributed (wei)", creatorProfile.totalContributed);
        require(creatorProfile.challenges == 2 && creatorProfile.open == 2, "creator partition");
        require(creatorProfile.totalContributed == 1 ether, "seed counted");
    }

    function _create(Arena arena, address who, uint256 deadline, uint256 seed) internal returns (uint256) {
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
        uint16[] memory shares = new uint16[](0);
        vm.prank(who);
        return arena.createChallenge{value: seed}("Sum the array", inputs, expected, 200_000, deadline, 0, shares);
    }
}
