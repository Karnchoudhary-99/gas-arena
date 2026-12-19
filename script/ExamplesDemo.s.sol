// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Script, console} from "forge-std/Script.sol";
import {Arena} from "../src/Arena.sol";
import {ExampleChallenges} from "../src/examples/ExampleChallenges.sol";
import {PopCountNaive, PopCountOptimized} from "../src/examples/PopCount.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";

/// @notice Both bundled challenges side by side, using the exact
///   vectors the deploy script seeds: naive vs golfed on SumArray
///   and on PopCount, with the percentage saved. Simulation only:
///     forge script script/ExamplesDemo.s.sol
contract ExamplesDemo is Script {
    function run() external {
        Arena arena = new Arena();
        uint256 deadline = block.timestamp + 1 days;

        (bytes[] memory sumInputs, bytes32[] memory sumExpected) = ExampleChallenges.sumVectors();
        uint256 sumId = arena.createChallenge(
            ExampleChallenges.SUM_TITLE, sumInputs, sumExpected, ExampleChallenges.SUM_GAS_CAP, deadline
        );
        (bytes[] memory popInputs, bytes32[] memory popExpected) = ExampleChallenges.popCountVectors();
        uint256 popId = arena.createChallenge(
            ExampleChallenges.POPCOUNT_TITLE, popInputs, popExpected, ExampleChallenges.POPCOUNT_GAS_CAP, deadline
        );

        address alice = makeAddr("alice");
        address bob = makeAddr("bob");
        vm.prank(alice);
        uint256 sumNaive = arena.submit(sumId, address(new SumArrayNaive()));
        vm.prank(bob);
        uint256 sumGolf = arena.submit(sumId, address(new SumArrayOptimized()));
        vm.prank(alice);
        uint256 popNaive = arena.submit(popId, address(new PopCountNaive()));
        vm.prank(bob);
        uint256 popGolf = arena.submit(popId, address(new PopCountOptimized()));

        console.log("Sum the array   naive", sumNaive);
        console.log("Sum the array   golf ", sumGolf);
        console.log("  saved %", (sumNaive - sumGolf) * 100 / sumNaive);
        console.log("Count set bits  naive", popNaive);
        console.log("Count set bits  golf ", popGolf);
        console.log("  saved %", (popNaive - popGolf) * 100 / popNaive);
    }
}
