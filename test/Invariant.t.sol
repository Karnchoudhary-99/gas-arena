// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {Submission} from "../src/ArenaTypes.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";
import {HardcodedSumSolution} from "../src/examples/HardcodedSum.sol";

/// @dev Correct SumArray answer that burns extra gas first, so the
///   campaign field has a deterministic slow tail.
contract InvariantSlowSum {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 acc = 0;
        for (uint256 i = 0; i < 2_000; ++i) {
            acc += i;
        }
        uint256[] memory values = abi.decode(input, (uint256[]));
        uint256 sum = 0;
        for (uint256 i = 0; i < values.length; ++i) {
            sum += values[i];
        }
        return abi.encode(sum + acc * 0);
    }
}

/// @notice Stateful-fuzz handler: drives the arena through random
///   interleavings of the whole lifecycle — create, sponsor, enter,
///   hidden round, reveal (or withhold), hidden scoring, cancel,
///   finalize, claim, and time passing — from a fixed actor set, so
///   the invariants can account for every wei and every player.
/// @dev The handler itself is the challenge creator (seed and bond
///   money is its own); players and sponsors are pranked EOAs. Every
///   arena call is wrapped in try/catch: a reverting action is a
///   legal move the campaign may attempt (finalize too early, cancel
///   after entries, reveal with the window shut) and must simply
///   leave state untouched for the invariants to re-check.
contract ArenaHandler is Test {
    Arena public arena;
    address[] public actors;
    address[] public solutions;

    /// @notice Wei successfully claimed per challenge, tracked here
    ///   because the arena zeroes claimable on payout — without this
    ///   ghost total, "settled claimable sums to pool + bond" could
    ///   not be checked after the first claim.
    mapping(uint256 challengeId => uint256 weiClaimed) public ghostClaimed;

    /// @notice Reachability counters: how often each lifecycle
    ///   transition actually succeeded during a campaign. The
    ///   seeded-walk test asserts these are non-zero, so the
    ///   invariants cannot pass vacuously on a campaign that never
    ///   settles anything.
    uint256 public ghostSubmissions;
    uint256 public ghostHiddenEnabled;
    uint256 public ghostReveals;
    uint256 public ghostFinalized;
    uint256 public ghostCancelled;
    uint256 public ghostClaims;

    uint256 internal constant MAX_CHALLENGES = 5;
    bytes32 internal constant HIDDEN_SALT = keccak256("invariant-hidden-salt");

    receive() external payable {}

    constructor(Arena arena_, address[] memory actors_, address[] memory solutions_) {
        arena = arena_;
        actors = actors_;
        solutions = solutions_;
    }

    /// @dev Public vectors the hardcoded overfitter passes (length 3
    ///   sums to 6, length 5 sums to 150) and every honest solution
    ///   also passes, so all four solutions can enter.
    function _publicVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[] memory a = new uint256[](3);
        a[0] = 1;
        a[1] = 2;
        a[2] = 3;
        uint256[] memory b = new uint256[](5);
        b[0] = 10;
        b[1] = 20;
        b[2] = 30;
        b[3] = 40;
        b[4] = 50;
        inputs = new bytes[](2);
        inputs[0] = abi.encode(a);
        inputs[1] = abi.encode(b);
        expected = new bytes32[](2);
        expected[0] = keccak256(abi.encode(abi.encode(uint256(6))));
        expected[1] = keccak256(abi.encode(abi.encode(uint256(150))));
    }

    /// @dev One hidden vector the overfitter fails (length 2 is not
    ///   one of its canned lengths) and honest solutions pass.
    function _hiddenVectors() internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[] memory a = new uint256[](2);
        a[0] = 7;
        a[1] = 8;
        inputs = new bytes[](1);
        inputs[0] = abi.encode(a);
        expected = new bytes32[](1);
        expected[0] = keccak256(abi.encode(abi.encode(uint256(15))));
    }

    function _pick(uint256 seed) internal view returns (bool ok, uint256 challengeId) {
        uint256 count = arena.challengeCount();
        if (count == 0) return (false, 0);
        return (true, seed % count);
    }

    function createChallenge(uint256 seedAmount, uint256 feeChoice, uint256 sharesChoice, uint256 lifetime) external {
        if (arena.challengeCount() >= MAX_CHALLENGES) return;
        (bytes[] memory inputs, bytes32[] memory expected) = _publicVectors();
        uint256 seed = bound(seedAmount, 0, 2 ether);
        uint256 entryFee = feeChoice % 3 == 0 ? 0 : (feeChoice % 3 == 1 ? 0.01 ether : 0.1 ether);
        uint16[] memory shares;
        uint256 pick = sharesChoice % 4;
        if (pick == 0) {
            shares = new uint16[](0); // winner-take-all
        } else if (pick == 1) {
            shares = new uint16[](1);
            shares[0] = 10_000;
        } else if (pick == 2) {
            shares = new uint16[](2);
            shares[0] = 6_000;
            shares[1] = 4_000;
        } else {
            shares = new uint16[](3);
            shares[0] = 5_000;
            shares[1] = 3_000;
            shares[2] = 2_000;
        }
        uint256 deadline = block.timestamp + bound(lifetime, 1 hours, 2 days);
        try arena.createChallenge{value: seed}(
            "Invariant challenge", inputs, expected, 200_000, deadline, entryFee, shares
        ) {}
            catch {}
    }

    function addPrize(uint256 challengeSeed, uint256 actorSeed, uint256 amount) external {
        (bool ok, uint256 challengeId) = _pick(challengeSeed);
        if (!ok) return;
        vm.prank(actors[actorSeed % actors.length]);
        try arena.addPrize{value: bound(amount, 1, 1 ether)}(challengeId) {} catch {}
    }

    function submit(uint256 challengeSeed, uint256 actorSeed, uint256 solutionSeed) external {
        (bool ok, uint256 challengeId) = _pick(challengeSeed);
        if (!ok) return;
        address player = actors[actorSeed % actors.length];
        (uint256 entryFee,,,) = arena.getPrizeInfo(challengeId);
        uint256 fee = arena.bestOf(challengeId, player) == 0 ? entryFee : 0;
        vm.prank(player);
        try arena.submit{value: fee}(challengeId, solutions[solutionSeed % solutions.length]) {
            ++ghostSubmissions;
        } catch {}
    }

    function enableHiddenRound(uint256 challengeSeed, uint256 bondAmount) external {
        (bool ok, uint256 challengeId) = _pick(challengeSeed);
        if (!ok) return;
        (,,,, uint256 deadline,,,) = arena.getChallenge(challengeId);
        (bytes[] memory inputs, bytes32[] memory expected) = _hiddenVectors();
        bytes32 commitment = arena.hiddenCommitmentFor(inputs, expected, HIDDEN_SALT);
        try arena.enableHiddenRound{value: bound(bondAmount, 1, 1 ether)}(challengeId, commitment, deadline + 7 days) {
            ++ghostHiddenEnabled;
        } catch {}
    }

    function revealHiddenVectors(uint256 challengeSeed) external {
        (bool ok, uint256 challengeId) = _pick(challengeSeed);
        if (!ok) return;
        (bytes[] memory inputs, bytes32[] memory expected) = _hiddenVectors();
        try arena.revealHiddenVectors(challengeId, inputs, expected, HIDDEN_SALT) {
            ++ghostReveals;
        } catch {}
    }

    function scoreHiddenBatch(uint256 challengeSeed) external {
        (bool ok, uint256 challengeId) = _pick(challengeSeed);
        if (!ok) return;
        try arena.scoreHiddenBatch(challengeId, 0, 100) {} catch {}
    }

    function cancelChallenge(uint256 challengeSeed) external {
        (bool ok, uint256 challengeId) = _pick(challengeSeed);
        if (!ok) return;
        try arena.cancelChallenge(challengeId) {
            ++ghostCancelled;
        } catch {}
    }

    function finalize(uint256 challengeSeed) external {
        (bool ok, uint256 challengeId) = _pick(challengeSeed);
        if (!ok) return;
        try arena.finalize(challengeId) {
            ++ghostFinalized;
        } catch {}
    }

    function claimPrize(uint256 challengeSeed, uint256 actorSeed) external {
        (bool ok, uint256 challengeId) = _pick(challengeSeed);
        if (!ok) return;
        // The handler is the creator, so it is also a claimable
        // holder (seed refunds, bond returns, empty-field pool).
        address claimer =
            actorSeed % (actors.length + 1) == actors.length ? address(this) : actors[actorSeed % actors.length];
        uint256 amount = arena.claimableOf(challengeId, claimer);
        if (amount == 0) return;
        vm.prank(claimer);
        try arena.claimPrize(challengeId) {
            ghostClaimed[challengeId] += amount;
            ++ghostClaims;
        } catch {}
    }

    function warp(uint256 secondsForward) external {
        vm.warp(block.timestamp + bound(secondsForward, 1 hours, 12 hours));
    }
}

