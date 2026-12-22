// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

/// @title ExampleChallenges
/// @notice The canonical test vectors for the bundled example
///   challenges, shared by the deploy script, the demos and the
///   tests so every surface registers exactly the same challenge.
///   Expected hashes follow the arena convention:
///   `keccak256(abi.encode(output))` where output is the bytes the
///   solution returns (`abi.encode(result)` for the scalar
///   examples, `abi.encode(sorted)` for SortEight).
library ExampleChallenges {
    string internal constant SUM_TITLE = "Sum the array";
    string internal constant POPCOUNT_TITLE = "Count the set bits";
    string internal constant SORT_TITLE = "Sort eight numbers";
    string internal constant FIBONACCI_TITLE = "Fibonacci, fast";
    string internal constant SQRT_TITLE = "Square root, exactly";
    string internal constant POWER_TITLE = "Power, by squaring";
    string internal constant TRIANGULAR_TITLE = "Triangular, closed form";
    string internal constant GCD_TITLE = "GCD, by remainder";
    string internal constant REVERSE_BITS_TITLE = "Reverse the bits";
    string internal constant LEADING_ZEROS_TITLE = "Count the leading zeros";
    string internal constant DIGITAL_ROOT_TITLE = "Digital root, by nines";
    string internal constant PARITY_TITLE = "Parity, by folding";
    string internal constant POWER_OF_TWO_TITLE = "Power of two, one bit";
    string internal constant BYTE_SWAP_TITLE = "Byte swap, by halves";
    string internal constant TRAILING_ZEROS_TITLE = "Trailing zeros, by halves";

    /// @dev Per-vector caps: generous for the naive solutions (the
    ///   64-element sum, the 256-iteration bit loop, the 370-step
    ///   Fibonacci recurrence, the 128-step binary search, the
    ///   500-multiplication power loop, the 1_000-term triangular
    ///   accumulation, the 1_000-subtraction gcd, the 256-step
    ///   bit-reversal loop, the 256-step leading-zero scan, the 78-digit first pass of
    ///   the digital-root sum, the 256-iteration parity bit
    ///   loop, the 256-iteration power-of-two bit count, the
    ///   32-step byte-swap placement loop, the 256-step
    ///   trailing-zero scan), tight
    ///   enough that an accidental quadratic still fails.
    uint256 internal constant SUM_GAS_CAP = 200_000;
    uint256 internal constant POPCOUNT_GAS_CAP = 100_000;
    uint256 internal constant SORT_GAS_CAP = 50_000;
    uint256 internal constant FIBONACCI_GAS_CAP = 100_000;
    uint256 internal constant SQRT_GAS_CAP = 100_000;
    uint256 internal constant POWER_GAS_CAP = 100_000;
    uint256 internal constant TRIANGULAR_GAS_CAP = 200_000;
    uint256 internal constant GCD_GAS_CAP = 200_000;
    uint256 internal constant REVERSE_BITS_GAS_CAP = 100_000;
    uint256 internal constant LEADING_ZEROS_GAS_CAP = 100_000;
    uint256 internal constant DIGITAL_ROOT_GAS_CAP = 100_000;
    uint256 internal constant PARITY_GAS_CAP = 100_000;
    uint256 internal constant POWER_OF_TWO_GAS_CAP = 100_000;
    uint256 internal constant BYTE_SWAP_GAS_CAP = 100_000;
    uint256 internal constant TRAILING_ZEROS_GAS_CAP = 100_000;

    /// @notice SumArray vectors: a small array, a 64-element array
    ///   (where the calldata walk pulls away), and the empty array
    ///   (the edge case golfed loops most often get wrong).
    function sumVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[] memory small = new uint256[](3);
        small[0] = 1;
        small[1] = 2;
        small[2] = 3;
        uint256[] memory large = new uint256[](64);
        uint256 largeSum = 0;
        for (uint256 i = 0; i < large.length; ++i) {
            large[i] = i + 1;
            largeSum += i + 1;
        }
        uint256[] memory empty = new uint256[](0);

        inputs = new bytes[](3);
        inputs[0] = abi.encode(small);
        inputs[1] = abi.encode(large);
        inputs[2] = abi.encode(empty);
        expected = new bytes32[](3);
        expected[0] = _hash(6);
        expected[1] = _hash(largeSum);
        expected[2] = _hash(0);
    }

    /// @notice PopCount vectors: zero, one, a full byte, the full
    ///   word (256 — the count that needs the 9th bit), an
    ///   alternating pattern, and an irregular word whose count is
    ///   computed by the reference loop below, never hand-typed.
    function popCountVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[6] memory values = [
            uint256(0),
            uint256(1),
            uint256(0xff),
            type(uint256).max,
            0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            0x1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef
        ];
        inputs = new bytes[](values.length);
        expected = new bytes32[](values.length);
        for (uint256 i = 0; i < values.length; ++i) {
            inputs[i] = abi.encode(values[i]);
            expected[i] = _hash(referencePopCount(values[i]));
        }
    }

    /// @notice Deliberately boring bit-by-bit count used to derive
    ///   expected outputs; correctness by inspection beats clever.
    function referencePopCount(uint256 value) internal pure returns (uint256 count) {
        while (value != 0) {
            count += value & 1;
            value >>= 1;
        }
    }

    /// @notice SortEight vectors: reversed (worst case for bubble
    ///   sort, same fixed cost for the network), already sorted,
    ///   duplicates, all-equal, the extremes 0 and 2^256-1 in one
    ///   vector, and an irregular set. Expected outputs come from
    ///   the reference sort below, never hand-typed.
    function sortVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[8][6] memory cases;
        cases[0] = [uint256(8), 7, 6, 5, 4, 3, 2, 1];
        cases[1] = [uint256(1), 2, 3, 4, 5, 6, 7, 8];
        cases[2] = [uint256(5), 1, 5, 1, 5, 1, 5, 1];
        cases[3] = [uint256(42), 42, 42, 42, 42, 42, 42, 42];
        cases[4] = [type(uint256).max, 0, 1, type(uint256).max - 1, 2, 0, 7, 7];
        cases[5] = [uint256(91), 7, 53, 7, 1000000, 3, 88, 41];
        inputs = new bytes[](cases.length);
        expected = new bytes32[](cases.length);
        for (uint256 i = 0; i < cases.length; ++i) {
            inputs[i] = abi.encode(cases[i]);
            expected[i] = keccak256(abi.encode(abi.encode(referenceSort(cases[i]))));
        }
    }

    /// @notice Deliberately boring insertion sort used to derive
    ///   expected outputs; correctness by inspection beats clever.
    ///   Independent of both bundled solutions on purpose, so a
    ///   shared bug cannot make a wrong answer look expected.
    function referenceSort(uint256[8] memory values) internal pure returns (uint256[8] memory) {
        for (uint256 i = 1; i < 8; ++i) {
            uint256 key = values[i];
            uint256 j = i;
            while (j > 0 && values[j - 1] > key) {
                values[j] = values[j - 1];
                --j;
            }
            values[j] = key;
        }
        return values;
    }

    /// @notice Fibonacci vectors: the base cases, small values a
    ///   reader can check by hand, then growing n where the O(n)
    ///   loop and the O(log n) doubling pull apart, ending at the
    ///   domain boundary fib(370) — the largest value that fits.
    ///   Expected outputs come from the reference recurrence
    ///   below, never hand-typed.
    function fibonacciVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[8] memory values = [uint256(0), 1, 2, 10, 50, 100, 200, 370];
        inputs = new bytes[](values.length);
        expected = new bytes32[](values.length);
        for (uint256 i = 0; i < values.length; ++i) {
            inputs[i] = abi.encode(values[i]);
            expected[i] = _hash(referenceFibonacci(values[i]));
        }
    }

    /// @notice Deliberately boring recurrence used to derive
    ///   expected outputs; correctness by inspection beats clever.
    ///   Independent of both bundled solutions on purpose, so a
    ///   shared bug cannot make a wrong answer look expected.
    function referenceFibonacci(uint256 n) internal pure returns (uint256) {
        uint256 a = 0;
        uint256 b = 1;
        for (uint256 i = 0; i < n; ++i) {
            // The final step would compute fib(n + 1); at the
            // n = 370 boundary that value does not fit, so stop
            // updating b once the answer is already in hand.
            if (i + 1 == n) return b;
            (a, b) = (b, a + b);
        }
        return a;
    }

    /// @notice Square root vectors: the small cases a reader can
    ///   check by hand (perfect squares and one below them, where
    ///   the floor bites), then growing magnitudes ending at the
    ///   top of the range. Every root is known by construction —
    ///   the input is k^2, k^2 - 1, or 2^256 - 1 whose root is
    ///   2^128 - 1 — so no expected value is hand-typed from a
    ///   calculator or derived by a second implementation that
    ///   could share a bug with the first.
    function sqrtVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256 bigRoot = 1 << 127;
        uint256[10] memory values = [uint256(0), 1, 2, 3, 4, 15, 16, 1e18, bigRoot * bigRoot, type(uint256).max];
        uint256[10] memory roots = [uint256(0), 1, 1, 1, 2, 3, 4, 1e9, bigRoot, (1 << 128) - 1];
        inputs = new bytes[](values.length);
        expected = new bytes32[](values.length);
        for (uint256 i = 0; i < values.length; ++i) {
            inputs[i] = abi.encode(values[i]);
            expected[i] = _hash(roots[i]);
        }
    }

    /// @notice Power vectors: the empty-product edge cases a
    ///   reader can check by hand (0 ** 0 = 1 by convention,
    ///   0 ** 5 = 0), small powers, then exponents where the
    ///   O(exponent) loop and O(log exponent) squaring pull
    ///   apart, ending at the domain edges 2 ** 255 and 10 ** 77
    ///   — the largest powers of two and ten that fit — plus
    ///   1 ** 500, where the naive loop pays full price for
    ///   multiplying by one. Expected outputs come from the
    ///   reference loop below, never hand-typed.
    function powerVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[9] memory bases = [uint256(0), 0, 2, 3, 10, 2, 2, 10, 1];
        uint256[9] memory exponents = [uint256(0), 5, 10, 20, 30, 128, 255, 77, 500];
        inputs = new bytes[](bases.length);
        expected = new bytes32[](bases.length);
        for (uint256 i = 0; i < bases.length; ++i) {
            inputs[i] = abi.encode(bases[i], exponents[i]);
            expected[i] = _hash(referencePower(bases[i], exponents[i]));
        }
    }

    /// @notice Deliberately boring repeated multiplication used
    ///   to derive expected outputs; correctness by inspection
    ///   beats clever. Independent of both bundled solutions on
    ///   purpose, so a shared bug cannot make a wrong answer
    ///   look expected.
    function referencePower(uint256 base, uint256 exponent) internal pure returns (uint256 result) {
        result = 1;
        for (uint256 i = 0; i < exponent; ++i) {
            result *= base;
        }
    }

    /// @notice Triangular vectors: the empty sum and the first
    ///   terms a reader can check by hand, then growing n where
    ///   the O(n) accumulation and the O(1) closed form pull
    ///   apart, ending at n = 1_000 — a thousand additions
    ///   against one multiplication. The domain edge itself is
    ///   not a vector: the naive loop could never finish it
    ///   under any gas cap, which is precisely the lesson.
    ///   Expected outputs come from the reference loop below,
    ///   never hand-typed.
    function triangularVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[8] memory values = [uint256(0), 1, 2, 10, 100, 250, 500, 1000];
        inputs = new bytes[](values.length);
        expected = new bytes32[](values.length);
        for (uint256 i = 0; i < values.length; ++i) {
            inputs[i] = abi.encode(values[i]);
            expected[i] = _hash(referenceTriangular(values[i]));
        }
    }

    /// @notice Deliberately boring accumulation used to derive
    ///   expected outputs; correctness by inspection beats
    ///   clever. Independent of the closed form on purpose, so a
    ///   shared bug cannot make a wrong answer look expected.
    function referenceTriangular(uint256 n) internal pure returns (uint256 result) {
        for (uint256 i = 1; i <= n; ++i) {
            result += i;
        }
    }

    /// @notice GCD vectors: the zero conventions a reader can
    ///   check by hand, textbook pairs, a pair where one number
    ///   divides the other, and (1000, 999) — consecutive numbers
    ///   are the subtraction form's worst shape, a thousand steps
    ///   against the remainder form's three. Expected outputs
    ///   come from the reference search below, never hand-typed.
    function gcdVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[8] memory lefts = [uint256(0), 0, 7, 48, 1071, 270, 9999, 1000];
        uint256[8] memory rights = [uint256(0), 7, 0, 36, 462, 192, 3333, 999];
        inputs = new bytes[](lefts.length);
        expected = new bytes32[](lefts.length);
        for (uint256 i = 0; i < lefts.length; ++i) {
            inputs[i] = abi.encode(lefts[i], rights[i]);
            expected[i] = _hash(referenceGcd(lefts[i], rights[i]));
        }
    }

    /// @notice Deliberately boring divisor search used to derive
    ///   expected outputs; correctness by inspection beats clever.
    ///   Independent of both Euclid forms on purpose, so a shared
    ///   bug cannot make a wrong answer look expected. Only ever
    ///   run on the small vector values above.
    function referenceGcd(uint256 a, uint256 b) internal pure returns (uint256 result) {
        if (a == 0) return b;
        if (b == 0) return a;
        uint256 limit = a < b ? a : b;
        for (uint256 d = 1; d <= limit; ++d) {
            if (a % d == 0 && b % d == 0) result = d;
        }
    }

    /// @notice Reverse-bits vectors: the fixed points a reader can
    ///   check by hand (0 and the full word mirror to themselves),
    ///   single bits at each end (1 mirrors to the top bit and
    ///   back), the alternating patterns (0xaa.. mirrors to
    ///   0x55..), and an irregular word whose mirror comes from
    ///   the reference placement below, never hand-typed.
    function reverseBitsVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[8] memory values = [
            uint256(0),
            uint256(1),
            uint256(2),
            type(uint256).max,
            uint256(1) << 255,
            0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            0x5555555555555555555555555555555555555555555555555555555555555555,
            0x0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
        ];
        inputs = new bytes[](values.length);
        expected = new bytes32[](values.length);
        for (uint256 i = 0; i < values.length; ++i) {
            inputs[i] = abi.encode(values[i]);
            expected[i] = _hash(referenceReverseBits(values[i]));
        }
    }

    /// @notice Deliberately boring bit placement used to derive
    ///   expected outputs; correctness by inspection beats clever.
    ///   Independent of both bundled solutions on purpose — it
    ///   places each set bit at its mirrored index directly, where
    ///   the naive solution shifts and the golfed one swaps — so a
    ///   shared bug cannot make a wrong answer look expected.
    function referenceReverseBits(uint256 x) internal pure returns (uint256 result) {
        for (uint256 i = 0; i < 256; ++i) {
            if ((x >> i) & 1 == 1) {
                result |= uint256(1) << (255 - i);
            }
        }
    }

    /// @notice Leading-zeros vectors: the convention case (0 has
    ///   256 leading zeros), the smallest inputs where the scan
    ///   pays full price (1 and 2), a byte boundary pair (255 and
    ///   256, where the count steps 248 to 247), the half-word
    ///   boundary, and the top-bit cases that answer 0 at once.
    ///   Expected outputs come from the reference below, never
    ///   hand-typed.
    function leadingZerosVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[8] memory values = [
            uint256(0),
            uint256(1),
            uint256(2),
            uint256(255),
            uint256(256),
            (uint256(1) << 128) - 1,
            uint256(1) << 255,
            type(uint256).max
        ];
        inputs = new bytes[](values.length);
        expected = new bytes32[](values.length);
        for (uint256 i = 0; i < values.length; ++i) {
            inputs[i] = abi.encode(values[i]);
            expected[i] = _hash(referenceLeadingZeros(values[i]));
        }
    }

    /// @notice Deliberately boring definition used to derive
    ///   expected outputs: 256 minus the bit length, found by
    ///   shifting the value down until nothing is left.
    ///   Independent of both bundled solutions on purpose — the
    ///   naive one scans from the top, the golfed one binary
    ///   searches, this one measures from the bottom — so a
    ///   shared bug cannot make a wrong answer look expected.
    function referenceLeadingZeros(uint256 x) internal pure returns (uint256) {
        uint256 bitLength = 0;
        while (x != 0) {
            ++bitLength;
            x >>= 1;
        }
        return 256 - bitLength;
    }

    /// @notice Digital-root vectors: the two special cases a
    ///   reader can check by hand (0 roots to 0, 9 roots to 9 and
    ///   not to 0), a textbook chain (12345 -> 15 -> 6), then
    ///   full-width inputs where the digit loop pays for all 78
    ///   digits: the largest power of ten that fits (root 1), one
    ///   below it (77 nines, root 9), two irregular words, and
    ///   the top of the range. Expected outputs come from the
    ///   reference below, never hand-typed.
    function digitalRootVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[8] memory values = [
            uint256(0),
            uint256(9),
            uint256(12345),
            uint256(10) ** 77,
            uint256(10) ** 77 - 1,
            0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            0x1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef,
            type(uint256).max
        ];
        inputs = new bytes[](values.length);
        expected = new bytes32[](values.length);
        for (uint256 i = 0; i < values.length; ++i) {
            inputs[i] = abi.encode(values[i]);
            expected[i] = _hash(referenceDigitalRoot(values[i]));
        }
    }

    /// @notice The definition itself, used to derive expected
    ///   outputs: sum the decimal digits until one digit remains.
    ///   Deliberately the boring form — the golfed solution's
    ///   mod-nine shortcut is exactly what this reference exists
    ///   to check, so it must not share the shortcut.
    function referenceDigitalRoot(uint256 x) internal pure returns (uint256) {
        while (x > 9) {
            uint256 sum = 0;
            while (x != 0) {
                sum += x % 10;
                x /= 10;
            }
            x = sum;
        }
        return x;
    }

    /// @notice Parity vectors: the even cases a reader can check
    ///   by hand (0, the pair 3, a full byte, the full word with
    ///   its 256 set bits, the alternating pattern with 128), the
    ///   odd cases at each end of the word (1 and the top bit
    ///   alone), and an irregular word with an odd count.
    ///   Expected outputs come from the reference below, never
    ///   hand-typed.
    function parityVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[8] memory values = [
            uint256(0),
            uint256(1),
            uint256(3),
            uint256(0xff),
            type(uint256).max,
            uint256(1) << 255,
            0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            0x1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdee
        ];
        inputs = new bytes[](values.length);
        expected = new bytes32[](values.length);
        for (uint256 i = 0; i < values.length; ++i) {
            inputs[i] = abi.encode(values[i]);
            expected[i] = _hash(referenceParity(values[i]));
        }
    }

    /// @notice The definition itself, used to derive expected
    ///   outputs: count the set bits with the boring reference
    ///   loop above and take the remainder modulo two. Neither
    ///   bundled solution counts — the naive one flips, the
    ///   golfed one folds — so a shared bug cannot make a wrong
    ///   answer look expected.
    function referenceParity(uint256 x) internal pure returns (uint256) {
        return referencePopCount(x) % 2;
    }

    /// @notice Power-of-two vectors: zero (not a power of two,
    ///   the case the golfed form must special-case), single bits
    ///   at each end of the word and in the middle (1, 2^128,
    ///   2^255), near misses one above a power (3, 2^128 + 1),
    ///   a full byte, and the full word. Expected outputs come
    ///   from the reference below, never hand-typed.
    function powerOfTwoVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[8] memory values = [
            uint256(0),
            uint256(1),
            uint256(3),
            uint256(0xff),
            uint256(1) << 128,
            (uint256(1) << 128) + 1,
            uint256(1) << 255,
            type(uint256).max
        ];
        inputs = new bytes[](values.length);
        expected = new bytes32[](values.length);
        for (uint256 i = 0; i < values.length; ++i) {
            inputs[i] = abi.encode(values[i]);
            expected[i] = _hash(referencePowerOfTwo(values[i]));
        }
    }

    /// @notice The definition itself, used to derive expected
    ///   outputs: halve the word while it stays even and answer
    ///   whether exactly one is left. Neither bundled solution
    ///   divides — the naive one counts bits, the golfed one
    ///   clears the lowest — so a shared bug cannot make a
    ///   wrong answer look expected.
    function referencePowerOfTwo(uint256 x) internal pure returns (uint256) {
        if (x == 0) return 0;
        while (x % 2 == 0) {
            x /= 2;
        }
        return x == 1 ? 1 : 0;
    }

    /// @notice Byte-swap vectors: the fixed points a reader can
    ///   check by hand (0 and the full word mirror to
    ///   themselves), single bytes at each end of the word (1
    ///   and 0xff swap ends), the alternating byte pattern
    ///   (0x00ff.. mirrors to 0xff00..), and irregular words
    ///   whose mirrors come from the reference below, never
    ///   hand-typed.
    function byteSwapVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[8] memory values = [
            uint256(0),
            uint256(1),
            uint256(0xff),
            uint256(0xff) << 248,
            type(uint256).max,
            0x00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff,
            0x0123456789abcdeffedcba98765432100123456789abcdeffedcba9876543210,
            0x1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef
        ];
        inputs = new bytes[](values.length);
        expected = new bytes32[](values.length);
        for (uint256 i = 0; i < values.length; ++i) {
            inputs[i] = abi.encode(values[i]);
            expected[i] = _hash(referenceByteSwap(values[i]));
        }
    }

    /// @notice The definition itself, used to derive expected
    ///   outputs: peel the lowest byte off the word and append
    ///   it to the answer, thirty-two times, so the first byte
    ///   peeled ends up most significant. Neither bundled
    ///   solution appends — the naive one places each byte at
    ///   its mirrored index directly, the golfed one swaps
    ///   blocks — so a shared bug cannot make a wrong answer
    ///   look expected.
    function referenceByteSwap(uint256 x) internal pure returns (uint256 result) {
        for (uint256 i = 0; i < 32; ++i) {
            result = (result << 8) | (x & 0xff);
            x >>= 8;
        }
    }

    /// @notice Trailing-zeros vectors: the convention a reader
    ///   must be told (0 counts 256), the free answers (1 and
    ///   the full word are odd, so 0), powers of two at several
    ///   heights up to 2^255 (the scan's worst case), a byte
    ///   parked at the top of the word, and irregular words
    ///   whose counts come from the reference below, never
    ///   hand-typed.
    function trailingZerosVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[8] memory values = [
            uint256(0),
            uint256(1),
            type(uint256).max,
            uint256(1) << 255,
            uint256(0xff) << 248,
            uint256(3) << 100,
            uint256(0xdeadbeef) << 40,
            0x0123456789abcdeffedcba98765432100123456789abcdeffedcba9876543200
        ];
        inputs = new bytes[](values.length);
        expected = new bytes32[](values.length);
        for (uint256 i = 0; i < values.length; ++i) {
            inputs[i] = abi.encode(values[i]);
            expected[i] = _hash(referenceTrailingZeros(values[i]));
        }
    }

    /// @notice The definition itself, used to derive expected
    ///   outputs: divide the word by two while it stays even
    ///   and count the divisions, so the count is exactly how
    ///   many factors of two the word carries. Neither bundled
    ///   solution divides — the naive one scans bits upward,
    ///   the golfed one tests whole blocks for emptiness — so
    ///   a shared bug cannot make a wrong answer look expected.
    function referenceTrailingZeros(uint256 x) internal pure returns (uint256 count) {
        if (x == 0) return 256;
        while (x % 2 == 0) {
            x /= 2;
            ++count;
        }
    }

    function _hash(uint256 result) private pure returns (bytes32) {
        return keccak256(abi.encode(abi.encode(result)));
    }
}
