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

    function run()
        external
        returns (Arena arena, uint256 seasonId, uint256 sumId, uint256 popCountId, uint256 sortId, uint256 fibonacciId)
    {
        bool seed = vm.envOr("SEED_EXAMPLES", true);
        uint256 challengeDays = vm.envOr("CHALLENGE_DAYS", uint256(7));
        uint256 seasonDays = vm.envOr("SEASON_DAYS", uint256(14));

        uint256 privateKey = vm.envOr("PRIVATE_KEY", uint256(0));
        if (privateKey != 0) {
            vm.startBroadcast(privateKey);
        } else {
            vm.startBroadcast();
        }
        (arena, seasonId, sumId, popCountId, sortId, fibonacciId) = deploy(seed, challengeDays, seasonDays);
        vm.stopBroadcast();

        console.log("Arena deployed at", address(arena));
        console.log("chain id", block.chainid);
        if (seed) {
            console.log("season id", seasonId);
            console.log("SumArray challenge id", sumId);
            console.log("PopCount challenge id", popCountId);
            console.log("SortEight challenge id", sortId);
            console.log("Fibonacci challenge id", fibonacciId);
        } else {
            console.log("seeded examples: none (SEED_EXAMPLES=false)");
        }
    }

    /// @notice The deployment itself, without broadcast handling, so
    ///   tests can exercise exactly what run() sends on-chain.
    ///   Unseeded ids come back as type(uint256).max.
    function deploy(bool seed, uint256 challengeDays, uint256 seasonDays)
        public
        returns (Arena arena, uint256 seasonId, uint256 sumId, uint256 popCountId, uint256 sortId, uint256 fibonacciId)
    {
        if (seed && (challengeDays == 0 || seasonDays < challengeDays)) {
            revert InvalidWindow(challengeDays, seasonDays);
        }
        arena = new Arena();
        seasonId = NONE;
        sumId = NONE;
        popCountId = NONE;
        sortId = NONE;
        fibonacciId = NONE;
        if (!seed) return (arena, seasonId, sumId, popCountId, sortId, fibonacciId);

        seasonId = arena.createSeason("Season 1", block.timestamp + seasonDays * 1 days);
        uint256 deadline = block.timestamp + challengeDays * 1 days;

        (bytes[] memory sumInputs, bytes32[] memory sumExpected) = ExampleChallenges.sumVectors();
        sumId = arena.createChallenge(
            ExampleChallenges.SUM_TITLE, sumInputs, sumExpected, ExampleChallenges.SUM_GAS_CAP, deadline
        );
        arena.attachToSeason(seasonId, sumId);
        arena.setChallengeTags(sumId, _tags2("arrays", "calldata"));

        (bytes[] memory popInputs, bytes32[] memory popExpected) = ExampleChallenges.popCountVectors();
        popCountId = arena.createChallenge(
            ExampleChallenges.POPCOUNT_TITLE, popInputs, popExpected, ExampleChallenges.POPCOUNT_GAS_CAP, deadline
        );
        arena.attachToSeason(seasonId, popCountId);
        arena.setChallengeTags(popCountId, _tags2("bit-tricks", "arithmetic"));

        (bytes[] memory sortInputs, bytes32[] memory sortExpected) = ExampleChallenges.sortVectors();
        sortId = arena.createChallenge(
            ExampleChallenges.SORT_TITLE, sortInputs, sortExpected, ExampleChallenges.SORT_GAS_CAP, deadline
        );
        arena.attachToSeason(seasonId, sortId);
        arena.setChallengeTags(sortId, _tags2("sorting", "arrays"));

        (bytes[] memory fibInputs, bytes32[] memory fibExpected) = ExampleChallenges.fibonacciVectors();
        fibonacciId = arena.createChallenge(
            ExampleChallenges.FIBONACCI_TITLE, fibInputs, fibExpected, ExampleChallenges.FIBONACCI_GAS_CAP, deadline
        );
        arena.attachToSeason(seasonId, fibonacciId);
        arena.setChallengeTags(fibonacciId, _tags2("arithmetic", "algorithms"));
    }

    /// @dev Two-tag list for the seeded examples, so a fresh
    ///   deployment demonstrates topic discovery (the "arrays"
    ///   feed holds SumArray and SortEight, "arithmetic" holds
    ///   PopCount and Fibonacci) from block one.
    function _tags2(string memory a, string memory b) internal pure returns (string[] memory tags) {
        tags = new string[](2);
        tags[0] = a;
        tags[1] = b;
    }
}
