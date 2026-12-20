// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Script, console} from "forge-std/Script.sol";
import {Arena} from "../src/Arena.sol";
import {SeasonCard} from "../src/ArenaTypes.sol";
import {SumArrayOptimized} from "../src/examples/SumArray.sol";

/// @notice Season cards walkthrough: a client's seasons screen
///   in one call. Two seasons are created, one gets a challenge
///   and a leader, then openSeasonCards renders the open feed
///   soonest-end first and a batch call renders the creator's
///   season index. After time passes and the challenge
///   finalizes, the same card reads settled with the champion's
///   points. Simulation only:
///     forge script script/SeasonCardsDemo.s.sol
contract SeasonCardsDemo is Script {
    function run() external {
        Arena arena = new Arena();
        SumArrayOptimized optimized = new SumArrayOptimized();
        address creator = makeAddr("creator");
        address alice = makeAddr("alice");
        uint256 deadline = block.timestamp + 1 days;

        vm.prank(creator);
        uint256 seasonOne = arena.createSeason("Season 1", deadline + 1 days);
        vm.prank(creator);
        uint256 seasonTwo = arena.createSeason("Season 2", block.timestamp + 14 days);
        uint256 challenge = _challenge(arena, creator, deadline);
        vm.prank(creator);
        arena.attachToSeason(seasonOne, challenge);
        vm.prank(alice);
        arena.submit(challenge, address(optimized));

        (SeasonCard[] memory open, uint256 totalOpen) = arena.openSeasonCards(0, 10);
        require(totalOpen == 2 && open.length == 2, "two open seasons");
        require(open[0].id == seasonOne && open[1].id == seasonTwo, "soonest end first");
        for (uint256 i = 0; i < open.length; ++i) {
            console.log("season card", open[i].id, open[i].title);
            console.log("  state", open[i].state, "challenges", open[i].challenges);
            console.log("  open challenges", open[i].openChallenges, "players", open[i].players);
        }
        require(open[0].leader == alice && open[0].leaderPoints == 0, "provisional leader, no points yet");
        require(open[1].leader == address(0), "empty season, no leader");
        console.log("season 1 provisional leader is alice");

        // A creator index returns ids; one batch call renders them.
        uint256[] memory creatorSeasons = arena.getCreatorSeasons(creator, 0, 10);
        SeasonCard[] memory batch = arena.seasonCards(creatorSeasons);
        require(batch.length == 2 && batch[0].id == seasonOne && batch[1].id == seasonTwo, "batch keeps index order");
        console.log("creator batch:", batch[0].title, "/", batch[1].title);

        // Season ends, challenge finalizes: the card settles and
        // the leader's points are the champion's.
        vm.warp(deadline + 1 days + 1);
        SeasonCard memory awaiting = arena.seasonCard(seasonOne);
        require(awaiting.state == 1, "awaiting settlement");
        arena.finalize(challenge);
        SeasonCard memory settled = arena.seasonCard(seasonOne);
        require(settled.state == 2 && settled.finalizedChallenges == 1, "settled");
        require(settled.leader == alice && settled.leaderPoints == 25, "champion with 25 points");
        console.log("season 1 settled, champion alice with", settled.leaderPoints, "points");
    }

    function _challenge(Arena arena, address who, uint256 deadline) internal returns (uint256) {
        uint256[] memory a = new uint256[](3);
        a[0] = 1;
        a[1] = 2;
        a[2] = 3;
        bytes[] memory inputs = new bytes[](1);
        inputs[0] = abi.encode(a);
        bytes32[] memory expected = new bytes32[](1);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
        vm.prank(who);
        return arena.createChallenge("Sum the array", inputs, expected, 200_000, deadline);
    }
}
