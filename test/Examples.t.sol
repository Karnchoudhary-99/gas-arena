// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {ExampleChallenges} from "../src/examples/ExampleChallenges.sol";
import {PopCountNaive, PopCountOptimized} from "../src/examples/PopCount.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";

contract ExamplesTest is Test {
    Arena internal arena;
    PopCountNaive internal popNaive;
    PopCountOptimized internal popOptimized;
    SumArrayNaive internal sumNaive;
    SumArrayOptimized internal sumOptimized;

    function setUp() public {
        arena = new Arena();
        popNaive = new PopCountNaive();
        popOptimized = new PopCountOptimized();
        sumNaive = new SumArrayNaive();
        sumOptimized = new SumArrayOptimized();
    }

    function test_popCountKnownValues() public view {
        assertEq(_pop(popOptimized, 0), 0);
        assertEq(_pop(popOptimized, 1), 1);
        assertEq(_pop(popOptimized, 0xff), 8);
        // The full word: 256 set bits, the case a byte-wide mask
        // would silently truncate to 0.
        assertEq(_pop(popOptimized, type(uint256).max), 256);
        assertEq(_pop(popNaive, type(uint256).max), 256);
    }

    function testFuzz_popCountOptimizedMatchesNaive(uint256 value) public view {
        assertEq(_pop(popOptimized, value), _pop(popNaive, value));
        assertEq(_pop(popOptimized, value), ExampleChallenges.referencePopCount(value));
    }

    function testFuzz_sumOptimizedMatchesNaive(uint8 length, uint256 seed) public view {
        uint256[] memory values = new uint256[](length);
        for (uint256 i = 0; i < length; ++i) {
            // Bounded values keep the naive checked sum in range.
            values[i] = uint256(keccak256(abi.encode(seed, i))) % 1_000_000;
        }
        bytes memory input = abi.encode(values);
        assertEq(sumOptimized.solve(input), sumNaive.solve(input));
    }

    function test_exampleVectorsAreSolvableAndGolfWins() public {
        (bytes[] memory sumInputs, bytes32[] memory sumExpected) = ExampleChallenges.sumVectors();
        uint256 sumId = arena.createChallenge(
            ExampleChallenges.SUM_TITLE, sumInputs, sumExpected, ExampleChallenges.SUM_GAS_CAP, block.timestamp + 1 days
        );
        (bytes[] memory popInputs, bytes32[] memory popExpected) = ExampleChallenges.popCountVectors();
        uint256 popId = arena.createChallenge(
            ExampleChallenges.POPCOUNT_TITLE,
            popInputs,
            popExpected,
            ExampleChallenges.POPCOUNT_GAS_CAP,
            block.timestamp + 1 days
        );

        address alice = makeAddr("alice");
        address bob = makeAddr("bob");
        vm.prank(alice);
        uint256 sumNaiveScore = arena.submit(sumId, address(sumNaive));
        vm.prank(bob);
        uint256 sumGolfScore = arena.submit(sumId, address(sumOptimized));
        assertLt(sumGolfScore, sumNaiveScore);

        vm.prank(alice);
        uint256 popNaiveScore = arena.submit(popId, address(popNaive));
        vm.prank(bob);
        uint256 popGolfScore = arena.submit(popId, address(popOptimized));
        assertLt(popGolfScore, popNaiveScore);
        // SWAR is constant-time: six vectors for well under the
        // naive loop's cost on a single dense word.
        assertLt(popGolfScore * 3, popNaiveScore);
    }

    function _pop(PopCountOptimized solution, uint256 value) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(value)), (uint256));
    }

    function _pop(PopCountNaive solution, uint256 value) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(value)), (uint256));
    }
}
