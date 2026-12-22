// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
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

contract ExamplesTest is Test {
    Arena internal arena;
    PopCountNaive internal popNaive;
    PopCountOptimized internal popOptimized;
    SumArrayNaive internal sumNaive;
    SumArrayOptimized internal sumOptimized;
    SortEightNaive internal sortNaive;
    SortEightOptimized internal sortOptimized;
    FibonacciNaive internal fibNaive;
    FibonacciOptimized internal fibOptimized;
    SqrtNaive internal sqrtNaive;
    SqrtOptimized internal sqrtOptimized;
    PowerNaive internal powerNaive;
    PowerOptimized internal powerOptimized;
    TriangularNaive internal triangularNaive;
    TriangularOptimized internal triangularOptimized;
    GcdNaive internal gcdNaive;
    GcdOptimized internal gcdOptimized;
    ReverseBitsNaive internal reverseNaive;
    ReverseBitsOptimized internal reverseOptimized;
    LeadingZerosNaive internal clzNaive;
    LeadingZerosOptimized internal clzOptimized;
    DigitalRootNaive internal rootNaive;
    DigitalRootOptimized internal rootOptimized;
    ParityNaive internal parityNaive;
    ParityOptimized internal parityOptimized;
    PowerOfTwoNaive internal pow2Naive;
    PowerOfTwoOptimized internal pow2Optimized;
    ByteSwapNaive internal swapNaive;
    ByteSwapOptimized internal swapOptimized;
    TrailingZerosNaive internal ctzNaive;
    TrailingZerosOptimized internal ctzOptimized;

    function setUp() public {
        arena = new Arena();
        popNaive = new PopCountNaive();
        popOptimized = new PopCountOptimized();
        sumNaive = new SumArrayNaive();
        sumOptimized = new SumArrayOptimized();
        sortNaive = new SortEightNaive();
        sortOptimized = new SortEightOptimized();
        fibNaive = new FibonacciNaive();
        fibOptimized = new FibonacciOptimized();
        sqrtNaive = new SqrtNaive();
        sqrtOptimized = new SqrtOptimized();
        powerNaive = new PowerNaive();
        powerOptimized = new PowerOptimized();
        triangularNaive = new TriangularNaive();
        triangularOptimized = new TriangularOptimized();
        gcdNaive = new GcdNaive();
        gcdOptimized = new GcdOptimized();
        reverseNaive = new ReverseBitsNaive();
        reverseOptimized = new ReverseBitsOptimized();
        clzNaive = new LeadingZerosNaive();
        clzOptimized = new LeadingZerosOptimized();
        rootNaive = new DigitalRootNaive();
        rootOptimized = new DigitalRootOptimized();
        parityNaive = new ParityNaive();
        parityOptimized = new ParityOptimized();
        pow2Naive = new PowerOfTwoNaive();
        pow2Optimized = new PowerOfTwoOptimized();
        swapNaive = new ByteSwapNaive();
        swapOptimized = new ByteSwapOptimized();
        ctzNaive = new TrailingZerosNaive();
        ctzOptimized = new TrailingZerosOptimized();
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

        (bytes[] memory sortInputs, bytes32[] memory sortExpected) = ExampleChallenges.sortVectors();
        uint256 sortId = arena.createChallenge(
            ExampleChallenges.SORT_TITLE,
            sortInputs,
            sortExpected,
            ExampleChallenges.SORT_GAS_CAP,
            block.timestamp + 1 days
        );
        vm.prank(alice);
        uint256 sortNaiveScore = arena.submit(sortId, address(sortNaive));
        vm.prank(bob);
        uint256 sortGolfScore = arena.submit(sortId, address(sortOptimized));
        assertLt(sortGolfScore, sortNaiveScore);

        (bytes[] memory fibInputs, bytes32[] memory fibExpected) = ExampleChallenges.fibonacciVectors();
        uint256 fibId = arena.createChallenge(
            ExampleChallenges.FIBONACCI_TITLE,
            fibInputs,
            fibExpected,
            ExampleChallenges.FIBONACCI_GAS_CAP,
            block.timestamp + 1 days
        );
        vm.prank(alice);
        uint256 fibNaiveScore = arena.submit(fibId, address(fibNaive));
        vm.prank(bob);
        uint256 fibGolfScore = arena.submit(fibId, address(fibOptimized));
        assertLt(fibGolfScore, fibNaiveScore);
        // Algorithmic gap, not a constant-factor one: eight
        // vectors up to n = 370 for a fraction of the loop's cost.
        assertLt(fibGolfScore * 3, fibNaiveScore);
    }

    function test_sortEightKnownValues() public view {
        uint256[8] memory reversed = [uint256(8), 7, 6, 5, 4, 3, 2, 1];
        uint256[8] memory sorted = abi.decode(sortOptimized.solve(abi.encode(reversed)), (uint256[8]));
        for (uint256 i = 0; i < 8; ++i) {
            assertEq(sorted[i], i + 1);
        }
        // Extremes: 0 and 2^256-1 must land at the two ends.
        uint256[8] memory extremes = [type(uint256).max, 0, 1, type(uint256).max - 1, 2, 0, 7, 7];
        uint256[8] memory out = abi.decode(sortOptimized.solve(abi.encode(extremes)), (uint256[8]));
        assertEq(out[0], 0);
        assertEq(out[7], type(uint256).max);
        assertEq(abi.encode(out), abi.encode(ExampleChallenges.referenceSort(extremes)));
    }

    /// @notice The sorting network is only trustworthy because this
    ///   fuzz proves it against two independent sorts on arbitrary
    ///   inputs, duplicates and extremes included.
    function testFuzz_sortNetworkMatchesNaiveAndReference(uint256[8] memory values) public view {
        bytes memory input = abi.encode(values);
        bytes memory golf = sortOptimized.solve(input);
        assertEq(golf, sortNaive.solve(input));
        assertEq(golf, abi.encode(ExampleChallenges.referenceSort(values)));
        uint256[8] memory sorted = abi.decode(golf, (uint256[8]));
        for (uint256 i = 0; i + 1 < 8; ++i) {
            assertLe(sorted[i], sorted[i + 1]);
        }
    }

    function _pop(PopCountOptimized solution, uint256 value) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(value)), (uint256));
    }

    function _pop(PopCountNaive solution, uint256 value) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(value)), (uint256));
    }

    function test_fibonacciKnownValues() public view {
        assertEq(_fib(fibOptimized, 0), 0);
        assertEq(_fib(fibOptimized, 1), 1);
        assertEq(_fib(fibOptimized, 2), 1);
        assertEq(_fib(fibOptimized, 10), 55);
        assertEq(_fib(fibOptimized, 50), 12_586_269_025);
        assertEq(_fib(fibOptimized, 100), 354_224_848_179_261_915_075);
        assertEq(_fib(fibNaive, 100), 354_224_848_179_261_915_075);
    }

    /// @notice Fast doubling is only trustworthy because this fuzz
    ///   proves it against the naive recurrence over the whole
    ///   legal domain, boundary included.
    function testFuzz_fibonacciOptimizedMatchesNaive(uint256 n) public view {
        n = bound(n, 0, 370);
        assertEq(_fib(fibOptimized, n), _fib(fibNaive, n));
    }

    /// @notice The domain boundary: fib(370) is the largest value
    ///   that fits, so both solutions return it exactly and both
    ///   revert one step past it instead of wrapping. A hostile
    ///   huge n also reverts fast — the naive loop overflows at
    ///   fib(371) long before it could run away.
    function test_fibonacciDomainBoundary() public {
        uint256 fib370 = 94611056096305838013295371573764256526437182762229865607320618320601813254535;
        assertEq(_fib(fibOptimized, 370), fib370);
        assertEq(_fib(fibNaive, 370), fib370);

        vm.expectRevert(abi.encodeWithSelector(FibonacciOptimized.FibonacciOverflow.selector, 371));
        fibOptimized.solve(abi.encode(uint256(371)));
        vm.expectRevert();
        fibNaive.solve(abi.encode(uint256(371)));
        vm.expectRevert(abi.encodeWithSelector(FibonacciOptimized.FibonacciOverflow.selector, type(uint256).max));
        fibOptimized.solve(abi.encode(type(uint256).max));
        vm.expectRevert();
        fibNaive.solve(abi.encode(type(uint256).max));
    }

    function _fib(FibonacciOptimized solution, uint256 n) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(n)), (uint256));
    }

    function _fib(FibonacciNaive solution, uint256 n) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(n)), (uint256));
    }

    function test_sqrtKnownValues() public view {
        assertEq(_sqrt(sqrtOptimized, 0), 0);
        assertEq(_sqrt(sqrtOptimized, 1), 1);
        // One below a perfect square is where the floor bites.
        assertEq(_sqrt(sqrtOptimized, 3), 1);
        assertEq(_sqrt(sqrtOptimized, 15), 3);
        assertEq(_sqrt(sqrtOptimized, 16), 4);
        assertEq(_sqrt(sqrtOptimized, 1e18), 1e9);
        assertEq(_sqrt(sqrtNaive, 1e18), 1e9);
    }

    /// @notice Newton's method is only trustworthy because this
    ///   fuzz proves it against the binary search over the whole
    ///   uint256 range, and independently checks the defining
    ///   property r^2 <= x < (r+1)^2 in division form — the form
    ///   that cannot overflow at the top of the range, where
    ///   (r+1)^2 itself would wrap.
    function testFuzz_sqrtOptimizedMatchesNaiveAndProperty(uint256 x) public view {
        uint256 r = _sqrt(sqrtOptimized, x);
        assertEq(r, _sqrt(sqrtNaive, x));
        if (x == 0) {
            assertEq(r, 0);
        } else {
            assertLe(r, x / r, "r^2 must not exceed x");
            assertLt(x / (r + 1), r + 1, "x must stay below (r+1)^2");
        }
    }

    /// @notice The top of the range: sqrt(2^256 - 1) is exactly
    ///   2^128 - 1, and the perfect square just below it,
    ///   (2^128 - 1)^2, must not round up. Both solutions return
    ///   these exactly — there is no domain boundary to revert at,
    ///   unlike Fibonacci.
    function test_sqrtTopOfRange() public view {
        uint256 maxRoot = (1 << 128) - 1;
        assertEq(_sqrt(sqrtOptimized, type(uint256).max), maxRoot);
        assertEq(_sqrt(sqrtNaive, type(uint256).max), maxRoot);
        assertEq(_sqrt(sqrtOptimized, maxRoot * maxRoot), maxRoot);
        assertEq(_sqrt(sqrtOptimized, maxRoot * maxRoot - 1), maxRoot - 1);
        assertEq(_sqrt(sqrtNaive, maxRoot * maxRoot - 1), maxRoot - 1);
    }

    function _sqrt(SqrtOptimized solution, uint256 x) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(x)), (uint256));
    }

    function _sqrt(SqrtNaive solution, uint256 x) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(x)), (uint256));
    }

    /// @notice The square root vectors scored in the arena itself.
    ///   Split from the combined example test above: holding a
    ///   fifth challenge's ids and scores in that frame overflowed
    ///   the compiler stack.
    function test_sqrtVectorsScoreAndGolfWins() public {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.sqrtVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.SQRT_TITLE, inputs, expected, ExampleChallenges.SQRT_GAS_CAP, block.timestamp + 1 days
        );
        vm.prank(makeAddr("alice"));
        uint256 naiveScore = arena.submit(id, address(sqrtNaive));
        vm.prank(makeAddr("bob"));
        uint256 golfScore = arena.submit(id, address(sqrtOptimized));
        assertLt(golfScore, naiveScore);
        // Convergence rate, not a constant factor: ten vectors
        // from 0 to 2^256 - 1, and Newton settles each in a
        // handful of steps where binary search always pays 128.
        assertLt(golfScore * 3, naiveScore);
    }

    function test_powerKnownValues() public view {
        // The empty product: anything to the power 0 is 1,
        // including 0 ** 0 by the stated convention.
        assertEq(_power(powerOptimized, 0, 0), 1);
        assertEq(_power(powerNaive, 0, 0), 1);
        assertEq(_power(powerOptimized, 0, 5), 0);
        assertEq(_power(powerOptimized, 2, 10), 1024);
        assertEq(_power(powerOptimized, 3, 20), 3_486_784_401);
        assertEq(_power(powerNaive, 10, 30), 1e30);
        assertEq(_power(powerOptimized, 1, 500), 1);
    }

    /// @notice Squaring is only trustworthy because this fuzz
    ///   proves it against the naive loop and the independent
    ///   reference. Bounds keep every result inside uint256
    ///   (100 ** 30 = 1e60) so the comparison is about the
    ///   answer, not about who reverts first.
    function testFuzz_powerOptimizedMatchesNaiveAndReference(uint256 base, uint256 exponent) public view {
        base = bound(base, 0, 100);
        exponent = bound(exponent, 0, 30);
        uint256 result = _power(powerOptimized, base, exponent);
        assertEq(result, _power(powerNaive, base, exponent));
        assertEq(result, ExampleChallenges.referencePower(base, exponent));
    }

    /// @notice The domain edges: 2 ** 255 and 10 ** 77 are the
    ///   largest powers of two and ten that fit, so both
    ///   solutions return them exactly and both revert one step
    ///   past. A huge base to the power 1 must return the base —
    ///   the squaring loop never squares a factor it will not
    ///   use, so it cannot overflow on an answer that fits.
    function test_powerDomainBoundary() public {
        assertEq(_power(powerOptimized, 2, 255), 1 << 255);
        assertEq(_power(powerNaive, 2, 255), 1 << 255);
        assertEq(_power(powerOptimized, 10, 77), 1e77);
        assertEq(_power(powerOptimized, type(uint256).max, 1), type(uint256).max);
        assertEq(_power(powerOptimized, type(uint256).max, 0), 1);

        vm.expectRevert();
        powerOptimized.solve(abi.encode(uint256(2), uint256(256)));
        vm.expectRevert();
        powerNaive.solve(abi.encode(uint256(2), uint256(256)));
        vm.expectRevert();
        powerOptimized.solve(abi.encode(uint256(10), uint256(78)));
        vm.expectRevert();
        powerNaive.solve(abi.encode(uint256(10), uint256(78)));
    }

    function _power(PowerOptimized solution, uint256 base, uint256 exponent) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(base, exponent)), (uint256));
    }

    function _power(PowerNaive solution, uint256 base, uint256 exponent) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(base, exponent)), (uint256));
    }

    /// @notice The power vectors scored in the arena itself, in
    ///   their own frame like the square root vectors above.
    function test_powerVectorsScoreAndGolfWins() public {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.powerVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.POWER_TITLE, inputs, expected, ExampleChallenges.POWER_GAS_CAP, block.timestamp + 1 days
        );
        vm.prank(makeAddr("alice"));
        uint256 naiveScore = arena.submit(id, address(powerNaive));
        vm.prank(makeAddr("bob"));
        uint256 golfScore = arena.submit(id, address(powerOptimized));
        assertLt(golfScore, naiveScore);
        // Algorithmic gap, not a constant factor: exponents up
        // to 500 cost the loop one multiplication each, while
        // squaring pays per bit of the exponent.
        assertLt(golfScore * 3, naiveScore);
    }

    function test_triangularKnownValues() public view {
        // The empty sum, then values a reader can check by hand.
        assertEq(_triangular(triangularOptimized, 0), 0);
        assertEq(_triangular(triangularNaive, 0), 0);
        assertEq(_triangular(triangularOptimized, 1), 1);
        assertEq(_triangular(triangularOptimized, 10), 55);
        assertEq(_triangular(triangularNaive, 100), 5_050);
        assertEq(_triangular(triangularOptimized, 1000), 500_500);
        assertEq(_triangular(triangularOptimized, 2000), 2_001_000);
    }

    /// @notice The closed form is only trustworthy because this
    ///   fuzz proves it against the naive loop and the
    ///   independent reference. The bound keeps the loop cheap;
    ///   the property fuzz below covers the full domain.
    function testFuzz_triangularOptimizedMatchesNaiveAndReference(uint256 n) public view {
        n = bound(n, 0, 2000);
        uint256 result = _triangular(triangularOptimized, n);
        assertEq(result, _triangular(triangularNaive, n));
        assertEq(result, ExampleChallenges.referenceTriangular(n));
    }

    /// @notice Over the whole domain the loop cannot reach, the
    ///   defining recurrence still can: T(n) - T(n - 1) = n for
    ///   every n whose answer fits. A wrong pairing or a
    ///   division applied to the odd factor breaks this at once.
    function testFuzz_triangularRecurrenceOverFullDomain(uint256 n) public view {
        n = bound(n, 1, 481231938336009023090067544955250113853);
        assertEq(_triangular(triangularOptimized, n) - _triangular(triangularOptimized, n - 1), n);
    }

    /// @notice The domain edge: the largest n whose triangular
    ///   number fits in a uint256 returns exactly, and one step
    ///   past it reverts. The edge is odd, so the expected value
    ///   is written in the opposite factor order from the
    ///   solution's branch. The naive loop is not exercised
    ///   here — finishing it is precisely what the closed form
    ///   makes unnecessary.
    function test_triangularDomainBoundary() public {
        uint256 maxN = 481231938336009023090067544955250113853;
        assertEq(_triangular(triangularOptimized, maxN), maxN * ((maxN + 1) / 2));
        // Even n just inside the edge, where dividing first is
        // what keeps the product from overflowing early.
        assertEq(_triangular(triangularOptimized, maxN - 1), ((maxN - 1) / 2) * maxN);

        vm.expectRevert();
        triangularOptimized.solve(abi.encode(maxN + 1));
        vm.expectRevert();
        triangularOptimized.solve(abi.encode(type(uint256).max));
    }

    function _triangular(TriangularOptimized solution, uint256 n) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(n)), (uint256));
    }

    function _triangular(TriangularNaive solution, uint256 n) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(n)), (uint256));
    }

    /// @notice The triangular vectors scored in the arena itself,
    ///   in their own frame like the power vectors above.
    function test_triangularVectorsScoreAndGolfWins() public {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.triangularVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.TRIANGULAR_TITLE,
            inputs,
            expected,
            ExampleChallenges.TRIANGULAR_GAS_CAP,
            block.timestamp + 1 days
        );
        vm.prank(makeAddr("alice"));
        uint256 naiveScore = arena.submit(id, address(triangularNaive));
        vm.prank(makeAddr("bob"));
        uint256 golfScore = arena.submit(id, address(triangularOptimized));
        assertLt(golfScore, naiveScore);
        // Closed form, not a constant factor: vectors up to
        // n = 1_000 cost the loop one addition per term, while
        // the pairing pays one multiplication per vector.
        assertLt(golfScore * 5, naiveScore);
    }

    function test_gcdKnownValues() public view {
        // The zero conventions, then textbook pairs.
        assertEq(_gcd(gcdOptimized, 0, 0), 0);
        assertEq(_gcd(gcdNaive, 0, 0), 0);
        assertEq(_gcd(gcdOptimized, 0, 7), 7);
        assertEq(_gcd(gcdOptimized, 7, 0), 7);
        assertEq(_gcd(gcdOptimized, 48, 36), 12);
        assertEq(_gcd(gcdNaive, 1071, 462), 21);
        assertEq(_gcd(gcdOptimized, 270, 192), 6);
        assertEq(_gcd(gcdOptimized, 9999, 3333), 3333);
        assertEq(_gcd(gcdOptimized, 1000, 999), 1);
        // Full-width words only the remainder form can reach:
        // a power of two against half of it, and the largest
        // word against itself and against zero.
        assertEq(_gcd(gcdOptimized, 1 << 255, 1 << 254), 1 << 254);
        assertEq(_gcd(gcdOptimized, type(uint256).max, type(uint256).max), type(uint256).max);
        assertEq(_gcd(gcdOptimized, 0, type(uint256).max), type(uint256).max);
    }

    /// @notice The remainder form is only trustworthy because
    ///   this fuzz proves it against the subtraction loop and
    ///   the independent divisor search. The bound keeps both
    ///   references cheap; the property fuzz below covers the
    ///   full domain.
    function testFuzz_gcdOptimizedMatchesNaiveAndReference(uint256 a, uint256 b) public view {
        a = bound(a, 0, 2000);
        b = bound(b, 0, 2000);
        uint256 result = _gcd(gcdOptimized, a, b);
        assertEq(result, _gcd(gcdNaive, a, b));
        assertEq(result, ExampleChallenges.referenceGcd(a, b));
    }

    /// @notice Over the whole 256-bit domain, where neither
    ///   reference can follow, the defining properties still
    ///   can: the result divides both inputs, the order of the
    ///   inputs does not matter, and scaling both inputs scales
    ///   the answer. A remainder taken the wrong way round
    ///   breaks divisibility at once.
    function testFuzz_gcdPropertiesOverFullDomain(uint256 a, uint256 b, uint256 k) public view {
        uint256 result = _gcd(gcdOptimized, a, b);
        assertEq(result, _gcd(gcdOptimized, b, a));
        if (result != 0) {
            assertEq(a % result, 0);
            assertEq(b % result, 0);
        } else {
            assertEq(a, 0);
            assertEq(b, 0);
        }
        k = bound(k, 1, 1000);
        uint256 smallA = bound(a, 0, 1e12);
        uint256 smallB = bound(b, 0, 1e12);
        assertEq(_gcd(gcdOptimized, k * smallA, k * smallB), k * _gcd(gcdOptimized, smallA, smallB));
    }

    function _gcd(GcdOptimized solution, uint256 a, uint256 b) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(a, b)), (uint256));
    }

    function _gcd(GcdNaive solution, uint256 a, uint256 b) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(a, b)), (uint256));
    }

    /// @notice The gcd vectors scored in the arena itself, in
    ///   their own frame like the triangular vectors above.
    function test_gcdVectorsScoreAndGolfWins() public {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.gcdVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.GCD_TITLE, inputs, expected, ExampleChallenges.GCD_GAS_CAP, block.timestamp + 1 days
        );
        vm.prank(makeAddr("alice"));
        uint256 naiveScore = arena.submit(id, address(gcdNaive));
        vm.prank(makeAddr("bob"));
        uint256 golfScore = arena.submit(id, address(gcdOptimized));
        assertLt(golfScore, naiveScore);
        // Algorithmic gap, not a constant factor: the (1000, 999)
        // vector alone costs the subtraction form a thousand
        // steps, while the remainder form pays per bit.
        assertLt(golfScore * 5, naiveScore);
    }

    function test_reverseBitsKnownValues() public view {
        // Fixed points: the empty word and the full word mirror
        // to themselves.
        assertEq(_reverse(reverseOptimized, 0), 0);
        assertEq(_reverse(reverseNaive, 0), 0);
        assertEq(_reverse(reverseOptimized, type(uint256).max), type(uint256).max);
        // Single bits land at the mirrored index.
        assertEq(_reverse(reverseOptimized, 1), uint256(1) << 255);
        assertEq(_reverse(reverseOptimized, uint256(1) << 255), 1);
        assertEq(_reverse(reverseOptimized, 2), uint256(1) << 254);
        assertEq(_reverse(reverseNaive, 3), (uint256(1) << 255) | (uint256(1) << 254));
        // The alternating patterns mirror into each other.
        assertEq(
            _reverse(reverseOptimized, 0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa),
            0x5555555555555555555555555555555555555555555555555555555555555555
        );
        assertEq(
            _reverse(reverseOptimized, 0x5555555555555555555555555555555555555555555555555555555555555555),
            0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
        );
    }

    /// @notice The SWAR swaps are only trustworthy because this
    ///   fuzz proves them against the bit loop and the
    ///   independent bit-placement reference over the full
    ///   256-bit domain — a wrong mask digit breaks some input
    ///   here even when the hand-checked vectors pass.
    function testFuzz_reverseBitsOptimizedMatchesNaiveAndReference(uint256 x) public view {
        uint256 result = _reverse(reverseOptimized, x);
        assertEq(result, _reverse(reverseNaive, x));
        assertEq(result, ExampleChallenges.referenceReverseBits(x));
    }

    /// @notice The defining properties over the full domain:
    ///   mirroring twice is the identity, the set-bit count is
    ///   preserved, and mirroring distributes over XOR — the
    ///   permutation is linear, so any stage that dropped or
    ///   duplicated a bit breaks one of these at once.
    function testFuzz_reverseBitsPropertiesOverFullDomain(uint256 x, uint256 y) public view {
        uint256 result = _reverse(reverseOptimized, x);
        assertEq(_reverse(reverseOptimized, result), x);
        assertEq(ExampleChallenges.referencePopCount(result), ExampleChallenges.referencePopCount(x));
        assertEq(_reverse(reverseOptimized, x ^ y), result ^ _reverse(reverseOptimized, y));
    }

    function _reverse(ReverseBitsOptimized solution, uint256 x) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(x)), (uint256));
    }

    function _reverse(ReverseBitsNaive solution, uint256 x) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(x)), (uint256));
    }

    function test_leadingZerosKnownValues() public view {
        // The convention case: the whole word is leading zeros.
        assertEq(_clz(clzOptimized, 0), 256);
        assertEq(_clz(clzNaive, 0), 256);
        // Small inputs carry almost a full word of zeros.
        assertEq(_clz(clzOptimized, 1), 255);
        assertEq(_clz(clzOptimized, 2), 254);
        assertEq(_clz(clzOptimized, 3), 254);
        // The byte boundary: 255 fills one byte, 256 needs two.
        assertEq(_clz(clzOptimized, 255), 248);
        assertEq(_clz(clzOptimized, 256), 247);
        assertEq(_clz(clzNaive, 256), 247);
        // The half-word boundary and the top-bit cases.
        assertEq(_clz(clzOptimized, (uint256(1) << 128) - 1), 128);
        assertEq(_clz(clzOptimized, uint256(1) << 128), 127);
        assertEq(_clz(clzOptimized, uint256(1) << 255), 0);
        assertEq(_clz(clzOptimized, type(uint256).max), 0);
    }

    /// @notice The eight halving questions are only trustworthy
    ///   because this fuzz proves them against the bit scan and
    ///   the independent bit-length reference over the full
    ///   256-bit domain — a wrong threshold breaks some input
    ///   here even when the hand-checked vectors pass.
    function testFuzz_leadingZerosOptimizedMatchesNaiveAndReference(uint256 x) public view {
        uint256 result = _clz(clzOptimized, x);
        assertEq(result, _clz(clzNaive, x));
        assertEq(result, ExampleChallenges.referenceLeadingZeros(x));
    }

    /// @notice The defining properties over the full domain: the
    ///   count never exceeds 256, shifting a non-zero word up by
    ///   its count puts the highest set bit at the very top, and
    ///   every single-bit word 2^k counts exactly 255 - k — any
    ///   stage that miscounts a block breaks one of these.
    function testFuzz_leadingZerosPropertiesOverFullDomain(uint256 x, uint8 k) public view {
        uint256 result = _clz(clzOptimized, x);
        assertLe(result, 256);
        if (x != 0) {
            assertEq((x << result) >> 255, 1);
            assertEq(_clz(clzOptimized, x >> 1), result + 1);
        }
        assertEq(_clz(clzOptimized, uint256(1) << k), 255 - uint256(k));
    }

    function _clz(LeadingZerosOptimized solution, uint256 x) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(x)), (uint256));
    }

    function _clz(LeadingZerosNaive solution, uint256 x) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(x)), (uint256));
    }

    function test_digitalRootKnownValues() public view {
        // The two special cases: zero roots to zero, and a
        // multiple of nine roots to nine, never to zero.
        assertEq(_root(rootOptimized, 0), 0);
        assertEq(_root(rootNaive, 0), 0);
        assertEq(_root(rootOptimized, 9), 9);
        assertEq(_root(rootOptimized, 18), 9);
        assertEq(_root(rootOptimized, 99), 9);
        // Single digits are their own root; textbook chains.
        assertEq(_root(rootOptimized, 7), 7);
        assertEq(_root(rootOptimized, 10), 1);
        assertEq(_root(rootOptimized, 12345), 6);
        assertEq(_root(rootNaive, 12345), 6);
        // Full width: the largest power of ten that fits roots
        // to 1, one below it (77 nines) roots to 9, and the top
        // of the range agrees with the digit-sum reference.
        assertEq(_root(rootOptimized, uint256(10) ** 77), 1);
        assertEq(_root(rootOptimized, uint256(10) ** 77 - 1), 9);
        assertEq(_root(rootOptimized, type(uint256).max), ExampleChallenges.referenceDigitalRoot(type(uint256).max));
        assertEq(_root(rootNaive, type(uint256).max), ExampleChallenges.referenceDigitalRoot(type(uint256).max));
    }

    /// @notice The mod-nine shortcut is only trustworthy because
    ///   this fuzz proves it against the digit-sum loop and the
    ///   definitional reference over the full 256-bit domain —
    ///   the multiples of nine and the zero case are exactly
    ///   where a careless `x % 9` goes wrong.
    function testFuzz_digitalRootOptimizedMatchesNaiveAndReference(uint256 x) public view {
        uint256 result = _root(rootOptimized, x);
        assertEq(result, _root(rootNaive, x));
        assertEq(result, ExampleChallenges.referenceDigitalRoot(x));
    }

    /// @notice The defining properties over the full domain: the
    ///   root is a single digit, it is zero only for zero, it is
    ///   congruent to the input modulo nine (the fact the whole
    ///   shortcut rests on), and rooting a root changes nothing.
    function testFuzz_digitalRootPropertiesOverFullDomain(uint256 x) public view {
        uint256 result = _root(rootOptimized, x);
        assertLe(result, 9);
        assertEq(result == 0, x == 0);
        assertEq(result % 9, x % 9);
        assertEq(_root(rootOptimized, result), result);
    }

    function _root(DigitalRootOptimized solution, uint256 x) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(x)), (uint256));
    }

    function _root(DigitalRootNaive solution, uint256 x) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(x)), (uint256));
    }

    function test_parityKnownValues() public view {
        // Even counts: zero, a pair, a full byte, the full word
        // (256 set bits) and the alternating pattern (128).
        assertEq(_parity(parityOptimized, 0), 0);
        assertEq(_parity(parityNaive, 0), 0);
        assertEq(_parity(parityOptimized, 3), 0);
        assertEq(_parity(parityOptimized, 0xff), 0);
        assertEq(_parity(parityOptimized, type(uint256).max), 0);
        assertEq(_parity(parityNaive, type(uint256).max), 0);
        assertEq(_parity(parityOptimized, 0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa), 0);
        // Odd counts: a single bit at each end of the word, and
        // the irregular vector word.
        assertEq(_parity(parityOptimized, 1), 1);
        assertEq(_parity(parityOptimized, uint256(1) << 255), 1);
        assertEq(_parity(parityNaive, uint256(1) << 255), 1);
        assertEq(
            _parity(parityOptimized, 0x1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdee),
            ExampleChallenges.referenceParity(0x1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdee)
        );
    }

    /// @notice The XOR fold is only trustworthy because this fuzz
    ///   proves it against the bit loop and the count-modulo-two
    ///   reference over the full 256-bit domain — a fold that
    ///   dropped a shift would still answer most small inputs
    ///   correctly and fail only where high bits matter.
    function testFuzz_parityOptimizedMatchesNaiveAndReference(uint256 x) public view {
        uint256 result = _parity(parityOptimized, x);
        assertEq(result, _parity(parityNaive, x));
        assertEq(result, ExampleChallenges.referenceParity(x));
    }

    /// @notice The defining properties over the full domain: the
    ///   answer is a single bit, flipping any one bit of the
    ///   input flips it, XORing two words XORs their parities,
    ///   and mirroring the word changes nothing.
    function testFuzz_parityPropertiesOverFullDomain(uint256 x, uint256 y, uint8 k) public view {
        uint256 result = _parity(parityOptimized, x);
        assertLe(result, 1);
        assertEq(_parity(parityOptimized, x ^ (uint256(1) << k)), result ^ 1);
        assertEq(_parity(parityOptimized, x ^ y), result ^ _parity(parityOptimized, y));
        assertEq(_parity(parityOptimized, ExampleChallenges.referenceReverseBits(x)), result);
    }

    function _parity(ParityOptimized solution, uint256 x) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(x)), (uint256));
    }

    function _parity(ParityNaive solution, uint256 x) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(x)), (uint256));
    }

    function test_powerOfTwoKnownValues() public view {
        // Zero is not a power of two — the case the golfed form
        // must special-case, since 0 & (0 - 1) is also zero.
        assertEq(_pow2(pow2Optimized, 0), 0);
        assertEq(_pow2(pow2Naive, 0), 0);
        // Single bits at each end of the word and in the middle.
        assertEq(_pow2(pow2Optimized, 1), 1);
        assertEq(_pow2(pow2Optimized, uint256(1) << 128), 1);
        assertEq(_pow2(pow2Optimized, uint256(1) << 255), 1);
        assertEq(_pow2(pow2Naive, uint256(1) << 255), 1);
        // Near misses: one above a power, a full byte, the
        // full word.
        assertEq(_pow2(pow2Optimized, 3), 0);
        assertEq(_pow2(pow2Optimized, (uint256(1) << 128) + 1), 0);
        assertEq(_pow2(pow2Optimized, 0xff), 0);
        assertEq(_pow2(pow2Optimized, type(uint256).max), 0);
    }

    /// @notice The clear-lowest-bit form is only trustworthy
    ///   because this fuzz proves it against the bit count and
    ///   the halving reference over the full 256-bit domain —
    ///   dropping the zero check would pass every input except
    ///   zero itself, and no small-input test would notice a
    ///   second set bit hiding at the top of the word.
    function testFuzz_powerOfTwoOptimizedMatchesNaiveAndReference(uint256 x) public view {
        uint256 result = _pow2(pow2Optimized, x);
        assertEq(result, _pow2(pow2Naive, x));
        assertEq(result, ExampleChallenges.referencePowerOfTwo(x));
    }

    /// @notice The defining properties over the full domain: the
    ///   answer is a single bit; every single-bit word answers
    ///   one and adding any second bit answers zero; doubling a
    ///   power of two (below the top bit) stays a power of two;
    ///   and the answer agrees with the popcount being one.
    function testFuzz_powerOfTwoPropertiesOverFullDomain(uint256 x, uint8 k, uint8 j) public view {
        uint256 result = _pow2(pow2Optimized, x);
        assertLe(result, 1);
        assertEq(_pow2(pow2Optimized, uint256(1) << k), 1);
        if (j != k) {
            assertEq(_pow2(pow2Optimized, (uint256(1) << k) | (uint256(1) << j)), 0);
        }
        if (result == 1 && x < uint256(1) << 255) {
            assertEq(_pow2(pow2Optimized, x * 2), 1);
        }
        assertEq(result, ExampleChallenges.referencePopCount(x) == 1 ? 1 : 0);
    }

    function _pow2(PowerOfTwoOptimized solution, uint256 x) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(x)), (uint256));
    }

    function _pow2(PowerOfTwoNaive solution, uint256 x) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(x)), (uint256));
    }

    function test_byteSwapKnownValues() public view {
        // Fixed points: zero and the full word mirror to
        // themselves.
        assertEq(_swap(swapOptimized, 0), 0);
        assertEq(_swap(swapOptimized, type(uint256).max), type(uint256).max);
        // Single bytes at each end of the word swap ends.
        assertEq(_swap(swapOptimized, 1), uint256(1) << 248);
        assertEq(_swap(swapOptimized, uint256(1) << 248), 1);
        assertEq(_swap(swapNaive, 0xff), uint256(0xff) << 248);
        // Counting bytes 1..32 from the top reverses to 32..1.
        assertEq(
            _swap(swapOptimized, 0x0102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f20),
            0x201f1e1d1c1b1a191817161514131211100f0e0d0c0b0a090807060504030201
        );
        // The alternating byte pattern flips phase.
        assertEq(
            _swap(swapOptimized, 0x00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff),
            0xff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00
        );
    }

    /// @notice The swap network is only trustworthy because
    ///   this fuzz proves it against the per-byte placement
    ///   loop and the append reference over the full 256-bit
    ///   domain — one wrong mask bit would move a single byte
    ///   to the wrong index and no small-input test would
    ///   notice.
    function testFuzz_byteSwapOptimizedMatchesNaiveAndReference(uint256 x) public view {
        uint256 result = _swap(swapOptimized, x);
        assertEq(result, _swap(swapNaive, x));
        assertEq(result, ExampleChallenges.referenceByteSwap(x));
    }

    /// @notice The defining properties over the full domain:
    ///   swapping twice returns the original word; the set-bit
    ///   count is preserved; the byte at index k lands at index
    ///   31 - k; a lone byte moves to its mirrored index; and
    ///   the swap distributes over XOR, because it only moves
    ///   bytes and never mixes them.
    function testFuzz_byteSwapPropertiesOverFullDomain(uint256 x, uint256 y, uint8 k, uint8 b) public view {
        uint256 result = _swap(swapOptimized, x);
        assertEq(_swap(swapOptimized, result), x);
        assertEq(ExampleChallenges.referencePopCount(result), ExampleChallenges.referencePopCount(x));
        uint256 index = k % 32;
        assertEq((result >> ((31 - index) * 8)) & 0xff, (x >> (index * 8)) & 0xff);
        assertEq(_swap(swapOptimized, uint256(b) << (index * 8)), uint256(b) << ((31 - index) * 8));
        assertEq(_swap(swapOptimized, x ^ y), result ^ _swap(swapOptimized, y));
    }

    function _swap(ByteSwapOptimized solution, uint256 x) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(x)), (uint256));
    }

    function _swap(ByteSwapNaive solution, uint256 x) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(x)), (uint256));
    }

    function test_trailingZerosKnownValues() public view {
        // The convention: zero is all trailing zeros.
        assertEq(_ctz(ctzOptimized, 0), 256);
        assertEq(_ctz(ctzNaive, 0), 256);
        // Odd words answer for free.
        assertEq(_ctz(ctzOptimized, 1), 0);
        assertEq(_ctz(ctzOptimized, type(uint256).max), 0);
        assertEq(_ctz(ctzNaive, 0xdeadbeef), 0);
        // Small counts a reader can check by hand.
        assertEq(_ctz(ctzOptimized, 2), 1);
        assertEq(_ctz(ctzOptimized, 12), 2);
        assertEq(_ctz(ctzOptimized, 0xff00), 8);
        // Powers of two count their own height, up to the top.
        assertEq(_ctz(ctzOptimized, uint256(1) << 100), 100);
        assertEq(_ctz(ctzOptimized, uint256(1) << 255), 255);
        assertEq(_ctz(ctzNaive, uint256(1) << 255), 255);
        // Parked blocks count the empty space below them.
        assertEq(_ctz(ctzOptimized, uint256(0xff) << 248), 248);
        assertEq(_ctz(ctzOptimized, uint256(3) << 100), 100);
        assertEq(_ctz(ctzOptimized, uint256(0xdeadbeef) << 40), 40);
        // Irregular word ending in 0x3200: a zero byte, then
        // 0x32 = 0b00110010 contributes one more.
        assertEq(_ctz(ctzOptimized, 0x0123456789abcdeffedcba98765432100123456789abcdeffedcba9876543200), 9);
    }

    /// @notice The halving search is only trustworthy because
    ///   this fuzz proves it against the upward bit scan and
    ///   the division reference over the full 256-bit domain —
    ///   one wrong block mask would miscount exactly the
    ///   words whose lowest set bit sits in that block.
    function testFuzz_trailingZerosOptimizedMatchesNaiveAndReference(uint256 x) public view {
        uint256 result = _ctz(ctzOptimized, x);
        assertEq(result, _ctz(ctzNaive, x));
        assertEq(result, ExampleChallenges.referenceTrailingZeros(x));
    }

    /// @notice The defining properties over the full domain:
    ///   the count never exceeds the word; zero counts 256 and
    ///   odd words count 0; a lone bit counts its own height;
    ///   shifting the zeros away leaves an odd word; shifting
    ///   zeros in adds to the count while the lowest set bit
    ///   stays inside the word; and isolating the lowest set
    ///   bit does not change the count.
    function testFuzz_trailingZerosPropertiesOverFullDomain(uint256 x, uint8 k) public view {
        uint256 result = _ctz(ctzOptimized, x);
        assertLe(result, 256);
        if (x == 0) {
            assertEq(result, 256);
        } else {
            assertLt(result, 256);
            assertEq((x >> result) & 1, 1);
            assertEq(_ctz(ctzOptimized, x & (~x + 1)), result);
            uint256 shift = k % (256 - result);
            assertEq(_ctz(ctzOptimized, x << shift), result + shift);
        }
        if (x % 2 == 1) assertEq(result, 0);
        assertEq(_ctz(ctzOptimized, uint256(1) << k), k);
    }

    function _ctz(TrailingZerosOptimized solution, uint256 x) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(x)), (uint256));
    }

    function _ctz(TrailingZerosNaive solution, uint256 x) internal view returns (uint256) {
        return abi.decode(solution.solve(abi.encode(x)), (uint256));
    }

    /// @notice The reverse-bits vectors scored in the arena
    ///   itself, in their own frame like the gcd vectors above.
    function test_reverseBitsVectorsScoreAndGolfWins() public {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.reverseBitsVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.REVERSE_BITS_TITLE,
            inputs,
            expected,
            ExampleChallenges.REVERSE_BITS_GAS_CAP,
            block.timestamp + 1 days
        );
        vm.prank(makeAddr("alice"));
        uint256 naiveScore = arena.submit(id, address(reverseNaive));
        vm.prank(makeAddr("bob"));
        uint256 golfScore = arena.submit(id, address(reverseOptimized));
        assertLt(golfScore, naiveScore);
        // Parallel gap, not a constant factor: the loop pays 256
        // iterations per vector while the swaps pay eight stages
        // however wide the word is.
        assertLt(golfScore * 5, naiveScore);
    }

    /// @notice The leading-zeros vectors scored in the arena
    ///   itself, in their own frame like the reverse-bits
    ///   vectors above.
    function test_leadingZerosVectorsScoreAndGolfWins() public {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.leadingZerosVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.LEADING_ZEROS_TITLE,
            inputs,
            expected,
            ExampleChallenges.LEADING_ZEROS_GAS_CAP,
            block.timestamp + 1 days
        );
        vm.prank(makeAddr("alice"));
        uint256 naiveScore = arena.submit(id, address(clzNaive));
        vm.prank(makeAddr("bob"));
        uint256 golfScore = arena.submit(id, address(clzOptimized));
        assertLt(golfScore, naiveScore);
        // Search gap, not a constant factor: the scan pays one
        // iteration per leading zero (the small vectors cost it
        // ~250 each) while the binary search pays eight
        // comparisons whatever the input.
        assertLt(golfScore * 5, naiveScore);
    }

    /// @notice The digital-root vectors scored in the arena
    ///   itself, in their own frame like the leading-zeros
    ///   vectors above.
    function test_digitalRootVectorsScoreAndGolfWins() public {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.digitalRootVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.DIGITAL_ROOT_TITLE,
            inputs,
            expected,
            ExampleChallenges.DIGITAL_ROOT_GAS_CAP,
            block.timestamp + 1 days
        );
        vm.prank(makeAddr("alice"));
        uint256 naiveScore = arena.submit(id, address(rootNaive));
        vm.prank(makeAddr("bob"));
        uint256 golfScore = arena.submit(id, address(rootOptimized));
        assertLt(golfScore, naiveScore);
        // Width gap, not a constant factor: the digit loop pays
        // a division and a remainder per decimal digit (the
        // full-width vectors cost it ~78 of each) while the
        // mod-nine form pays one remainder whatever the input.
        assertLt(golfScore * 2, naiveScore);
    }

    /// @notice The parity vectors scored in the arena itself, in
    ///   their own frame like the digital-root vectors above.
    function test_parityVectorsScoreAndGolfWins() public {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.parityVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.PARITY_TITLE, inputs, expected, ExampleChallenges.PARITY_GAS_CAP, block.timestamp + 1 days
        );
        vm.prank(makeAddr("alice"));
        uint256 naiveScore = arena.submit(id, address(parityNaive));
        vm.prank(makeAddr("bob"));
        uint256 golfScore = arena.submit(id, address(parityOptimized));
        assertLt(golfScore, naiveScore);
        // Parallel gap, not a constant factor: the loop pays 256
        // iterations per vector while the fold pays eight shifts
        // however wide the word is.
        assertLt(golfScore * 5, naiveScore);
    }

    /// @notice The power-of-two vectors scored in the arena
    ///   itself, in their own frame like the parity vectors
    ///   above.
    function test_powerOfTwoVectorsScoreAndGolfWins() public {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.powerOfTwoVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.POWER_OF_TWO_TITLE,
            inputs,
            expected,
            ExampleChallenges.POWER_OF_TWO_GAS_CAP,
            block.timestamp + 1 days
        );
        vm.prank(makeAddr("alice"));
        uint256 naiveScore = arena.submit(id, address(pow2Naive));
        vm.prank(makeAddr("bob"));
        uint256 golfScore = arena.submit(id, address(pow2Optimized));
        assertLt(golfScore, naiveScore);
        // Counting gap, not a constant factor: the loop pays 256
        // iterations per vector to learn a count the answer only
        // compares against one, while clearing the lowest set
        // bit pays one subtraction however wide the word is.
        assertLt(golfScore * 5, naiveScore);
    }

    /// @notice The byte-swap vectors scored in the arena
    ///   itself, in their own frame like the power-of-two
    ///   vectors above.
    function test_byteSwapVectorsScoreAndGolfWins() public {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.byteSwapVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.BYTE_SWAP_TITLE,
            inputs,
            expected,
            ExampleChallenges.BYTE_SWAP_GAS_CAP,
            block.timestamp + 1 days
        );
        vm.prank(makeAddr("alice"));
        uint256 naiveScore = arena.submit(id, address(swapNaive));
        vm.prank(makeAddr("bob"));
        uint256 golfScore = arena.submit(id, address(swapOptimized));
        assertLt(golfScore, naiveScore);
        // Placement gap: the loop pays two shifts, a mask and
        // an OR for each of the thirty-two bytes per vector,
        // while five masked swap steps move every byte at once
        // however the word is filled.
        assertLt(golfScore * 3, naiveScore);
    }

    /// @notice The trailing-zeros vectors scored in the arena
    ///   itself, in their own frame like the byte-swap
    ///   vectors above.
    function test_trailingZerosVectorsScoreAndGolfWins() public {
        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.trailingZerosVectors();
        uint256 id = arena.createChallenge(
            ExampleChallenges.TRAILING_ZEROS_TITLE,
            inputs,
            expected,
            ExampleChallenges.TRAILING_ZEROS_GAS_CAP,
            block.timestamp + 1 days
        );
        vm.prank(makeAddr("alice"));
        uint256 naiveScore = arena.submit(id, address(ctzNaive));
        vm.prank(makeAddr("bob"));
        uint256 golfScore = arena.submit(id, address(ctzOptimized));
        assertLt(golfScore, naiveScore);
        // Search gap: the scan pays one iteration per trailing
        // zero — the vectors park set bits at heights 40 to
        // 255 — while eight halving questions find the lowest
        // set bit however high it sits.
        assertLt(golfScore * 3, naiveScore);
    }
}
