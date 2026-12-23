// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test, console} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {ExampleChallenges} from "../src/examples/ExampleChallenges.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";
import {PopCountNaive, PopCountOptimized} from "../src/examples/PopCount.sol";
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

/// @notice Gas benchmarks for the arena's own operations. A gas
///   golfing platform should know what its own transactions cost:
///   these tests measure each lifecycle step and assert a bound
///   with headroom, so a change that quietly makes submit or
///   finalize much more expensive fails here instead of surprising
///   players on-chain. Bounds are regression fences, not targets;
///   the committed .gas-snapshot records the exact numbers.
///   Deterministic by construction (no fuzz), so the snapshot is
///   stable across runs and CI can check it. Bounds carry extra
///   headroom because forge versions meter the test harness
///   differently (CI stable measured submit/practice ~170-195k
///   above a local nightly on identical code, and whole-test gas
///   up to 40% higher). These bounds are the CI fence; the exact
///   .gas-snapshot is a local record only. The fences catch real
///   regressions, not toolchain metering drift.
contract GasBenchmarksTest is Test {
    Arena internal arena;
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal carol = makeAddr("carol");

    receive() external payable {}

    function setUp() public {
        arena = new Arena();
        vm.deal(alice, 10 ether);
        vm.deal(bob, 10 ether);
        vm.deal(carol, 10 ether);
        vm.deal(address(this), 100 ether);
    }

    function _sumChallenge() internal returns (uint256 id) {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.sumVectors();
        id = arena.createChallenge(
            ExampleChallenges.SUM_TITLE, inputs, expected, ExampleChallenges.SUM_GAS_CAP, block.timestamp + 1 days
        );
    }

    function test_bench_createChallenge() public {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.sumVectors();
        uint256 before = gasleft();
        arena.createChallenge(
            ExampleChallenges.SUM_TITLE, inputs, expected, ExampleChallenges.SUM_GAS_CAP, block.timestamp + 1 days
        );
        uint256 used = before - gasleft();
        console.log("createChallenge (3 vectors) gas", used);
        // Inputs are stored verbatim on-chain so any client can
        // re-derive the challenge from state alone; the 64-element
        // vector (~2 KB) dominates this number. Creators pay it
        // once, players never do.
        assertLt(used, 2_200_000);
    }

    function test_bench_submitFirstAndImprovement() public {
        uint256 id = _sumChallenge();
        address naive = address(new SumArrayNaive());
        address golfed = address(new SumArrayOptimized());

        vm.prank(alice);
        uint256 before = gasleft();
        arena.submit(id, naive);
        uint256 first = before - gasleft();
        console.log("submit first (naive solution) gas", first);
        assertLt(first, 850_000);

        // Same player improving: history grows, best updates, no
        // new registry entry — the cheaper path.
        vm.prank(alice);
        before = gasleft();
        arena.submit(id, golfed);
        uint256 improvement = before - gasleft();
        console.log("submit improvement (golfed) gas", improvement);
        assertLt(improvement, 850_000);
        assertLt(improvement, first);
    }

    function test_bench_practiceScore() public {
        uint256 id = _sumChallenge();
        address golfed = address(new SumArrayOptimized());
        uint256 before = gasleft();
        (bool ok, uint256 score,,) = arena.practiceScore(id, golfed);
        uint256 used = before - gasleft();
        console.log("practiceScore gas", used);
        assertTrue(ok);
        assertGt(score, 0);
        assertLt(used, 320_000);
    }

    function test_bench_finalizeAndClaim() public {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.sumVectors();
        uint16[] memory shares = new uint16[](3);
        shares[0] = 5000;
        shares[1] = 3000;
        shares[2] = 2000;
        uint256 id = arena.createChallenge{value: 1 ether}(
            ExampleChallenges.SUM_TITLE,
            inputs,
            expected,
            ExampleChallenges.SUM_GAS_CAP,
            block.timestamp + 1 days,
            0.1 ether,
            shares
        );
        address naive = address(new SumArrayNaive());
        address golfed = address(new SumArrayOptimized());
        vm.prank(alice);
        arena.submit{value: 0.1 ether}(id, golfed);
        vm.prank(bob);
        arena.submit{value: 0.1 ether}(id, naive);
        vm.prank(carol);
        arena.submit{value: 0.1 ether}(id, naive);

        vm.warp(block.timestamp + 1 days + 1);
        uint256 before = gasleft();
        arena.finalize(id);
        uint256 finalizeGas = before - gasleft();
        console.log("finalize (3 paid ranks) gas", finalizeGas);
        assertLt(finalizeGas, 400_000);

        vm.prank(alice);
        before = gasleft();
        arena.claimPrize(id);
        uint256 claimGas = before - gasleft();
        console.log("claimPrize gas", claimGas);
        assertLt(claimGas, 120_000);
    }

    function test_bench_leaderboardView() public {
        uint256 id = _sumChallenge();
        address golfed = address(new SumArrayOptimized());
        for (uint256 i = 0; i < 10; ++i) {
            vm.prank(address(uint160(0xB000 + i)));
            arena.submit(id, golfed);
        }
        uint256 before = gasleft();
        arena.leaderboard(id, 0, 10);
        uint256 used = before - gasleft();
        console.log("leaderboard(10 players) view gas", used);
        assertLt(used, 300_000);
    }

    /// @notice The fifteen bundled examples, scored exactly as the
    ///   demo scores them. Ratios are asserted, not exact scores,
    ///   so a compiler bump that shifts every score a little does
    ///   not break the suite; the snapshot catches the drift.
    function test_bench_exampleScores() public {
        uint256 sumNaive = _scoreSum(address(new SumArrayNaive()));
        uint256 sumGolf = _scoreSum(address(new SumArrayOptimized()));
        console.log("SumArray naive/golf", sumNaive, sumGolf);
        assertLt(sumGolf * 2, sumNaive);

        uint256 popNaive = _scorePop(address(new PopCountNaive()));
        uint256 popGolf = _scorePop(address(new PopCountOptimized()));
        console.log("PopCount naive/golf", popNaive, popGolf);
        assertLt(popGolf * 10, popNaive);

        uint256 sortNaive = _scoreSort(address(new SortEightNaive()));
        uint256 sortGolf = _scoreSort(address(new SortEightOptimized()));
        console.log("SortEight naive/golf", sortNaive, sortGolf);
        assertLt(sortGolf * 3, sortNaive);

        uint256 fibNaive = _scoreFib(address(new FibonacciNaive()));
        uint256 fibGolf = _scoreFib(address(new FibonacciOptimized()));
        console.log("Fibonacci naive/golf", fibNaive, fibGolf);
        // O(n) loop against O(log n) doubling over vectors up to
        // n = 370: a wide ratio, though PopCount and Sqrt beat it.
        assertLt(fibGolf * 5, fibNaive);

        uint256 sqrtNaive = _scoreSqrt(address(new SqrtNaive()));
        uint256 sqrtGolf = _scoreSqrt(address(new SqrtOptimized()));
        console.log("Square root naive/golf", sqrtNaive, sqrtGolf);
        // 128 binary-search steps per vector against Newton's
        // handful: the naive total is the largest of the fifteen.
        assertLt(sqrtGolf * 10, sqrtNaive);

        uint256 powerNaive = _scorePower(address(new PowerNaive()));
        uint256 powerGolf = _scorePower(address(new PowerOptimized()));
        console.log("Power naive/golf", powerNaive, powerGolf);
        // One multiplication per unit of exponent (up to 500)
        // against one squaring per bit of it.
        assertLt(powerGolf * 5, powerNaive);

        uint256 triangularNaive = _scoreTriangular(address(new TriangularNaive()));
        uint256 triangularGolf = _scoreTriangular(address(new TriangularOptimized()));
        console.log("Triangular naive/golf", triangularNaive, triangularGolf);
        // One addition per term (up to 1_000) against one
        // multiplication per vector: the widest ratio of the
        // fifteen, because the loop's cost is the input itself.
        assertLt(triangularGolf * 20, triangularNaive);

        uint256 gcdNaive = _scoreGcd(address(new GcdNaive()));
        uint256 gcdGolf = _scoreGcd(address(new GcdOptimized()));
        console.log("GCD naive/golf", gcdNaive, gcdGolf);
        // A thousand subtractions for the consecutive pair
        // against three remainders: one modulo replaces a whole
        // run of subtractions at once.
        assertLt(gcdGolf * 10, gcdNaive);

        uint256 reverseNaive = _scoreReverseBits(address(new ReverseBitsNaive()));
        uint256 reverseGolf = _scoreReverseBits(address(new ReverseBitsOptimized()));
        console.log("ReverseBits naive/golf", reverseNaive, reverseGolf);
        // 256 loop iterations per vector against eight masked
        // swap stages over the whole word at once.
        assertLt(reverseGolf * 10, reverseNaive);

        uint256 clzNaive = _scoreLeadingZeros(address(new LeadingZerosNaive()));
        uint256 clzGolf = _scoreLeadingZeros(address(new LeadingZerosOptimized()));
        console.log("LeadingZeros naive/golf", clzNaive, clzGolf);
        // One scan iteration per leading zero (the small vectors
        // cost ~250 each) against eight halving comparisons.
        assertLt(clzGolf * 10, clzNaive);

        uint256 rootNaive = _scoreDigitalRoot(address(new DigitalRootNaive()));
        uint256 rootGolf = _scoreDigitalRoot(address(new DigitalRootOptimized()));
        console.log("DigitalRoot naive/golf", rootNaive, rootGolf);
        // A division and a remainder per decimal digit (78 of
        // each on the full-width vectors) against one remainder:
        // the digit loop is the ritual, the modulo is the math.
        assertLt(rootGolf * 5, rootNaive);

        uint256 parityNaive = _scoreParity(address(new ParityNaive()));
        uint256 parityGolf = _scoreParity(address(new ParityOptimized()));
        console.log("Parity naive/golf", parityNaive, parityGolf);
        // 256 bit tests per vector against eight XOR folds:
        // parity never needed the count, only its remainder.
        assertLt(parityGolf * 10, parityNaive);

        uint256 pow2Naive = _scorePowerOfTwo(address(new PowerOfTwoNaive()));
        uint256 pow2Golf = _scorePowerOfTwo(address(new PowerOfTwoOptimized()));
        console.log("PowerOfTwo naive/golf", pow2Naive, pow2Golf);
        // 256 counted bits per vector against one subtraction
        // and one AND: the count was never needed, only whether
        // a second set bit exists.
        assertLt(pow2Golf * 10, pow2Naive);

        uint256 swapNaive = _scoreByteSwap(address(new ByteSwapNaive()));
        uint256 swapGolf = _scoreByteSwap(address(new ByteSwapOptimized()));
        console.log("ByteSwap naive/golf", swapNaive, swapGolf);
        // Thirty-two per-byte placements per vector against
        // five masked swap steps: reversal is a permutation,
        // and permutations compose by halves.
        assertLt(swapGolf * 5, swapNaive);

        uint256 ctzNaive = _scoreTrailingZeros(address(new TrailingZerosNaive()));
        uint256 ctzGolf = _scoreTrailingZeros(address(new TrailingZerosOptimized()));
        console.log("TrailingZeros naive/golf", ctzNaive, ctzGolf);
        // One scan iteration per trailing zero — the vectors
        // park set bits up to height 255 — against eight
        // halving questions: finding the lowest set bit is a
        // search, and search halves the word.
        assertLt(ctzGolf * 4, ctzNaive);
    }

    function _scoreSum(address solution) internal returns (uint256) {
        uint256 id = _sumChallenge();
        vm.prank(alice);
        return arena.submit(id, solution);
    }

    function _scorePop(address solution) internal returns (uint256) {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.popCountVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.POPCOUNT_TITLE,
            inputs,
            expected,
            ExampleChallenges.POPCOUNT_GAS_CAP,
            block.timestamp + 1 days
        );
        vm.prank(alice);
        return arena.submit(id, solution);
    }

    function _scoreFib(address solution) internal returns (uint256) {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.fibonacciVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.FIBONACCI_TITLE,
            inputs,
            expected,
            ExampleChallenges.FIBONACCI_GAS_CAP,
            block.timestamp + 1 days
        );
        vm.prank(alice);
        return arena.submit(id, solution);
    }

    function _scoreSqrt(address solution) internal returns (uint256) {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.sqrtVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.SQRT_TITLE, inputs, expected, ExampleChallenges.SQRT_GAS_CAP, block.timestamp + 1 days
        );
        vm.prank(alice);
        return arena.submit(id, solution);
    }

    function _scoreSort(address solution) internal returns (uint256) {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.sortVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.SORT_TITLE, inputs, expected, ExampleChallenges.SORT_GAS_CAP, block.timestamp + 1 days
        );
        vm.prank(alice);
        return arena.submit(id, solution);
    }

    function _scorePower(address solution) internal returns (uint256) {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.powerVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.POWER_TITLE, inputs, expected, ExampleChallenges.POWER_GAS_CAP, block.timestamp + 1 days
        );
        vm.prank(alice);
        return arena.submit(id, solution);
    }

    function _scoreTriangular(address solution) internal returns (uint256) {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.triangularVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.TRIANGULAR_TITLE,
            inputs,
            expected,
            ExampleChallenges.TRIANGULAR_GAS_CAP,
            block.timestamp + 1 days
        );
        vm.prank(alice);
        return arena.submit(id, solution);
    }

    function _scoreGcd(address solution) internal returns (uint256) {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.gcdVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.GCD_TITLE, inputs, expected, ExampleChallenges.GCD_GAS_CAP, block.timestamp + 1 days
        );
        vm.prank(alice);
        return arena.submit(id, solution);
    }

    function _scoreReverseBits(address solution) internal returns (uint256) {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.reverseBitsVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.REVERSE_BITS_TITLE,
            inputs,
            expected,
            ExampleChallenges.REVERSE_BITS_GAS_CAP,
            block.timestamp + 1 days
        );
        vm.prank(alice);
        return arena.submit(id, solution);
    }

    function _scoreLeadingZeros(address solution) internal returns (uint256) {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.leadingZerosVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.LEADING_ZEROS_TITLE,
            inputs,
            expected,
            ExampleChallenges.LEADING_ZEROS_GAS_CAP,
            block.timestamp + 1 days
        );
        vm.prank(alice);
        return arena.submit(id, solution);
    }

    function _scoreDigitalRoot(address solution) internal returns (uint256) {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.digitalRootVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.DIGITAL_ROOT_TITLE,
            inputs,
            expected,
            ExampleChallenges.DIGITAL_ROOT_GAS_CAP,
            block.timestamp + 1 days
        );
        vm.prank(alice);
        return arena.submit(id, solution);
    }

    function _scoreParity(address solution) internal returns (uint256) {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.parityVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.PARITY_TITLE, inputs, expected, ExampleChallenges.PARITY_GAS_CAP, block.timestamp + 1 days
        );
        vm.prank(alice);
        return arena.submit(id, solution);
    }

    function _scorePowerOfTwo(address solution) internal returns (uint256) {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.powerOfTwoVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.POWER_OF_TWO_TITLE,
            inputs,
            expected,
            ExampleChallenges.POWER_OF_TWO_GAS_CAP,
            block.timestamp + 1 days
        );
        vm.prank(alice);
        return arena.submit(id, solution);
    }

    function _scoreByteSwap(address solution) internal returns (uint256) {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.byteSwapVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.BYTE_SWAP_TITLE,
            inputs,
            expected,
            ExampleChallenges.BYTE_SWAP_GAS_CAP,
            block.timestamp + 1 days
        );
        vm.prank(alice);
        return arena.submit(id, solution);
    }

    function _scoreTrailingZeros(address solution) internal returns (uint256) {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.trailingZerosVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.TRAILING_ZEROS_TITLE,
            inputs,
            expected,
            ExampleChallenges.TRAILING_ZEROS_GAS_CAP,
            block.timestamp + 1 days
        );
        vm.prank(alice);
        return arena.submit(id, solution);
    }
}
