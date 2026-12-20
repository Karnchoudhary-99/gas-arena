// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Script, console} from "forge-std/Script.sol";
import {Arena} from "../src/Arena.sol";
import {SubmissionPreview} from "../src/ArenaTypes.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";
import {HardcodedSumSolution} from "../src/examples/HardcodedSum.sol";

/// @notice Practice walkthrough: alice leads with the naive
///   solution; bob dry-runs candidates for free — the hardcoded
///   overfitter first (the third vector catches it; failure
///   reported, no revert, no fee), then the optimized
///   one with its per-vector breakdown and a submission preview
///   promising rank 1 — and only then submits, landing exactly
///   the score practice measured. Simulation only:
///     forge script script/PracticeDemo.s.sol
contract PracticeDemo is Script {
    function run() external {
        Arena arena = new Arena();
        SumArrayNaive naive = new SumArrayNaive();
        SumArrayOptimized optimized = new SumArrayOptimized();
        HardcodedSumSolution overfitter = new HardcodedSumSolution();
        address alice = makeAddr("alice");
        address bob = makeAddr("bob");

        uint256 challengeId = _create(arena);
        vm.prank(alice);
        uint256 aliceScore = arena.submit(challengeId, address(naive));
        console.log("alice leads with naive, score", aliceScore);

        {
            (bool passes,, uint256 failedVector, uint8 failure) = arena.practiceScore(challengeId, address(overfitter));
            console.log("bob practices the overfitter: passes", passes);
            console.log("  failed vector", failedVector);
            console.log("  failure code (6 = wrong answer)", failure);
        }
        {
            (uint8 breakdownFailure, uint8[] memory vectorFailures, uint256[] memory gasUsed) =
                arena.practiceBreakdown(challengeId, address(optimized));
            console.log("bob practices optimized: breakdown failure", breakdownFailure);
            for (uint256 i = 0; i < gasUsed.length; ++i) {
                console.log("  vector", i);
                console.log("    gas", gasUsed[i]);
                console.log("    failure", vectorFailures[i]);
            }
        }

        SubmissionPreview memory preview = arena.previewSubmission(challengeId, bob, address(optimized));
        console.log("preview score", preview.score);
        console.log("preview would rank", preview.wouldRank);
        console.log("preview gap to leader", preview.gapToLeader);
        console.log("preview would lead", preview.wouldLead);

        vm.prank(bob);
        uint256 submitted = arena.submit(challengeId, address(optimized));
        console.log("bob submits, recorded score", submitted);
        require(submitted == preview.score, "practice must measure what submit records");
        (uint256 rank,,) = arena.rankOf(challengeId, bob);
        require(rank == preview.wouldRank, "preview rank must be the rank landed");
        console.log("bob rank", rank);
    }

    function _create(Arena arena) internal returns (uint256 challengeId) {
        uint256[] memory a = new uint256[](3);
        a[0] = 1;
        a[1] = 2;
        a[2] = 3;
        uint256[] memory b = new uint256[](5);
        for (uint256 i = 0; i < 5; ++i) {
            b[i] = (i + 1) * 10;
        }
        uint256[] memory c = new uint256[](2);
        c[0] = 7;
        c[1] = 8;
        bytes[] memory inputs = new bytes[](3);
        inputs[0] = abi.encode(a);
        inputs[1] = abi.encode(b);
        inputs[2] = abi.encode(c);
        bytes32[] memory expected = new bytes32[](3);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
        expected[1] = arena.expectedHash(abi.encode(uint256(150)));
        expected[2] = arena.expectedHash(abi.encode(uint256(15)));
        challengeId = arena.createChallenge("Sum the array", inputs, expected, 200_000, block.timestamp + 1 days);
    }
}
