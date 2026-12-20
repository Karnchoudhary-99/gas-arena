// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Script, console} from "forge-std/Script.sol";
import {Arena} from "../src/Arena.sol";

/// @notice Tags walkthrough: a creator labels three challenges by
///   topic, then a player's client browses by tag from chain
///   state alone — the archive in tagging order, the open feed
///   soonest-deadline first, and an unknown tag paging empty
///   instead of reverting. Canonical form is checked before
///   setting, so "Arrays" never fragments the "arrays" index.
///   Simulation only:
///     forge script script/TagsDemo.s.sol
contract TagsDemo is Script {
    function run() external {
        Arena arena = new Arena();
        address creator = makeAddr("creator");

        uint256 late = _create(arena, creator, "Sum the array", block.timestamp + 3 days);
        uint256 soon = _create(arena, creator, "Sort eight numbers", block.timestamp + 1 days);
        uint256 bits = _create(arena, creator, "Count the set bits", block.timestamp + 2 days);

        vm.startPrank(creator);
        arena.setChallengeTags(late, _tags("arrays", "calldata"));
        arena.setChallengeTags(soon, _tags("sorting", "arrays"));
        arena.setChallengeTags(bits, _tags("bit-tricks", "arithmetic"));
        vm.stopPrank();

        console.log("isValidTag('arrays')", arena.isValidTag("arrays"));
        console.log("isValidTag('Arrays')", arena.isValidTag("Arrays"));
        require(arena.isValidTag("arrays") && !arena.isValidTag("Arrays"), "one tag, one spelling");

        console.log("challenges tagged 'arrays'", arena.tagChallengeCount("arrays"));
        (uint256[] memory archive, uint256 total) = arena.challengesByTag("arrays", 0, 10);
        require(total == 2 && archive[0] == late && archive[1] == soon, "archive keeps tagging order");
        console.log("arrays archive: first", archive[0], "then", archive[1]);

        (uint256[] memory open, uint256 totalOpen) = arena.openChallengesByTag("arrays", 0, 10);
        require(totalOpen == 2 && open[0] == soon && open[1] == late, "open feed is soonest deadline first");
        console.log("arrays open soonest first:", open[0], "then", open[1]);

        (uint256[] memory none, uint256 noneTotal) = arena.challengesByTag("graph-theory", 0, 10);
        require(none.length == 0 && noneTotal == 0, "unknown tag pages empty");
        console.log("unknown tag total", noneTotal);

        string[] memory stored = arena.getChallengeTags(bits);
        console.log("bit challenge tags:", stored[0], stored[1]);
        require(arena.hasTag(bits, "bit-tricks") && !arena.hasTag(bits, "arrays"), "hasTag reads stored labels");
    }

    function _create(Arena arena, address who, string memory title, uint256 deadline) internal returns (uint256) {
        uint256[] memory a = new uint256[](3);
        a[0] = 1;
        a[1] = 2;
        a[2] = 3;
        bytes[] memory inputs = new bytes[](1);
        inputs[0] = abi.encode(a);
        bytes32[] memory expected = new bytes32[](1);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
        vm.prank(who);
        return arena.createChallenge(title, inputs, expected, 200_000, deadline);
    }

    function _tags(string memory a, string memory b) internal pure returns (string[] memory tags) {
        tags = new string[](2);
        tags[0] = a;
        tags[1] = b;
    }
}
