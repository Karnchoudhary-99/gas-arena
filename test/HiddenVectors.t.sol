// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {ISolution} from "../src/ISolution.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";

/// @dev The overfitter the hidden round exists to catch: it never
///   sums anything, it just recognises the two public vectors by
///   length and returns their known answers. Blazingly cheap on
///   the public board, wrong on any input it has not seen.
contract HardcodedSumSolution is ISolution {
    function solve(bytes calldata input) external pure returns (bytes memory) {
        uint256 length;
        assembly {
            length := calldataload(add(input.offset, 0x20))
        }
        if (length == 3) return abi.encode(uint256(6));
        if (length == 5) return abi.encode(uint256(150));
        return abi.encode(uint256(0));
    }
}

contract HiddenVectorsTest is Test {
    Arena internal arena;
    SumArrayNaive internal naive;
    SumArrayOptimized internal optimized;
    HardcodedSumSolution internal hardcoded;
    address internal alice = makeAddr("alice"); // overfitter
    address internal bob = makeAddr("bob"); // honest
    address internal carol = makeAddr("carol"); // keeper / third party
    bytes32 internal salt = keccak256("hidden-vectors-test-salt");
    uint256 internal deadline;
    uint256 internal revealDeadline;

    receive() external payable {}

    function _vec(uint256[] memory values) internal pure returns (bytes memory) {
        return abi.encode(values);
    }

    function _expected(uint256[] memory values) internal view returns (bytes32) {
        uint256 sum = 0;
        for (uint256 i = 0; i < values.length; ++i) {
            sum += values[i];
        }
        return arena.expectedHash(abi.encode(sum));
    }

    function _publicVectors() internal view returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[] memory a = new uint256[](3);
        a[0] = 1;
        a[1] = 2;
        a[2] = 3;
        uint256[] memory b = new uint256[](5);
        for (uint256 i = 0; i < 5; ++i) {
            b[i] = (i + 1) * 10;
        }
        inputs = new bytes[](2);
        inputs[0] = _vec(a);
        inputs[1] = _vec(b);
        expected = new bytes32[](2);
        expected[0] = _expected(a);
        expected[1] = _expected(b);
    }

    function _hiddenVectors() internal view returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[] memory a = new uint256[](4);
        a[0] = 7;
        a[1] = 8;
        a[2] = 9;
        a[3] = 10;
        uint256[] memory b = new uint256[](1);
        b[0] = 100;
        inputs = new bytes[](2);
        inputs[0] = _vec(a);
        inputs[1] = _vec(b);
        expected = new bytes32[](2);
        expected[0] = _expected(a);
        expected[1] = _expected(b);
    }

    function _createFree() internal returns (uint256 challengeId) {
        (bytes[] memory inputs, bytes32[] memory expected) = _publicVectors();
        challengeId = arena.createChallenge("Sum the array", inputs, expected, 200_000, deadline);
    }

    function _createPrize() internal returns (uint256 challengeId) {
        (bytes[] memory inputs, bytes32[] memory expected) = _publicVectors();
        uint16[] memory shares = new uint16[](2);
        shares[0] = 7000;
        shares[1] = 3000;
        challengeId = arena.createChallenge{value: 1 ether}(
            "Sum the array", inputs, expected, 200_000, deadline, 0.1 ether, shares
        );
    }

    function _enable(uint256 challengeId, uint256 bond) internal {
        (bytes[] memory inputs, bytes32[] memory expected) = _hiddenVectors();
        bytes32 commitment = arena.hiddenCommitmentFor(inputs, expected, salt);
        arena.enableHiddenRound{value: bond}(challengeId, commitment, revealDeadline);
    }

    function _reveal(uint256 challengeId) internal {
        (bytes[] memory inputs, bytes32[] memory expected) = _hiddenVectors();
        arena.revealHiddenVectors(challengeId, inputs, expected, salt);
    }

    function setUp() public {
        arena = new Arena();
        naive = new SumArrayNaive();
        optimized = new SumArrayOptimized();
        hardcoded = new HardcodedSumSolution();
        deadline = block.timestamp + 1 days;
        revealDeadline = deadline + 2 days;
        vm.deal(address(this), 100 ether);
        vm.deal(alice, 10 ether);
        vm.deal(bob, 10 ether);
        vm.deal(carol, 10 ether);
    }

    function testEnableAndStatus() public {
        uint256 id = _createFree();
        _enable(id, 0.5 ether);
        (
            bool enabled,
            bytes32 commitment,
            uint256 revealBy,
            uint256 bond,
            bool revealed,
            bool voided,
            uint256 hiddenVectors,
            uint256 scored,
            uint256 players
        ) = arena.hiddenStatus(id);
        assertTrue(enabled);
        assertTrue(commitment != bytes32(0));
        assertEq(revealBy, revealDeadline);
        assertEq(bond, 0.5 ether);
        assertFalse(revealed);
        assertFalse(voided);
        assertEq(hiddenVectors, 0);
        assertEq(scored, 0);
        assertEq(players, 0);
    }

    function testEnableGuards() public {
        uint256 id = _createFree();
        (bytes[] memory inputs, bytes32[] memory expected) = _hiddenVectors();
        bytes32 commitment = arena.hiddenCommitmentFor(inputs, expected, salt);

        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Arena.NotChallengeCreator.selector, id));
        arena.enableHiddenRound{value: 1 ether}(id, commitment, revealDeadline);

        vm.expectRevert(Arena.HiddenCommitmentEmpty.selector);
        arena.enableHiddenRound{value: 1 ether}(id, bytes32(0), revealDeadline);

        vm.expectRevert(Arena.HiddenBondRequired.selector);
        arena.enableHiddenRound(id, commitment, revealDeadline);

        vm.expectRevert(abi.encodeWithSelector(Arena.RevealDeadlineInvalid.selector, id));
        arena.enableHiddenRound{value: 1 ether}(id, commitment, deadline);

        vm.expectRevert(abi.encodeWithSelector(Arena.RevealDeadlineInvalid.selector, id));
        arena.enableHiddenRound{value: 1 ether}(id, commitment, deadline + 31 days);

        _enable(id, 0.5 ether);
        vm.expectRevert(abi.encodeWithSelector(Arena.HiddenAlreadyEnabled.selector, id));
        arena.enableHiddenRound{value: 1 ether}(id, commitment, revealDeadline);
    }

    function testEnableAfterSubmissionOrDeadlineReverts() public {
        uint256 id = _createFree();
        vm.prank(bob);
        arena.submit(id, address(optimized));
        (bytes[] memory inputs, bytes32[] memory expected) = _hiddenVectors();
        bytes32 commitment = arena.hiddenCommitmentFor(inputs, expected, salt);
        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeHasSubmissions.selector, id));
        arena.enableHiddenRound{value: 1 ether}(id, commitment, revealDeadline);

        uint256 late = _createFree();
        vm.warp(deadline + 1);
        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeClosed.selector, late));
        arena.enableHiddenRound{value: 1 ether}(late, commitment, revealDeadline);
    }

    function testCommitmentDependsOnSaltAndVectors() public view {
        (bytes[] memory inputs, bytes32[] memory expected) = _hiddenVectors();
        bytes32 a = arena.hiddenCommitmentFor(inputs, expected, salt);
        bytes32 b = arena.hiddenCommitmentFor(inputs, expected, keccak256("other"));
        assertTrue(a != b);
        assertEq(a, arena.hiddenCommitmentFor(inputs, expected, salt));
    }

    function testFuzzCommitmentSaltSensitivity(bytes32 otherSalt) public view {
        vm.assume(otherSalt != salt);
        (bytes[] memory inputs, bytes32[] memory expected) = _hiddenVectors();
        assertTrue(
            arena.hiddenCommitmentFor(inputs, expected, salt) != arena.hiddenCommitmentFor(inputs, expected, otherSalt)
        );
    }

    function testRevealWindowAndCommitment() public {
        uint256 id = _createFree();
        _enable(id, 0.5 ether);
        (bytes[] memory inputs, bytes32[] memory expected) = _hiddenVectors();

        vm.expectRevert(abi.encodeWithSelector(Arena.HiddenNotRevealed.selector, id));
        arena.getHiddenVector(id, 0);

        vm.expectRevert(abi.encodeWithSelector(Arena.RevealTooEarly.selector, id));
        arena.revealHiddenVectors(id, inputs, expected, salt);

        vm.warp(deadline + 1);
        vm.expectRevert(abi.encodeWithSelector(Arena.CommitmentMismatch.selector, id));
        arena.revealHiddenVectors(id, inputs, expected, keccak256("wrong salt"));

        vm.expectRevert(Arena.VectorLengthMismatch.selector);
        arena.revealHiddenVectors(id, inputs, new bytes32[](1), salt);

        // Anyone holding the vectors and salt may reveal.
        vm.prank(carol);
        arena.revealHiddenVectors(id, inputs, expected, salt);
        (bytes memory input, bytes32 hash) = arena.getHiddenVector(id, 1);
        assertEq(input, inputs[1]);
        assertEq(hash, expected[1]);

        vm.expectRevert(abi.encodeWithSelector(Arena.HiddenAlreadyRevealed.selector, id));
        arena.revealHiddenVectors(id, inputs, expected, salt);
    }

    function testRevealAfterWindowClosedReverts() public {
        uint256 id = _createFree();
        _enable(id, 0.5 ether);
        vm.warp(revealDeadline + 1);
        (bytes[] memory inputs, bytes32[] memory expected) = _hiddenVectors();
        vm.expectRevert(abi.encodeWithSelector(Arena.RevealWindowClosed.selector, id));
        arena.revealHiddenVectors(id, inputs, expected, salt);
    }

    function testRevealOnPlainChallengeReverts() public {
        uint256 id = _createFree();
        vm.warp(deadline + 1);
        (bytes[] memory inputs, bytes32[] memory expected) = _hiddenVectors();
        vm.expectRevert(abi.encodeWithSelector(Arena.HiddenNotEnabled.selector, id));
        arena.revealHiddenVectors(id, inputs, expected, salt);
    }

    /// @dev The headline flow: the overfitter leads the public
    ///   board, the hidden round disqualifies it, and the honest
    ///   solution takes the final board, the prize and the bond
    ///   returns to the creator.
    function testOverfitterDisqualifiedHonestWins() public {
        uint256 id = _createPrize();
        _enable(id, 0.5 ether);
        vm.prank(alice);
        uint256 alicePublic = arena.submit{value: 0.1 ether}(id, address(hardcoded));
        vm.prank(bob);
        uint256 bobPublic = arena.submit{value: 0.1 ether}(id, address(optimized));
        assertLt(alicePublic, bobPublic, "overfitter should lead publicly");
        (address[] memory board,) = arena.leaderboard(id, 0, 10);
        assertEq(board[0], alice);

        vm.warp(deadline + 1);
        vm.expectRevert(abi.encodeWithSelector(Arena.HiddenNotRevealed.selector, id));
        arena.finalize(id);

        _reveal(id);
        vm.expectRevert(abi.encodeWithSelector(Arena.HiddenScoringIncomplete.selector, id, 0, 2));
        arena.finalize(id);

        vm.startPrank(carol); // permissionless scoring
        assertFalse(arena.scoreHidden(id, alice));
        assertTrue(arena.scoreHidden(id, bob));
        vm.stopPrank();

        assertTrue(arena.disqualifiedOf(id, alice));
        assertEq(arena.finalScoreOf(id, alice), 0);
        assertGt(arena.hiddenScoreOf(id, bob), 0);
        assertEq(arena.finalScoreOf(id, bob), bobPublic + arena.hiddenScoreOf(id, bob));

        (address[] memory finalBoard, uint256[] memory finalScores) = arena.leaderboard(id, 0, 10);
        assertEq(finalBoard.length, 1);
        assertEq(finalBoard[0], bob);
        assertEq(finalScores[0], arena.finalScoreOf(id, bob));
        (uint256 aliceRank,,) = arena.rankOf(id, alice);
        assertEq(aliceRank, 0);
        (uint256 bobRank,, uint256 bobGap) = arena.rankOf(id, bob);
        assertEq(bobRank, 1);
        assertEq(bobGap, 0);

        arena.finalize(id);
        // One qualified player under a 70/30 split renormalizes to
        // the whole 1.2 ether pool; bond back to the creator.
        assertEq(arena.claimableOf(id, bob), 1.2 ether);
        assertEq(arena.claimableOf(id, alice), 0);
        assertEq(arena.claimableOf(id, address(this)), 0.5 ether);
        vm.prank(bob);
        arena.claimPrize(id);
        arena.claimPrize(id);
        assertEq(address(arena).balance, 0);
    }

    function testScoreHiddenGuardsAndBatch() public {
        uint256 id = _createFree();
        _enable(id, 0.5 ether);
        vm.prank(alice);
        arena.submit(id, address(naive));
        vm.prank(bob);
        arena.submit(id, address(optimized));

        vm.expectRevert(abi.encodeWithSelector(Arena.HiddenNotRevealed.selector, id));
        arena.scoreHidden(id, alice);

        vm.warp(deadline + 1);
        _reveal(id);
        vm.expectRevert(abi.encodeWithSelector(Arena.PlayerNotScored.selector, id, carol));
        arena.scoreHidden(id, carol);

        assertEq(arena.scoreHiddenBatch(id, 0, 1), 1);
        assertEq(arena.scoreHiddenBatch(id, 0, 10), 1); // skips alice
        assertEq(arena.scoreHiddenBatch(id, 0, 10), 0);

        vm.expectRevert(abi.encodeWithSelector(Arena.AlreadyHiddenScored.selector, id, alice));
        arena.scoreHidden(id, alice);

        // Both honest: final board ranks by public + hidden.
        (address[] memory board, uint256[] memory scores) = arena.leaderboard(id, 0, 10);
        assertEq(board.length, 2);
        assertEq(board[0], bob);
        assertLt(scores[0], scores[1]);
        assertEq(scores[1], arena.finalScoreOf(id, alice));
    }

    function testCodeChangedDisqualifies() public {
        uint256 id = _createFree();
        _enable(id, 0.5 ether);
        vm.prank(bob);
        arena.submit(id, address(optimized));
        assertEq(arena.bestSolutionOf(id, bob), address(optimized));
        assertEq(arena.bestCodeHashOf(id, bob), address(optimized).codehash);

        // The address now holds different (still correct) code.
        vm.etch(address(optimized), address(naive).code);
        vm.warp(deadline + 1);
        _reveal(id);
        vm.expectEmit(true, true, false, true);
        emit Arena.HiddenDisqualified(id, bob, arena.DQ_CODE_CHANGED(), 0);
        assertFalse(arena.scoreHidden(id, bob));
        assertTrue(arena.disqualifiedOf(id, bob));
    }

    function testBestSolutionTracksPersonalBestOnly() public {
        uint256 id = _createFree();
        vm.startPrank(bob);
        arena.submit(id, address(naive));
        assertEq(arena.bestSolutionOf(id, bob), address(naive));
        arena.submit(id, address(optimized));
        assertEq(arena.bestSolutionOf(id, bob), address(optimized));
        arena.submit(id, address(naive)); // worse: best stays
        assertEq(arena.bestSolutionOf(id, bob), address(optimized));
        vm.stopPrank();
    }

    function testAllDisqualifiedPoolAndBondToCreator() public {
        uint256 id = _createPrize();
        _enable(id, 0.5 ether);
        vm.prank(alice);
        arena.submit{value: 0.1 ether}(id, address(hardcoded));
        vm.warp(deadline + 1);
        _reveal(id);
        assertFalse(arena.scoreHidden(id, alice));
        (address[] memory board,) = arena.leaderboard(id, 0, 10);
        assertEq(board.length, 0);
        arena.finalize(id);
        assertEq(arena.claimableOf(id, address(this)), 1.1 ether + 0.5 ether);
        assertEq(arena.claimableOf(id, alice), 0);
    }

    /// @dev No reveal by the reveal deadline: entry fees refunded,
    ///   bond split among players (dust to the first), seed back to
    ///   the creator, no winner crowned.
    function testVoidRefundsFeesAndSplitsBond() public {
        uint256 id = _createPrize();
        _enable(id, 1 ether + 1 wei);
        vm.prank(alice);
        arena.submit{value: 0.1 ether}(id, address(hardcoded));
        vm.prank(bob);
        arena.submit{value: 0.1 ether}(id, address(optimized));

        vm.warp(revealDeadline + 1);
        arena.finalize(id);
        (,,,,, bool voided,,,) = arena.hiddenStatus(id);
        assertTrue(voided);
        // Bond 1 ether + 1 wei over 2 players: 0.5 ether each,
        // the odd wei to the first player (alice).
        assertEq(arena.claimableOf(id, alice), 0.1 ether + 0.5 ether + 1 wei);
        assertEq(arena.claimableOf(id, bob), 0.1 ether + 0.5 ether);
        assertEq(arena.claimableOf(id, address(this)), 1 ether); // seed back

        uint256 aliceBefore = alice.balance;
        vm.prank(alice);
        arena.claimPrize(id);
        assertEq(alice.balance, aliceBefore + 0.6 ether + 1 wei);

        vm.expectRevert(abi.encodeWithSelector(Arena.AlreadyFinalized.selector, id));
        arena.finalize(id);
    }

    function testVoidNoPlayersReturnsPoolAndBond() public {
        uint256 id = _createPrize();
        _enable(id, 0.5 ether);
        vm.warp(revealDeadline + 1);
        arena.finalize(id);
        assertEq(arena.claimableOf(id, address(this)), 1 ether + 0.5 ether);
    }

    function testSeasonPointsFollowFinalBoard() public {
        uint256 seasonId = arena.createSeason("Season 1", revealDeadline);
        uint256 id = _createFree();
        _enable(id, 0.5 ether);
        arena.attachToSeason(seasonId, id);
        vm.prank(alice);
        arena.submit(id, address(hardcoded));
        vm.prank(bob);
        arena.submit(id, address(optimized));
        vm.warp(deadline + 1);
        _reveal(id);
        arena.scoreHiddenBatch(id, 0, 10);
        arena.finalize(id);
        assertEq(arena.seasonPointsOf(seasonId, bob), 25);
        assertEq(arena.seasonWinsOf(seasonId, bob), 1);
        assertEq(arena.seasonPointsOf(seasonId, alice), 0);
    }

    function testSeasonWindowMustCoverReveal() public {
        // Season ends after the submission deadline but before the
        // reveal deadline: attach must refuse.
        uint256 seasonId = arena.createSeason("Short season", deadline + 1 days);
        uint256 id = _createFree();
        _enable(id, 0.5 ether);
        vm.expectRevert(abi.encodeWithSelector(Arena.DeadlineAfterSeasonEnd.selector, id));
        arena.attachToSeason(seasonId, id);

        // And enabling after attach must refuse a reveal past the
        // season end.
        uint256 id2 = _createFree();
        arena.attachToSeason(seasonId, id2);
        (bytes[] memory inputs, bytes32[] memory expected) = _hiddenVectors();
        bytes32 commitment = arena.hiddenCommitmentFor(inputs, expected, salt);
        vm.expectRevert(abi.encodeWithSelector(Arena.RevealDeadlineInvalid.selector, id2));
        arena.enableHiddenRound{value: 0.5 ether}(id2, commitment, revealDeadline);
    }

    function testVoidAwardsNoSeasonPoints() public {
        uint256 seasonId = arena.createSeason("Season 1", revealDeadline);
        uint256 id = _createFree();
        _enable(id, 0.5 ether);
        arena.attachToSeason(seasonId, id);
        vm.prank(bob);
        arena.submit(id, address(optimized));
        vm.warp(revealDeadline + 1);
        arena.finalize(id);
        assertEq(arena.seasonPointsOf(seasonId, bob), 0);
        assertEq(arena.claimableOf(id, bob), 0.5 ether); // whole bond
    }
}
