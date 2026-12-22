// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Script, console} from "forge-std/Script.sol";
import {Arena} from "../src/Arena.sol";
import {ExampleChallenges} from "../src/examples/ExampleChallenges.sol";

/// @notice Deploy the arena, optionally seeding Season 1 with the
///   bundled example challenges (free entry, no prize pool —
///   seeding money is a deliberate, separate act).
///
///   Local anvil:
///     anvil
///     forge script script/Deploy.s.sol --rpc-url http://127.0.0.1:8545 \
///       --broadcast --private-key <anvil-account-0-key>
///   Testnet: set RPC_URL / PRIVATE_KEY in .env (never commit it)
///   and pass --rpc-url $RPC_URL. See docs/deploy.md.
///
///   Environment knobs (all optional):
///     PRIVATE_KEY     signer; omit to use forge's --account/--sender
///     SEED_EXAMPLES   "true" (default) seeds season + challenges
///     CHALLENGE_DAYS  submission window for seeded challenges (7)
///     SEASON_DAYS     season window, must cover CHALLENGE_DAYS (14)
contract Deploy is Script {
    uint256 internal constant NONE = type(uint256).max;

    error InvalidWindow(uint256 challengeDays, uint256 seasonDays);

    function run() external returns (Arena arena, uint256[] memory ids) {
        bool seed = vm.envOr("SEED_EXAMPLES", true);
        uint256 challengeDays = vm.envOr("CHALLENGE_DAYS", uint256(7));
        uint256 seasonDays = vm.envOr("SEASON_DAYS", uint256(14));

        uint256 privateKey = vm.envOr("PRIVATE_KEY", uint256(0));
        if (privateKey != 0) {
            vm.startBroadcast(privateKey);
        } else {
            vm.startBroadcast();
        }
        (arena, ids) = deploy(seed, challengeDays, seasonDays);
        vm.stopBroadcast();

        console.log("Arena deployed at", address(arena));
        console.log("chain id", block.chainid);
        if (seed) {
            console.log("season id", ids[0]);
            console.log("SumArray challenge id", ids[1]);
            console.log("PopCount challenge id", ids[2]);
            console.log("SortEight challenge id", ids[3]);
            console.log("Fibonacci challenge id", ids[4]);
            console.log("Square root challenge id", ids[5]);
            console.log("Power challenge id", ids[6]);
            console.log("Triangular challenge id", ids[7]);
            console.log("GCD challenge id", ids[8]);
            console.log("ReverseBits challenge id", ids[9]);
            console.log("LeadingZeros challenge id", ids[10]);
            console.log("DigitalRoot challenge id", ids[11]);
            console.log("Parity challenge id", ids[12]);
            console.log("PowerOfTwo challenge id", ids[13]);
            console.log("ByteSwap challenge id", ids[14]);
            console.log("TrailingZeros challenge id", ids[15]);
        } else {
            console.log("seeded examples: none (SEED_EXAMPLES=false)");
        }
    }

    /// @notice The deployment itself, without broadcast handling, so
    ///   tests can exercise exactly what run() sends on-chain.
    ///   `ids` is [season, SumArray, PopCount, SortEight, Fibonacci,
    ///   Square root, Power, Triangular, GCD, ReverseBits,
    ///   LeadingZeros, DigitalRoot, Parity, PowerOfTwo,
    ///   ByteSwap, TrailingZeros];
    ///   unseeded entries come back as type(uint256).max. An array
    ///   rather than ten
    ///   named returns:
    ///   the tuple overflowed the compiler stack once a fifth
    ///   challenge joined the seed set.
    function deploy(bool seed, uint256 challengeDays, uint256 seasonDays)
        public
        returns (Arena arena, uint256[] memory ids)
    {
        if (seed && (challengeDays == 0 || seasonDays < challengeDays)) {
            revert InvalidWindow(challengeDays, seasonDays);
        }
        arena = new Arena();
        ids = new uint256[](16);
        for (uint256 i = 0; i < ids.length; ++i) {
            ids[i] = NONE;
        }
        if (!seed) return (arena, ids);

        ids[0] = arena.createSeason("Season 1", block.timestamp + seasonDays * 1 days);
        uint256 deadline = block.timestamp + challengeDays * 1 days;

        (bytes[] memory inputs, bytes32[] memory expected) = ExampleChallenges.sumVectors();
        ids[1] = _seed(
            arena,
            ids[0],
            deadline,
            ExampleChallenges.SUM_TITLE,
            inputs,
            expected,
            ExampleChallenges.SUM_GAS_CAP,
            "arrays",
            "calldata"
        );
        (inputs, expected) = ExampleChallenges.popCountVectors();
        ids[2] = _seed(
            arena,
            ids[0],
            deadline,
            ExampleChallenges.POPCOUNT_TITLE,
            inputs,
            expected,
            ExampleChallenges.POPCOUNT_GAS_CAP,
            "bit-tricks",
            "arithmetic"
        );
        (inputs, expected) = ExampleChallenges.sortVectors();
        ids[3] = _seed(
            arena,
            ids[0],
            deadline,
            ExampleChallenges.SORT_TITLE,
            inputs,
            expected,
            ExampleChallenges.SORT_GAS_CAP,
            "sorting",
            "arrays"
        );
        (inputs, expected) = ExampleChallenges.fibonacciVectors();
        ids[4] = _seed(
            arena,
            ids[0],
            deadline,
            ExampleChallenges.FIBONACCI_TITLE,
            inputs,
            expected,
            ExampleChallenges.FIBONACCI_GAS_CAP,
            "arithmetic",
            "algorithms"
        );
        (inputs, expected) = ExampleChallenges.sqrtVectors();
        ids[5] = _seed(
            arena,
            ids[0],
            deadline,
            ExampleChallenges.SQRT_TITLE,
            inputs,
            expected,
            ExampleChallenges.SQRT_GAS_CAP,
            "arithmetic",
            "algorithms"
        );
        (inputs, expected) = ExampleChallenges.powerVectors();
        ids[6] = _seed(
            arena,
            ids[0],
            deadline,
            ExampleChallenges.POWER_TITLE,
            inputs,
            expected,
            ExampleChallenges.POWER_GAS_CAP,
            "arithmetic",
            "algorithms"
        );
        (inputs, expected) = ExampleChallenges.triangularVectors();
        ids[7] = _seed(
            arena,
            ids[0],
            deadline,
            ExampleChallenges.TRIANGULAR_TITLE,
            inputs,
            expected,
            ExampleChallenges.TRIANGULAR_GAS_CAP,
            "arithmetic",
            "algorithms"
        );
        (inputs, expected) = ExampleChallenges.gcdVectors();
        ids[8] = _seed(
            arena,
            ids[0],
            deadline,
            ExampleChallenges.GCD_TITLE,
            inputs,
            expected,
            ExampleChallenges.GCD_GAS_CAP,
            "arithmetic",
            "algorithms"
        );
        (inputs, expected) = ExampleChallenges.reverseBitsVectors();
        ids[9] = _seed(
            arena,
            ids[0],
            deadline,
            ExampleChallenges.REVERSE_BITS_TITLE,
            inputs,
            expected,
            ExampleChallenges.REVERSE_BITS_GAS_CAP,
            "bit-tricks",
            "algorithms"
        );
        (inputs, expected) = ExampleChallenges.leadingZerosVectors();
        ids[10] = _seed(
            arena,
            ids[0],
            deadline,
            ExampleChallenges.LEADING_ZEROS_TITLE,
            inputs,
            expected,
            ExampleChallenges.LEADING_ZEROS_GAS_CAP,
            "bit-tricks",
            "algorithms"
        );

        (inputs, expected) = ExampleChallenges.digitalRootVectors();
        ids[11] = _seed(
            arena,
            ids[0],
            deadline,
            ExampleChallenges.DIGITAL_ROOT_TITLE,
            inputs,
            expected,
            ExampleChallenges.DIGITAL_ROOT_GAS_CAP,
            "arithmetic",
            "algorithms"
        );

        (inputs, expected) = ExampleChallenges.parityVectors();
        ids[12] = _seed(
            arena,
            ids[0],
            deadline,
            ExampleChallenges.PARITY_TITLE,
            inputs,
            expected,
            ExampleChallenges.PARITY_GAS_CAP,
            "bit-tricks",
            "algorithms"
        );

        (inputs, expected) = ExampleChallenges.powerOfTwoVectors();
        ids[13] = _seed(
            arena,
            ids[0],
            deadline,
            ExampleChallenges.POWER_OF_TWO_TITLE,
            inputs,
            expected,
            ExampleChallenges.POWER_OF_TWO_GAS_CAP,
            "bit-tricks",
            "algorithms"
        );

        (inputs, expected) = ExampleChallenges.byteSwapVectors();
        ids[14] = _seed(
            arena,
            ids[0],
            deadline,
            ExampleChallenges.BYTE_SWAP_TITLE,
            inputs,
            expected,
            ExampleChallenges.BYTE_SWAP_GAS_CAP,
            "bit-tricks",
            "algorithms"
        );

        (inputs, expected) = ExampleChallenges.trailingZerosVectors();
        ids[15] = _seed(
            arena,
            ids[0],
            deadline,
            ExampleChallenges.TRAILING_ZEROS_TITLE,
            inputs,
            expected,
            ExampleChallenges.TRAILING_ZEROS_GAS_CAP,
            "bit-tricks",
            "algorithms"
        );
    }

    /// @dev Create one seeded challenge, attach it to the season
    ///   and tag it. A helper rather than inline blocks: holding
    ///   every challenge's vectors in deploy()'s frame overflowed
    ///   the compiler stack.
    function _seed(
        Arena arena,
        uint256 seasonId,
        uint256 deadline,
        string memory title,
        bytes[] memory inputs,
        bytes32[] memory expected,
        uint256 gasCap,
        string memory tagA,
        string memory tagB
    ) internal returns (uint256 id) {
        id = arena.createChallenge(title, inputs, expected, gasCap, deadline);
        arena.attachToSeason(seasonId, id);
        arena.setChallengeTags(id, _tags2(tagA, tagB));
    }

    /// @dev Two-tag list for the seeded examples, so a fresh
    ///   deployment demonstrates topic discovery (the "arrays"
    ///   feed holds SumArray and SortEight, "arithmetic" holds
    ///   PopCount, Fibonacci, Square root, Power, Triangular,
    ///   GCD and DigitalRoot, "bit-tricks" holds PopCount,
    ///   ReverseBits, LeadingZeros, Parity, PowerOfTwo,
    ///   ByteSwap and TrailingZeros)
    ///   from block
    ///   one.
    function _tags2(string memory a, string memory b) internal pure returns (string[] memory tags) {
        tags = new string[](2);
        tags[0] = a;
        tags[1] = b;
    }
}
