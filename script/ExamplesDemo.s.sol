// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Script, console} from "forge-std/Script.sol";
import {Arena} from "../src/Arena.sol";
import {ExampleChallenges} from "../src/examples/ExampleChallenges.sol";
import {PopCountNaive, PopCountOptimized} from "../src/examples/PopCount.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";
import {SortEightNaive, SortEightOptimized} from "../src/examples/SortEight.sol";
import {FibonacciNaive, FibonacciOptimized} from "../src/examples/Fibonacci.sol";
import {SqrtNaive, SqrtOptimized} from "../src/examples/Sqrt.sol";
import {PowerNaive, PowerOptimized} from "../src/examples/Power.sol";
import {TriangularNaive, TriangularOptimized} from "../src/examples/Triangular.sol";
import {GcdNaive, GcdOptimized} from "../src/examples/Gcd.sol";
import {ReverseBitsNaive, ReverseBitsOptimized} from "../src/examples/ReverseBits.sol";
import {LeadingZerosNaive, LeadingZerosOptimized} from "../src/examples/LeadingZeros.sol";
import {DigitalRootNaive, DigitalRootOptimized} from "../src/examples/DigitalRoot.sol";
import {ParityNaive, ParityOptimized} from "../src/examples/Parity.sol";
import {PowerOfTwoNaive, PowerOfTwoOptimized} from "../src/examples/PowerOfTwo.sol";
import {ByteSwapNaive, ByteSwapOptimized} from "../src/examples/ByteSwap.sol";
import {TrailingZerosNaive, TrailingZerosOptimized} from "../src/examples/TrailingZeros.sol";