contract InvariantTest is Test {
    Arena internal arena;
    ArenaHandler internal handler;
    address[] internal actors;

    receive() external payable {}

    function setUp() public {
        arena = new Arena();
        actors.push(makeAddr("alice"));
        actors.push(makeAddr("bob"));
        actors.push(makeAddr("carol"));
        actors.push(makeAddr("sponsor"));
        address[] memory solutions = new address[](4);
        solutions[0] = address(new SumArrayOptimized());
        solutions[1] = address(new SumArrayNaive());
        solutions[2] = address(new InvariantSlowSum());
        solutions[3] = address(new HardcodedSumSolution());
        handler = new ArenaHandler(arena, actors, solutions);
        for (uint256 i = 0; i < actors.length; ++i) {
            vm.deal(actors[i], 10_000 ether);
        }
        vm.deal(address(handler), 10_000 ether);

        // Duplicates weight the picker: submissions, time passing
        // and settlement actions are what move a challenge through
        // its lifecycle, so they are drawn more often than setup.
        bytes4[] memory selectors = new bytes4[](16);
        selectors[0] = ArenaHandler.createChallenge.selector;
        selectors[1] = ArenaHandler.addPrize.selector;
        selectors[2] = ArenaHandler.submit.selector;
        selectors[3] = ArenaHandler.enableHiddenRound.selector;
        selectors[4] = ArenaHandler.revealHiddenVectors.selector;
        selectors[5] = ArenaHandler.scoreHiddenBatch.selector;
        selectors[6] = ArenaHandler.cancelChallenge.selector;
        selectors[7] = ArenaHandler.finalize.selector;
        selectors[8] = ArenaHandler.claimPrize.selector;
        selectors[9] = ArenaHandler.warp.selector;
        selectors[10] = ArenaHandler.submit.selector;
        selectors[11] = ArenaHandler.submit.selector;
        selectors[12] = ArenaHandler.warp.selector;
        selectors[13] = ArenaHandler.revealHiddenVectors.selector;
        selectors[14] = ArenaHandler.finalize.selector;
        selectors[15] = ArenaHandler.claimPrize.selector;
        targetSelector(FuzzSelector({addr: address(handler), selectors: selectors}));
        targetContract(address(handler));
    }

    /// @dev Every address that can ever hold a claimable balance in
    ///   this campaign: the pranked actors plus the handler-creator.
    function _claimableSum(uint256 challengeId) internal view returns (uint256 total) {
        for (uint256 i = 0; i < actors.length; ++i) {
            total += arena.claimableOf(challengeId, actors[i]);
        }
        total += arena.claimableOf(challengeId, address(handler));
    }

    /// @notice The arena's ETH balance is exactly the money its
    ///   accounting says it holds: unsettled pools and hidden bonds,
    ///   plus claimable balances not yet pulled. No wei is created,
    ///   stranded outside the accounting, or paid twice — across
    ///   every interleaving the campaign can reach, including voids
    ///   and cancellations.
    function invariant_ethConservation() public view {
        uint256 accounted = 0;
        uint256 count = arena.challengeCount();
        for (uint256 id = 0; id < count; ++id) {
            (, uint256 pool, bool finalized,) = arena.getPrizeInfo(id);
            (,,, uint256 bond,,,,,) = arena.hiddenStatus(id);
            bool settled = finalized || arena.isCancelled(id);
            if (!settled) accounted += pool + bond;
            accounted += _claimableSum(id);
            _assertPoolAccounting(id, pool, bond, settled);
        }
        assertEq(address(arena).balance, accounted, "arena balance != accounted ETH");
    }

    /// @dev Per-challenge money accounting, checked inside the
    ///   conservation campaign so it costs no second campaign:
    ///   the pool is exactly sponsor/creator contributions plus one
    ///   entry fee per registered player (improvements are free, so
    ///   a second fee from anyone would break this), claimable is
    ///   zero before settlement, and after settlement claimable
    ///   plus everything already claimed equals pool + bond to the
    ///   wei — the split, void refund and cancellation refund all
    ///   have to land on that total.
    function _assertPoolAccounting(uint256 id, uint256 pool, uint256 bond, bool settled) internal view {
        (uint256 entryFee,,,) = arena.getPrizeInfo(id);
        address[] memory sponsors = arena.getSponsors(id, 0, 100);
        uint256 contributions = 0;
        for (uint256 i = 0; i < sponsors.length; ++i) {
            contributions += arena.contributionOf(id, sponsors[i]);
        }
        assertEq(pool, contributions + entryFee * arena.playerCount(id), "pool != contributions + entry fees");
        if (settled) {
            assertEq(_claimableSum(id) + handler.ghostClaimed(id), pool + bond, "settled claimable != pool + bond");
        } else {
            assertEq(_claimableSum(id), 0, "claimable before settlement");
            assertEq(handler.ghostClaimed(id), 0, "claimed before settlement");
        }
    }

    /// @notice The board never lies: history length equals the
    ///   submission count, each player's stored best is the minimum
    ///   of their history entries (and the personalBest flags mark
    ///   exactly the entries that lowered it), the leader holds the
    ///   lowest best, the leaderboard is sorted with no duplicates,
    ///   and `rankOf` agrees with leaderboard position and gap for
    ///   everyone on the board while reading rank 0 for a player
    ///   disqualified by a completed hidden round.
    function invariant_boardConsistency() public view {
        uint256 count = arena.challengeCount();
        for (uint256 id = 0; id < count; ++id) {
            _assertBoardConsistency(id);
        }
    }

    function _assertBoardConsistency(uint256 id) internal view {
        (,,,,, address leader, uint256 bestScore, uint256 submissions) = arena.getChallenge(id);
        assertEq(arena.historyCount(id), submissions, "history length != submissions");
        address[] memory players = arena.getPlayers(id, 0, 100);
        assertLe(players.length, submissions, "more players than submissions");
        if (players.length == 0) {
            assertEq(leader, address(0), "leader without players");
            assertEq(bestScore, 0, "best score without players");
        }
        _assertHistoryConsistency(id, players, leader, bestScore);
        _assertLeaderboardConsistency(id, players);
    }

    function _assertHistoryConsistency(uint256 id, address[] memory players, address leader, uint256 bestScore)
        internal
        view
    {
        Submission[] memory history = arena.getHistory(id, 0, 100);
        uint256 lowestBest = type(uint256).max;
        for (uint256 i = 0; i < players.length; ++i) {
            address player = players[i];
            uint256 best = arena.bestOf(id, player);
            assertGt(best, 0, "registered player without a best");
            if (best < lowestBest) lowestBest = best;
            uint256 runningMin = type(uint256).max;
            for (uint256 j = 0; j < history.length; ++j) {
                if (history[j].player != player) continue;
                bool lowered = history[j].score < runningMin;
                assertEq(history[j].personalBest, lowered, "personalBest flag wrong");
                if (lowered) runningMin = history[j].score;
            }
            assertEq(best, runningMin, "bestOf != min history score");
            for (uint256 k = i + 1; k < players.length; ++k) {
                assertTrue(players[k] != player, "duplicate player registration");
            }
        }
        if (players.length > 0) {
            assertEq(bestScore, lowestBest, "leader score != lowest best");
            assertEq(arena.bestOf(id, leader), lowestBest, "leader does not hold lowest best");
        }
    }

    function _assertLeaderboardConsistency(uint256 id, address[] memory players) internal view {
        (address[] memory board, uint256[] memory scores) = arena.leaderboard(id, 0, 100);
        (,,,, bool revealed,,, uint256 hiddenScored, uint256 totalPlayers) = arena.hiddenStatus(id);
        bool finalBoard = revealed && hiddenScored == totalPlayers;
        uint256 expectedBoard = players.length;
        if (finalBoard) {
            for (uint256 i = 0; i < players.length; ++i) {
                if (arena.disqualifiedOf(id, players[i])) --expectedBoard;
            }
        }
        assertEq(board.length, expectedBoard, "board size wrong");
        for (uint256 i = 0; i < board.length; ++i) {
            if (i > 0) assertLe(scores[i - 1], scores[i], "leaderboard not sorted");
            uint256 expectedScore = finalBoard ? arena.finalScoreOf(id, board[i]) : arena.bestOf(id, board[i]);
            assertEq(scores[i], expectedScore, "board score wrong");
            (uint256 rank, uint256 rankScore, uint256 gap) = arena.rankOf(id, board[i]);
            assertEq(rank, i + 1, "rankOf disagrees with board position");
            assertEq(rankScore, scores[i], "rankOf score wrong");
            assertEq(gap, scores[i] - scores[0], "rankOf gap wrong");
            for (uint256 k = i + 1; k < board.length; ++k) {
                assertTrue(board[k] != board[i], "duplicate on leaderboard");
            }
        }
        if (finalBoard) {
            for (uint256 i = 0; i < players.length; ++i) {
                if (!arena.disqualifiedOf(id, players[i])) continue;
                (uint256 rank,,) = arena.rankOf(id, players[i]);
                assertEq(rank, 0, "disqualified player still ranked");
            }
        }
    }

    /// @notice Hidden-round state stays coherent in every
    ///   interleaving: a bond exists exactly when a round is
    ///   enabled, reveal and void are mutually exclusive, the
    ///   scored counter equals the number of players flagged
    ///   scored, disqualification zeroes final and hidden scores,
    ///   a qualified final score is exactly public best + hidden,
    ///   nothing hidden-scored exists before reveal, and a
    ///   finalized hidden challenge is either fully scored or
    ///   voided — never settled on public scores alone.
    function invariant_hiddenRoundConsistency() public view {
        uint256 count = arena.challengeCount();
        for (uint256 id = 0; id < count; ++id) {
            _assertHiddenConsistency(id);
        }
    }

    function _assertHiddenConsistency(uint256 id) internal view {
        (
            bool enabled,
            bytes32 commitment,
            uint256 revealDeadline,
            uint256 bond,
            bool revealed,
            bool voided,
            uint256 hiddenVectors,
            uint256 scoredPlayers,
            uint256 totalPlayers
        ) = arena.hiddenStatus(id);
        (,,,, uint256 deadline,,,) = arena.getChallenge(id);
        (,, bool finalized,) = arena.getPrizeInfo(id);
        assertEq(enabled, commitment != bytes32(0), "enabled != commitment set");
        assertEq(bond > 0, enabled, "bond exists iff round enabled");
        if (enabled) assertGt(revealDeadline, deadline, "reveal deadline not after deadline");
        if (revealed) {
            assertTrue(enabled, "revealed without a round");
            assertGt(hiddenVectors, 0, "revealed with no vectors");
            assertFalse(voided, "revealed and voided");
        }
        if (voided) {
            assertTrue(finalized, "voided but not finalized");
            assertFalse(revealed, "voided after reveal");
        }
        if (finalized && enabled && revealed) {
            assertEq(scoredPlayers, totalPlayers, "finalized before hidden scoring complete");
        }
        if (finalized && enabled && !revealed) {
            assertTrue(voided, "finalized unrevealed without voiding");
        }
        if (arena.isCancelled(id)) {
            assertFalse(finalized, "cancelled and finalized");
            assertFalse(voided, "cancelled and voided");
        }

        address[] memory players = arena.getPlayers(id, 0, 100);
        assertEq(players.length, totalPlayers, "player count mismatch");
        uint256 flagged = _assertHiddenPlayers(id, players, revealed);
        assertEq(scoredPlayers, flagged, "hiddenScoredCount != flagged players");
        assertLe(scoredPlayers, totalPlayers, "more hidden-scored than players");
    }

    function _assertHiddenPlayers(uint256 id, address[] memory players, bool revealed)
        internal
        view
        returns (uint256 flagged)
    {
        for (uint256 i = 0; i < players.length; ++i) {
            address player = players[i];
            bool scored = arena.hiddenScoredOf(id, player);
            bool dq = arena.disqualifiedOf(id, player);
            uint256 hiddenScore = arena.hiddenScoreOf(id, player);
            uint256 finalScore = arena.finalScoreOf(id, player);
            if (scored) ++flagged;
            if (!revealed) {
                assertFalse(scored, "hidden-scored before reveal");
                assertFalse(dq, "disqualified before reveal");
                assertEq(finalScore, 0, "final score before reveal");
            }
            if (dq) {
                assertTrue(scored, "disqualified without scoring");
                assertEq(hiddenScore, 0, "disqualified with hidden score");
                assertEq(finalScore, 0, "disqualified with final score");
            }
            if (finalScore > 0) {
                assertTrue(scored && !dq, "final score without qualifying");
                assertGt(hiddenScore, 0, "final score with zero hidden");
                assertEq(finalScore, arena.bestOf(id, player) + hiddenScore, "final != best + hidden");
            }
            if (hiddenScore > 0) assertGt(finalScore, 0, "hidden score without final");
        }
    }

    /// @notice Deterministic seeded walk through the handler: proof
    ///   the campaign actions actually reach submissions, hidden
    ///   rounds, reveals, finalization, cancellation and claims —
    ///   so the invariants above are checked on settled state, not
    ///   just on empty challenges. Fixed seed, so this is a
    ///   regression test, not a coin flip.
    function test_seededWalkReachesSettlement() public {
        uint256 seed = 0x5eed;
        for (uint256 i = 0; i < 800; ++i) {
            seed = uint256(keccak256(abi.encode(seed, i)));
            uint256 action = seed % 12;
            uint256 a = seed >> 8;
            uint256 b = seed >> 64;
            uint256 c = seed >> 128;
            if (action == 0) handler.createChallenge(a, b, c, seed);
            else if (action == 1) handler.addPrize(a, b, c);
            else if (action <= 4) handler.submit(a, b, c);
            else if (action == 5) handler.enableHiddenRound(a, b);
            else if (action == 6) handler.revealHiddenVectors(a);
            else if (action == 7) handler.scoreHiddenBatch(a);
            else if (action == 8) handler.cancelChallenge(a);
            else if (action == 9) handler.finalize(a);
            else if (action == 10) handler.claimPrize(a, b);
            else handler.warp(a);
        }
        assertGt(handler.ghostSubmissions(), 0, "walk never submitted");
        assertGt(handler.ghostHiddenEnabled(), 0, "walk never enabled a hidden round");
        assertGt(handler.ghostReveals(), 0, "walk never revealed");
        assertGt(handler.ghostFinalized(), 0, "walk never finalized");
        assertGt(handler.ghostCancelled(), 0, "walk never cancelled");
        assertGt(handler.ghostClaims(), 0, "walk never claimed");
        // And the money invariant holds at the end of the walk.
        invariant_ethConservation();
    }
}
