// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Script, console} from "forge-std/Script.sol";
import {Arena} from "../src/Arena.sol";
import {ChallengeCard} from "../src/ArenaTypes.sol";
import {SumArrayOptimized} from "../src/examples/SumArray.sol";

/// @notice Cards walkthrough: a client's home screen in one
///   call. Three challenges are created and tagged, one gets a
///   leader, then openChallengeCards renders the open feed
///   soonest-deadline first — title, pool, players, leader,
///   tags and state per card — and a batch call renders ids a
///   topic feed returned. No per-field stitching, no indexer.
///   Simulation only:
///     forge script script/CardsDemo.s.sol
contract CardsDemo is Script {
    function run() external {
        Arena arena = new Arena();
        SumArrayOptimized optimized = new SumArrayOptimized();
        address creator = makeAddr("creator");
        address alice = makeAddr("alice");
        vm.deal(creator, 10 ether);

        uint256 late = _create(arena, creator, "Sum the array", block.timestamp + 3 days, 1 ether);
        uint256 soon = _create(arena, creator, "Sort eight numbers", block.timestamp + 1 days, 0);
        uint256 bits = _create(arena, creator, "Count the set bits", block.timestamp + 2 days, 0);

        vm.startPrank(creator);
        arena.setChallengeTags(late, _tags("arrays", "calldata"));
        arena.setChallengeTags(soon, _tags("sorting", "arrays"));
        arena.setChallengeTags(bits, _tags("bit-tricks", "arithmetic"));
        vm.stopPrank();

        vm.prank(alice);
        arena.submit(late, address(optimized));

        (ChallengeCard[] memory open, uint256 totalOpen) = arena.openChallengeCards(0, 10);
        require(totalOpen == 3 && open.length == 3, "three open cards");
        require(open[0].id == soon && open[1].id == bits && open[2].id == late, "soonest deadline first");
        for (uint256 i = 0; i < open.length; ++i) {
            console.log("card", open[i].id, open[i].title);
            console.log("  state", open[i].state, "players", open[i].players);
            console.log("  prize pool (wei)", open[i].prizePool, "tags", open[i].tags.length);
        }
        require(open[2].leader == alice && open[2].bestScore > 0, "leader headlines the card");
        require(open[0].leader == address(0), "empty board, no leader");
        console.log("late challenge leader is alice, best score", open[2].bestScore);

        // A topic feed returns ids; one batch call renders them.
        (uint256[] memory arrayIds,) = arena.challengesByTag("arrays", 0, 10);
        ChallengeCard[] memory arrayCards = arena.challengeCards(arrayIds);
        require(
            arrayCards.length == 2 && arrayCards[0].id == late && arrayCards[1].id == soon, "batch keeps feed order"
        );
        console.log("arrays batch:", arrayCards[0].title, "/", arrayCards[1].title);

        ChallengeCard[] memory recent = arena.recentChallengeCards(0, 2);
        require(recent[0].id == bits && recent[1].id == soon, "recent is newest first");
        console.log("recent first card:", recent[0].title);
    }

    function _create(Arena arena, address who, string memory title, uint256 deadline, uint256 seed)
        internal
        returns (uint256)
    {
        uint256[] memory a = new uint256[](3);
        a[0] = 1;
        a[1] = 2;
        a[2] = 3;
        bytes[] memory inputs = new bytes[](1);
        inputs[0] = abi.encode(a);
        bytes32[] memory expected = new bytes32[](1);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
        uint16[] memory shares = new uint16[](0);
        vm.prank(who);
        return arena.createChallenge{value: seed}(title, inputs, expected, 200_000, deadline, 0, shares);
    }

    function _tags(string memory a, string memory b) internal pure returns (string[] memory tags) {
        tags = new string[](2);
        tags[0] = a;
        tags[1] = b;
    }
}
