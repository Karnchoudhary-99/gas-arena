// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {ISolution} from "../src/ISolution.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";

/// @dev Correct SumArray answer, but burns extra gas first so tests
///   can place it deterministically below the naive solution.
contract SlowSumSolution is ISolution {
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
        // acc is folded in multiplied by zero: the loop must run,
        // the answer must not change.
        return abi.encode(sum + acc * 0);
    }
}

contract WrongSumSolution is ISolution {
    function solve(bytes calldata) external pure returns (bytes memory) {
        return abi.encode(uint256(0));
    }
}

/// @dev Wins prizes as a contract and tries to claim a second
///   challenge's prize from inside the first claim's transfer.
contract ReentrantClaimer {
    Arena internal arena;
    uint256 public secondChallenge;
    bool public reentryBlocked;

    constructor(Arena arena_) {
        arena = arena_;
    }

    function enter(uint256 challengeId, address solution) external {
        arena.submit(challengeId, solution);
    }

    function claim(uint256 challengeId, uint256 secondChallenge_) external {
        secondChallenge = secondChallenge_;
        arena.claimPrize(challengeId);
    }

    receive() external payable {
        if (secondChallenge == type(uint256).max) return;
        uint256 target = secondChallenge;
        secondChallenge = type(uint256).max;
        try arena.claimPrize(target) {
            reentryBlocked = false;
        } catch {
            reentryBlocked = true;
        }
    }
}

/// @dev A winner whose address rejects ETH: its claim must fail
///   without touching anyone else's prize or its own balance.
contract RejectingClaimer {
    Arena internal arena;

    constructor(Arena arena_) {
        arena = arena_;
    }

    function enter(uint256 challengeId, address solution) external {
        arena.submit(challengeId, solution);
    }

    function claim(uint256 challengeId) external {
        arena.claimPrize(challengeId);
    }

    receive() external payable {
        revert("no ETH");
    }
}

