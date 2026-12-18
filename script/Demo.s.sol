// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Script, console} from "forge-std/Script.sol";
import {Arena} from "../src/Arena.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";

/// @notice Local walkthrough: deploy the arena, open a season,
///   register the SumArray challenge inside it with a seeded prize
///   pool and an entry fee, have two players submit the naive and
///   the golfed solution, print both scores plus the leaderboard
///   and history the arena recorded, then warp past the deadline,
///   finalize the split and the season points, claim, and crown
///   the champion once the season window closes.
///   Simulation only (it pranks the two players), so run it without
///   --broadcast:
///     forge script script/Demo.s.sol
contract Demo is Script {
    function run() external {
        Arena arena = new Arena();
        SumArrayNaive naive = new SumArrayNaive();
        SumArrayOptimized optimized = new SumArrayOptimized();

        (uint256 challengeId, uint256 seasonId) = _createChallenge(arena);
        address alice = makeAddr("alice");
        address bob = makeAddr("bob");
        vm.deal(alice, 1 ether);
        vm.deal(bob, 1 ether);
        vm.prank(alice);
        uint256 naiveScore = arena.submit{value: 0.1 ether}(challengeId, address(naive));
        vm.prank(bob);
        uint256 optimizedScore = arena.submit{value: 0.1 ether}(challengeId, address(optimized));
        // Alice answers with the golfed solution too, tying bob's
        // score later — the board keeps bob first (earliest best).
        vm.prank(alice);
        arena.submit(challengeId, address(optimized));

        console.log("challenge", challengeId);
        console.log("naive score    ", naiveScore);
        console.log("optimized score", optimizedScore);
        console.log("gas saved      ", naiveScore - optimizedScore);
        console.log("players", arena.playerCount(challengeId));
        console.log("submissions in history", arena.historyCount(challengeId));

        _printBoard(arena, challengeId, alice);
        _antiCheatDemo(arena, challengeId, address(optimized), alice);
        _settlePrizes(arena, challengeId, seasonId, alice, bob);
    }

    /// @dev Separate frame: vectors, shares and the seeded creation
    ///   together push run() past the stack limit. 1 ether seed,
    ///   0.1 ether entry fee, 70/30 split, inside a two-day season.
    function _createChallenge(Arena arena) internal returns (uint256 challengeId, uint256 seasonId) {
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

        bytes[] memory inputs = new bytes[](2);
        inputs[0] = abi.encode(small);
        inputs[1] = abi.encode(large);
        bytes32[] memory expected = new bytes32[](2);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
        expected[1] = arena.expectedHash(abi.encode(largeSum));

        // 1 ether seed, 0.1 ether entry fee, 70/30 split.
        uint16[] memory shares = new uint16[](2);
        shares[0] = 7000;
        shares[1] = 3000;
        address creator = makeAddr("creator");
        vm.deal(creator, 10 ether);
        vm.startPrank(creator);
        seasonId = arena.createSeason("Season 1", block.timestamp + 2 days);
        challengeId = arena.createChallenge{value: 1 ether}(
            "Sum the array", inputs, expected, 200_000, block.timestamp + 1 days, 0.1 ether, shares
        );
        arena.attachToSeason(seasonId, challengeId);
        vm.stopPrank();
        return (challengeId, seasonId);
    }

    /// @dev Deadline passes, anyone finalizes, winners pull. Bob
    ///   leads on the earliest-best tie-break, so the 1.2 ether pool
    ///   (seed + two entry fees) splits 0.84 to bob, 0.36 to alice.
    function _settlePrizes(Arena arena, uint256 challengeId, uint256 seasonId, address alice, address bob) internal {
        (, uint256 pool,,) = arena.getPrizeInfo(challengeId);
        console.log("prize pool (wei)", pool);
        vm.warp(block.timestamp + 1 days + 1);
        arena.finalize(challengeId);
        console.log("bob claimable (wei)  ", arena.claimableOf(challengeId, bob));
        console.log("alice claimable (wei)", arena.claimableOf(challengeId, alice));
        vm.prank(bob);
        arena.claimPrize(challengeId);
        vm.prank(alice);
        arena.claimPrize(challengeId);
        console.log("bob balance (wei)  ", bob.balance);
        console.log("alice balance (wei)", alice.balance);
        console.log("arena balance (wei)", address(arena).balance);
        _printSeason(arena, seasonId);
    }

    /// @dev Finalization awarded season points with the prizes:
    ///   bob 25 for the win, alice 18 for second. The champion is
    ///   provisional until the season window itself closes.
    function _printSeason(Arena arena, uint256 seasonId) internal {
        (address[] memory players, uint256[] memory points, uint256[] memory wins) =
            arena.seasonStandings(seasonId, 0, 10);
        for (uint256 i = 0; i < players.length; ++i) {
            console.log("season rank", i + 1);
            console.log("  player", players[i]);
            console.log("  points", points[i]);
            console.log("  wins", wins[i]);
        }
        (address champion,, bool decided) = arena.seasonChampion(seasonId);
        console.log("champion (provisional)", champion);
        console.log("decided", decided);
        vm.warp(block.timestamp + 2 days);
        (champion,, decided) = arena.seasonChampion(seasonId);
        console.log("champion (final)", champion);
        console.log("decided", decided);
    }

    /// @dev Separate frame: run() already holds enough locals that
    ///   the board arrays push it past the stack limit.
    function _printBoard(Arena arena, uint256 challengeId, address alice) internal view {
        (address[] memory players, uint256[] memory scores) = arena.leaderboard(challengeId, 0, 10);
        for (uint256 i = 0; i < players.length; ++i) {
            console.log("rank", i + 1);
            console.log("  player", players[i]);
            console.log("  score ", scores[i]);
        }
        (uint256 aliceRank,, uint256 aliceGap) = arena.rankOf(challengeId, alice);
        console.log("alice rank", aliceRank);
        console.log("alice gap to leader", aliceGap);
    }

    /// @dev The bytecode gate, live: the honest solution inspects
    ///   clean and its recorded codehash verifies, while an
    ///   EIP-1167 clone of the very same solution is rejected —
    ///   forwarding to good code is still forwarding.
    function _antiCheatDemo(Arena arena, uint256 challengeId, address optimized, address alice) internal {
        (uint256 size,, bool proxy, uint8 forbidden, bool eligible) = arena.inspectSolution(optimized);
        console.log("optimized size (bytes)", size);
        console.log("optimized is proxy", proxy);
        console.log("optimized forbidden opcode", forbidden);
        console.log("optimized eligible", eligible);
        console.log("submission 1 code verifies", arena.verifySubmissionCode(challengeId, 1));

        bytes memory creation = abi.encodePacked(
            hex"3d602d80600a3d3981f3363d3d373d3d3d363d73", optimized, hex"5af43d82803e903d91602b57fd5bf3"
        );
        address clone;
        assembly {
            clone := create(0, add(creation, 0x20), mload(creation))
        }
        console.log("clone is proxy", arena.isMinimalProxy(clone));
        vm.prank(alice);
        try arena.submit(challengeId, clone) {
            console.log("clone submission UNEXPECTEDLY accepted");
        } catch {
            console.log("clone submission rejected (proxy)");
        }
    }
}
