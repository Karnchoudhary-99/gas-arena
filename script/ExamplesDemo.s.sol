// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Script, console} from "forge-std/Script.sol";
import {Arena} from "../src/Arena.sol";
import {ExampleChallenges} from "../src/examples/ExampleChallenges.sol";
import {PopCountNaive, PopCountOptimized} from "../src/examples/PopCount.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";
import {SortEightNaive, SortEightOptimized} from "../src/examples/SortEight.sol";
import {FibonacciNaive, FibonacciOptimized} from "../src/examples/Fibonacci.sol";

/// @notice The bundled challenges side by side, using the exact
///   vectors the deploy script seeds: naive vs golfed on SumArray,
///   PopCount, SortEight and Fibonacci, with the percentage saved.
///   Simulation
///   only:
///     forge script script/ExamplesDemo.s.sol
contract ExamplesDemo is Script {
    function run() external {
        Arena arena = new Arena();
        uint256 deadline = block.timestamp + 1 days;

        (bytes[] memory sumInputs, bytes32[] memory sumExpected) = ExampleChallenges.sumVectors();
        _show(
            arena,
            "Sum the array  ",
            ExampleChallenges.SUM_TITLE,
            sumInputs,
            sumExpected,
            ExampleChallenges.SUM_GAS_CAP,
            deadline,
            address(new SumArrayNaive()),
            address(new SumArrayOptimized())
        );

        (bytes[] memory popInputs, bytes32[] memory popExpected) = ExampleChallenges.popCountVectors();
        _show(
            arena,
            "Count set bits ",
            ExampleChallenges.POPCOUNT_TITLE,
            popInputs,
            popExpected,
            ExampleChallenges.POPCOUNT_GAS_CAP,
            deadline,
            address(new PopCountNaive()),
            address(new PopCountOptimized())
        );

        (bytes[] memory sortInputs, bytes32[] memory sortExpected) = ExampleChallenges.sortVectors();
        _show(
            arena,
            "Sort eight     ",
            ExampleChallenges.SORT_TITLE,
            sortInputs,
            sortExpected,
            ExampleChallenges.SORT_GAS_CAP,
            deadline,
            address(new SortEightNaive()),
            address(new SortEightOptimized())
        );

        (bytes[] memory fibInputs, bytes32[] memory fibExpected) = ExampleChallenges.fibonacciVectors();
        _show(
            arena,
            "Fibonacci      ",
            ExampleChallenges.FIBONACCI_TITLE,
            fibInputs,
            fibExpected,
            ExampleChallenges.FIBONACCI_GAS_CAP,
            deadline,
            address(new FibonacciNaive()),
            address(new FibonacciOptimized())
        );
    }

    function _show(
        Arena arena,
        string memory label,
        string memory title,
        bytes[] memory inputs,
        bytes32[] memory expected,
        uint256 gasCap,
        uint256 deadline,
        address naive,
        address golfed
    ) internal {
        uint256 id = arena.createChallenge(title, inputs, expected, gasCap, deadline);
        vm.prank(makeAddr("alice"));
        uint256 naiveScore = arena.submit(id, naive);
        vm.prank(makeAddr("bob"));
        uint256 golfScore = arena.submit(id, golfed);
        console.log(string.concat(label, " naive"), naiveScore);
        console.log(string.concat(label, " golf "), golfScore);
        console.log("  saved %", (naiveScore - golfScore) * 100 / naiveScore);
    }
}