contract PrizesTest is Test {
    Arena internal arena;
    SumArrayNaive internal naive;
    SumArrayOptimized internal optimized;
    SlowSumSolution internal slow;
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal carol = makeAddr("carol");
    address internal sponsor = makeAddr("sponsor");

    uint256 internal constant ENTRY_FEE = 0.1 ether;
    uint256 internal constant SEED = 1 ether;

    receive() external payable {}

    function setUp() public {
        arena = new Arena();
        naive = new SumArrayNaive();
        optimized = new SumArrayOptimized();
        slow = new SlowSumSolution();
        vm.deal(alice, 10 ether);
        vm.deal(bob, 10 ether);
        vm.deal(carol, 10 ether);
        vm.deal(sponsor, 10 ether);
        vm.deal(address(this), 100 ether);
    }

    function _vectors() internal view returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[] memory a = new uint256[](3);
        a[0] = 1;
        a[1] = 2;
        a[2] = 3;
        inputs = new bytes[](1);
        inputs[0] = abi.encode(a);
        expected = new bytes32[](1);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
    }

    function _shares(uint16 a, uint16 b, uint16 c) internal pure returns (uint16[] memory shares) {
        shares = new uint16[](3);
        shares[0] = a;
        shares[1] = b;
        shares[2] = c;
    }

    function _prizeChallenge(uint256 entryFee, uint16[] memory shares, uint256 seed)
        internal
        returns (uint256 challengeId)
    {
        (bytes[] memory inputs, bytes32[] memory expected) = _vectors();
        challengeId = arena.createChallenge{value: seed}(
            "Sum the array", inputs, expected, 1_000_000, block.timestamp + 1 days, entryFee, shares
        );
    }

    function testSeedPoolAndSharesReadBack() public {
        uint256 id = _prizeChallenge(ENTRY_FEE, _shares(5000, 3000, 2000), SEED);
        (uint256 entryFee, uint256 pool, bool finalized, uint16[] memory shares) = arena.getPrizeInfo(id);
        assertEq(entryFee, ENTRY_FEE);
        assertEq(pool, SEED);
        assertFalse(finalized);
        assertEq(shares.length, 3);
        assertEq(shares[0], 5000);
        assertEq(shares[2], 2000);
        assertEq(address(arena).balance, SEED);
    }

    function testEmptySharesMeanWinnerTakeAll() public {
        uint256 id = _prizeChallenge(0, new uint16[](0), SEED);
        (,,, uint16[] memory shares) = arena.getPrizeInfo(id);
        assertEq(shares.length, 1);
        assertEq(shares[0], 10_000);
    }

    function testInvalidSharesRevert() public {
        (bytes[] memory inputs, bytes32[] memory expected) = _vectors();
        uint256 deadline = block.timestamp + 1 days;

        // Sum below 100%: part of the pool would be unassigned.
        vm.expectRevert(Arena.InvalidPrizeShares.selector);
        arena.createChallenge("x", inputs, expected, 100_000, deadline, 0, _shares(5000, 3000, 1000));

        // A zero share is a paid rank that pays nothing.
        vm.expectRevert(Arena.InvalidPrizeShares.selector);
        arena.createChallenge("x", inputs, expected, 100_000, deadline, 0, _shares(5000, 5000, 0));

        // More paid ranks than the bound allows.
        uint16[] memory many = new uint16[](11);
        for (uint256 i = 0; i < 10; ++i) {
            many[i] = 909;
        }
        many[10] = 910;
        vm.expectRevert(Arena.InvalidPrizeShares.selector);
        arena.createChallenge("x", inputs, expected, 100_000, deadline, 0, many);
    }

    function testEntryFeeChargedOnceOnFirstScore() public {
        uint256 id = _prizeChallenge(ENTRY_FEE, _shares(5000, 3000, 2000), SEED);

        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Arena.WrongEntryFee.selector, ENTRY_FEE, 0));
        arena.submit(id, address(naive));

        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Arena.WrongEntryFee.selector, ENTRY_FEE, ENTRY_FEE + 1));
        arena.submit{value: ENTRY_FEE + 1}(id, address(naive));

        uint256 before = alice.balance;
        vm.prank(alice);
        arena.submit{value: ENTRY_FEE}(id, address(naive));
        assertEq(alice.balance, before - ENTRY_FEE);
        (, uint256 pool,,) = arena.getPrizeInfo(id);
        assertEq(pool, SEED + ENTRY_FEE);

        // Improvements are free, and paying again is an error rather
        // than stranded wei.
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Arena.WrongEntryFee.selector, 0, ENTRY_FEE));
        arena.submit{value: ENTRY_FEE}(id, address(optimized));

        vm.prank(alice);
        arena.submit(id, address(optimized));
        (, pool,,) = arena.getPrizeInfo(id);
        assertEq(pool, SEED + ENTRY_FEE);
    }

    function testRevertingFirstAttemptKeepsTheFee() public {
        uint256 id = _prizeChallenge(ENTRY_FEE, _shares(5000, 3000, 2000), SEED);
        WrongSumSolution wrong = new WrongSumSolution();
        uint256 before = alice.balance;
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Arena.WrongAnswer.selector, 0));
        arena.submit{value: ENTRY_FEE}(id, address(wrong));
        assertEq(alice.balance, before);
        (, uint256 pool,,) = arena.getPrizeInfo(id);
        assertEq(pool, SEED);
    }

    function testFreeChallengeRejectsPayment() public {
        (bytes[] memory inputs, bytes32[] memory expected) = _vectors();
        uint256 id = arena.createChallenge("free", inputs, expected, 1_000_000, block.timestamp + 1 days);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Arena.WrongEntryFee.selector, 0, 1));
        arena.submit{value: 1}(id, address(naive));
    }

    function testSponsorTopUp() public {
        uint256 id = _prizeChallenge(0, _shares(5000, 3000, 2000), SEED);
        vm.prank(sponsor);
        arena.addPrize{value: 0.5 ether}(id);
        (, uint256 pool,,) = arena.getPrizeInfo(id);
        assertEq(pool, SEED + 0.5 ether);

        vm.expectRevert(Arena.ZeroPrize.selector);
        arena.addPrize(id);

        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownChallenge.selector, 99));
        arena.addPrize{value: 1}(99);

        // The pool freezes at the deadline.
        vm.warp(block.timestamp + 1 days + 1);
        vm.prank(sponsor);
        vm.expectRevert(abi.encodeWithSelector(Arena.PrizeClosed.selector, id));
        arena.addPrize{value: 1 ether}(id);
    }

    /// @dev Three ranked players: bob (optimized) < alice (naive) <
    ///   carol (slow), all entered with the fee paid.
    function _threeRankedPlayers(uint256 id) internal {
        vm.prank(bob);
        arena.submit{value: ENTRY_FEE}(id, address(optimized));
        vm.prank(alice);
        arena.submit{value: ENTRY_FEE}(id, address(naive));
        vm.prank(carol);
        arena.submit{value: ENTRY_FEE}(id, address(slow));
        (address[] memory players,) = arena.leaderboard(id, 0, 3);
        assertEq(players[0], bob);
        assertEq(players[1], alice);
        assertEq(players[2], carol);
    }

    function testFinalizeSplitsPoolByShares() public {
        uint256 id = _prizeChallenge(ENTRY_FEE, _shares(5000, 3000, 2000), SEED);
        _threeRankedPlayers(id);
        uint256 pool = SEED + 3 * ENTRY_FEE;

        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeNotEnded.selector, id));
        arena.finalize(id);

        vm.warp(block.timestamp + 1 days + 1);
        arena.finalize(id);
        assertEq(arena.claimableOf(id, bob), (pool * 5000) / 10_000);
        assertEq(arena.claimableOf(id, alice), (pool * 3000) / 10_000);
        assertEq(arena.claimableOf(id, carol), (pool * 2000) / 10_000);
        (, uint256 storedPool, bool finalized,) = arena.getPrizeInfo(id);
        assertEq(storedPool, pool);
        assertTrue(finalized);

        vm.expectRevert(abi.encodeWithSelector(Arena.AlreadyFinalized.selector, id));
        arena.finalize(id);
    }

    function testFinalizeDustGoesToRankOne() public {
        // 100 wei under 3333/3333/3334 divides to 33/33/33; the
        // remaining wei must land with rank 1, not strand.
        uint256 id = _prizeChallenge(0, _shares(3333, 3333, 3334), 100);
        vm.prank(bob);
        arena.submit(id, address(optimized));
        vm.prank(alice);
        arena.submit(id, address(naive));
        vm.prank(carol);
        arena.submit(id, address(slow));
        vm.warp(block.timestamp + 1 days + 1);
        arena.finalize(id);
        assertEq(arena.claimableOf(id, bob), 34);
        assertEq(arena.claimableOf(id, alice), 33);
        assertEq(arena.claimableOf(id, carol), 33);
    }

    function testFewerPlayersThanRanksRenormalizes() public {
        // Two players under 50/30/20: filled shares 5000+3000
        // renormalize, so 800 wei pays 500/300, not 400/240 with
        // 160 stranded.
        uint256 id = _prizeChallenge(0, _shares(5000, 3000, 2000), 800);
        vm.prank(bob);
        arena.submit(id, address(optimized));
        vm.prank(alice);
        arena.submit(id, address(naive));
        vm.warp(block.timestamp + 1 days + 1);
        arena.finalize(id);
        assertEq(arena.claimableOf(id, bob), 500);
        assertEq(arena.claimableOf(id, alice), 300);
    }

    function testWinnerTakeAllPaysOnlyLeader() public {
        uint256 id = _prizeChallenge(0, new uint16[](0), SEED);
        vm.prank(bob);
        arena.submit(id, address(optimized));
        vm.prank(alice);
        arena.submit(id, address(naive));
        vm.warp(block.timestamp + 1 days + 1);
        arena.finalize(id);
        assertEq(arena.claimableOf(id, bob), SEED);
        assertEq(arena.claimableOf(id, alice), 0);
    }

    function testNoPlayersRefundsCreator() public {
        uint256 id = _prizeChallenge(ENTRY_FEE, _shares(5000, 3000, 2000), SEED);
        vm.prank(sponsor);
        arena.addPrize{value: 0.5 ether}(id);
        vm.warp(block.timestamp + 1 days + 1);
        arena.finalize(id);
        assertEq(arena.claimableOf(id, address(this)), SEED + 0.5 ether);
        uint256 before = address(this).balance;
        arena.claimPrize(id);
        assertEq(address(this).balance, before + SEED + 0.5 ether);
        assertEq(address(arena).balance, 0);
    }

    function testClaimPaysOnce() public {
        uint256 id = _prizeChallenge(ENTRY_FEE, _shares(5000, 3000, 2000), SEED);
        _threeRankedPlayers(id);

        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(Arena.NothingToClaim.selector, id));
        arena.claimPrize(id);

        vm.warp(block.timestamp + 1 days + 1);
        arena.finalize(id);
        uint256 prize = arena.claimableOf(id, bob);
        uint256 before = bob.balance;
        vm.prank(bob);
        arena.claimPrize(id);
        assertEq(bob.balance, before + prize);
        assertEq(arena.claimableOf(id, bob), 0);

        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(Arena.NothingToClaim.selector, id));
        arena.claimPrize(id);

        vm.prank(sponsor);
        vm.expectRevert(abi.encodeWithSelector(Arena.NothingToClaim.selector, id));
        arena.claimPrize(id);
    }

    function testReentrantClaimBlocked() public {
        ReentrantClaimer claimer = new ReentrantClaimer(arena);
        uint256 first = _prizeChallenge(0, new uint16[](0), SEED);
        uint256 second = _prizeChallenge(0, new uint16[](0), SEED);
        claimer.enter(first, address(optimized));
        claimer.enter(second, address(optimized));
        vm.warp(block.timestamp + 1 days + 1);
        arena.finalize(first);
        arena.finalize(second);

        claimer.claim(first, second);
        assertTrue(claimer.reentryBlocked());
        assertEq(address(claimer).balance, SEED);
        // The second prize survived the blocked reentry untouched.
        assertEq(arena.claimableOf(second, address(claimer)), SEED);
        claimer.claim(second, type(uint256).max);
        assertEq(address(claimer).balance, 2 * SEED);
    }

    function testRejectingWinnerKeepsBalance() public {
        RejectingClaimer claimer = new RejectingClaimer(arena);
        uint256 id = _prizeChallenge(0, new uint16[](0), SEED);
        claimer.enter(id, address(optimized));
        vm.prank(alice);
        arena.submit(id, address(naive));
        vm.warp(block.timestamp + 1 days + 1);
        arena.finalize(id);
        vm.expectRevert(Arena.TransferFailed.selector);
        claimer.claim(id);
        assertEq(arena.claimableOf(id, address(claimer)), SEED);
    }

    function testFuzzFinalizeConservesPool(uint256 seed) public {
        seed = bound(seed, 0, 50 ether);
        uint256 id = _prizeChallenge(ENTRY_FEE, _shares(3333, 3333, 3334), seed);
        _threeRankedPlayers(id);
        uint256 pool = seed + 3 * ENTRY_FEE;
        vm.warp(block.timestamp + 1 days + 1);
        arena.finalize(id);
        uint256 total = arena.claimableOf(id, bob) + arena.claimableOf(id, alice) + arena.claimableOf(id, carol);
        assertEq(total, pool);
        assertEq(address(arena).balance, pool);
    }
}