/// @notice The bundled challenges side by side, using the exact
///   vectors the deploy script seeds: naive vs golfed on SumArray,
///   PopCount, SortEight, Fibonacci, Square root, Power,
///   Triangular, GCD, ReverseBits, LeadingZeros, DigitalRoot,
///   Parity, PowerOfTwo, ByteSwap and TrailingZeros, with
///   percentage saved.
///   Simulation
///   only:
///     forge script script/ExamplesDemo.s.sol
contract ExamplesDemo is Script {
    function run() external {
        Arena arena = new Arena();
        uint256 deadline = block.timestamp + 1 days;

        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.sumVectors();
        _show(
            arena,
            "Sum the array  ",
            ExampleChallenges.SUM_TITLE,
            inputs,
            expected,
            ExampleChallenges.SUM_GAS_CAP,
            deadline,
            address(new SumArrayNaive()),
            address(new SumArrayOptimized())
        );

        (inputs, expected) = ExampleChallenges.popCountVectors();
        _show(
            arena,
            "Count set bits ",
            ExampleChallenges.POPCOUNT_TITLE,
            inputs,
            expected,
            ExampleChallenges.POPCOUNT_GAS_CAP,
            deadline,
            address(new PopCountNaive()),
            address(new PopCountOptimized())
        );

        (inputs, expected) = ExampleChallenges.sortVectors();
        _show(
            arena,
            "Sort eight     ",
            ExampleChallenges.SORT_TITLE,
            inputs,
            expected,
            ExampleChallenges.SORT_GAS_CAP,
            deadline,
            address(new SortEightNaive()),
            address(new SortEightOptimized())
        );

        (inputs, expected) = ExampleChallenges.fibonacciVectors();
        _show(
            arena,
            "Fibonacci      ",
            ExampleChallenges.FIBONACCI_TITLE,
            inputs,
            expected,
            ExampleChallenges.FIBONACCI_GAS_CAP,
            deadline,
            address(new FibonacciNaive()),
            address(new FibonacciOptimized())
        );

        (inputs, expected) = ExampleChallenges.sqrtVectors();
        _show(
            arena,
            "Square root    ",
            ExampleChallenges.SQRT_TITLE,
            inputs,
            expected,
            ExampleChallenges.SQRT_GAS_CAP,
            deadline,
            address(new SqrtNaive()),
            address(new SqrtOptimized())
        );

        (inputs, expected) = ExampleChallenges.powerVectors();
        _show(
            arena,
            "Power          ",
            ExampleChallenges.POWER_TITLE,
            inputs,
            expected,
            ExampleChallenges.POWER_GAS_CAP,
            deadline,
            address(new PowerNaive()),
            address(new PowerOptimized())
        );

        (inputs, expected) = ExampleChallenges.triangularVectors();
        _show(
            arena,
            "Triangular     ",
            ExampleChallenges.TRIANGULAR_TITLE,
            inputs,
            expected,
            ExampleChallenges.TRIANGULAR_GAS_CAP,
            deadline,
            address(new TriangularNaive()),
            address(new TriangularOptimized())
        );

        (inputs, expected) = ExampleChallenges.gcdVectors();
        _show(
            arena,
            "GCD            ",
            ExampleChallenges.GCD_TITLE,
            inputs,
            expected,
            ExampleChallenges.GCD_GAS_CAP,
            deadline,
            address(new GcdNaive()),
            address(new GcdOptimized())
        );

        (inputs, expected) = ExampleChallenges.reverseBitsVectors();
        _show(
            arena,
            "Reverse bits   ",
            ExampleChallenges.REVERSE_BITS_TITLE,
            inputs,
            expected,
            ExampleChallenges.REVERSE_BITS_GAS_CAP,
            deadline,
            address(new ReverseBitsNaive()),
            address(new ReverseBitsOptimized())
        );

        (inputs, expected) = ExampleChallenges.leadingZerosVectors();
        _show(
            arena,
            "Leading zeros  ",
            ExampleChallenges.LEADING_ZEROS_TITLE,
            inputs,
            expected,
            ExampleChallenges.LEADING_ZEROS_GAS_CAP,
            deadline,
            address(new LeadingZerosNaive()),
            address(new LeadingZerosOptimized())
        );

        (inputs, expected) = ExampleChallenges.digitalRootVectors();
        _show(
            arena,
            "Digital root   ",
            ExampleChallenges.DIGITAL_ROOT_TITLE,
            inputs,
            expected,
            ExampleChallenges.DIGITAL_ROOT_GAS_CAP,
            deadline,
            address(new DigitalRootNaive()),
            address(new DigitalRootOptimized())
        );

        (inputs, expected) = ExampleChallenges.parityVectors();
        _show(
            arena,
            "Parity         ",
            ExampleChallenges.PARITY_TITLE,
            inputs,
            expected,
            ExampleChallenges.PARITY_GAS_CAP,
            deadline,
            address(new ParityNaive()),
            address(new ParityOptimized())
        );

        (inputs, expected) = ExampleChallenges.powerOfTwoVectors();
        _show(
            arena,
            "PowerOfTwo     ",
            ExampleChallenges.POWER_OF_TWO_TITLE,
            inputs,
            expected,
            ExampleChallenges.POWER_OF_TWO_GAS_CAP,
            deadline,
            address(new PowerOfTwoNaive()),
            address(new PowerOfTwoOptimized())
        );

        (inputs, expected) = ExampleChallenges.byteSwapVectors();
        _show(
            arena,
            "ByteSwap       ",
            ExampleChallenges.BYTE_SWAP_TITLE,
            inputs,
            expected,
            ExampleChallenges.BYTE_SWAP_GAS_CAP,
            deadline,
            address(new ByteSwapNaive()),
            address(new ByteSwapOptimized())
        );

        (inputs, expected) = ExampleChallenges.trailingZerosVectors();
        _show(
            arena,
            "TrailingZeros  ",
            ExampleChallenges.TRAILING_ZEROS_TITLE,
            inputs,
            expected,
            ExampleChallenges.TRAILING_ZEROS_GAS_CAP,
            deadline,
            address(new TrailingZerosNaive()),
            address(new TrailingZerosOptimized())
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
