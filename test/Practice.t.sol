// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {SubmissionPreview} from "../src/ArenaTypes.sol";
import {ISolution} from "../src/ISolution.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";

/// @dev Right on the first vector (sum 6), wrong on the second
///   (sum 150): proves the failing vector index is reported, not
///   just that something failed somewhere.
contract SecondVectorWrong is ISolution {
    function solve(bytes calldata) external pure returns (bytes memory) {
        return abi.encode(uint256(6));
    }
}

contract PracticeReverting is ISolution {
    function solve(bytes calldata) external pure returns (bytes memory) {
        revert("nope");
    }
}

contract PracticeHugeReturn is ISolution {
    function solve(bytes calldata) external pure returns (bytes memory) {
        return new bytes(16_384);
    }
}

/// @notice Practice scoring: the dry run must measure exactly what
///   submit measures, report gate and vector failures instead of
///   reverting, and leave every piece of arena state untouched.
contract PracticeTest is Test {
    Arena internal arena;
    SumArrayNaive internal naive;
    SumArrayOptimized internal optimized;
    uint256 internal challengeId;
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");

    bytes internal constant RETURNS_SIX = hex"60206000526020602052600660405260606000f3";

    function setUp() public {
        arena = new Arena();
        naive = new SumArrayNaive();
        optimized = new SumArrayOptimized();
        uint256[] memory a = new uint256[](3);
        a[0] = 1;
        a[1] = 2;
        a[2] = 3;
        uint256[] memory b = new uint256[](5);
        for (uint256 i = 0; i < 5; ++i) {
            b[i] = (i + 1) * 10;
        }
        bytes[] memory inputs = new bytes[](2);
        inputs[0] = abi.encode(a);
        inputs[1] = abi.encode(b);
        bytes32[] memory expected = new bytes32[](2);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
        expected[1] = arena.expectedHash(abi.encode(uint256(150)));
        challengeId = arena.createChallenge("Sum the array", inputs, expected, 200_000, block.timestamp + 1 days);
    }

    function _etch(bytes memory code) internal returns (address solution) {
        solution = makeAddr(string(abi.encodePacked("practice", code.length, gasleft())));
        vm.etch(solution, code);
    }

    function testPracticePassesAndMatchesSubmitScore() public {
        (bool passes, uint256 practice, uint256 failedVector, uint8 failure) =
            arena.practiceScore(challengeId, address(optimized));
        assertTrue(passes);
        assertGt(practice, 0);
        assertEq(failedVector, type(uint256).max);
        assertEq(failure, arena.PRACTICE_OK());
        // The dry run is the measurement: submitting the same code
        // records exactly the practice score.
        vm.prank(alice);
        uint256 submitted = arena.submit(challengeId, address(optimized));
        assertEq(submitted, practice);
    }

    function testPracticeLeavesNoTrace() public {
        arena.practiceScore(challengeId, address(naive));
        arena.practiceScore(challengeId, address(optimized));
        (,,,,, address leader, uint256 bestScore, uint256 submissions) = arena.getChallenge(challengeId);
        assertEq(leader, address(0));
        assertEq(bestScore, 0);
        assertEq(submissions, 0);
        assertEq(arena.playerCount(challengeId), 0);
        assertEq(arena.historyCount(challengeId), 0);
        assertEq(arena.bestOf(challengeId, alice), 0);
    }

    function testPracticeUnknownChallengeReverts() public {
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownChallenge.selector, 99));
        arena.practiceScore(99, address(optimized));
    }

    function testPracticeRanksNaiveAboveOptimized() public view {
        (, uint256 naiveScore,,) = arena.practiceScore(challengeId, address(naive));
        (, uint256 optimizedScore,,) = arena.practiceScore(challengeId, address(optimized));
        assertGt(naiveScore, optimizedScore);
    }

    function testPracticeReportsNotContract() public view {
        (bool passes, uint256 score, uint256 failedVector, uint8 failure) = arena.practiceScore(challengeId, alice);
        assertFalse(passes);
        assertEq(score, 0);
        assertEq(failedVector, type(uint256).max);
        assertEq(failure, arena.PRACTICE_NOT_CONTRACT());
    }

    function testPracticeReportsTooLarge() public {
        bytes memory code = new bytes(arena.MAX_SOLUTION_BYTES() + 1);
        for (uint256 i = 0; i < RETURNS_SIX.length; ++i) {
            code[i] = RETURNS_SIX[i];
        }
        (bool passes,, uint256 failedVector, uint8 failure) = arena.practiceScore(challengeId, _etch(code));
        assertFalse(passes);
        assertEq(failedVector, type(uint256).max);
        assertEq(failure, arena.PRACTICE_TOO_LARGE());
    }

    function testPracticeReportsProxy() public {
        address implementation = _etch(RETURNS_SIX);
        bytes memory creation = abi.encodePacked(
            hex"3d602d80600a3d3981f3363d3d373d3d3d363d73", implementation, hex"5af43d82803e903d91602b57fd5bf3"
        );
        address clone;
        assembly {
            clone := create(0, add(creation, 0x20), mload(creation))
        }
        (bool passes,,, uint8 failure) = arena.practiceScore(challengeId, clone);
        assertFalse(passes);
        assertEq(failure, arena.PRACTICE_PROXY());
    }

    function testPracticeReportsForbiddenOpcode() public {
        address forwarder = _etch(abi.encodePacked(RETURNS_SIX, hex"f4"));
        (bool passes,,, uint8 failure) = arena.practiceScore(challengeId, forwarder);
        assertFalse(passes);
        assertEq(failure, arena.PRACTICE_FORBIDDEN_OPCODE());
    }

    function testPracticeReportsWrongAnswerVector() public {
        SecondVectorWrong wrong = new SecondVectorWrong();
        (bool passes, uint256 partialScore, uint256 failedVector, uint8 failure) =
            arena.practiceScore(challengeId, address(wrong));
        assertFalse(passes);
        assertEq(failedVector, 1);
        assertEq(failure, arena.PRACTICE_WRONG_ANSWER());
        // Partial sum covers both vectors' measured gas: it is
        // diagnostic, and must be positive, not a silent zero.
        assertGt(partialScore, 0);
    }

    function testPracticeReportsRevertingVector() public {
        PracticeReverting reverting = new PracticeReverting();
        (bool passes,, uint256 failedVector, uint8 failure) = arena.practiceScore(challengeId, address(reverting));
        assertFalse(passes);
        assertEq(failedVector, 0);
        assertEq(failure, arena.PRACTICE_VECTOR_FAILED());
    }

    function testPracticeReportsOversizedReturn() public {
        PracticeHugeReturn huge = new PracticeHugeReturn();
        (bool passes,, uint256 failedVector, uint8 failure) = arena.practiceScore(challengeId, address(huge));
        assertFalse(passes);
        assertEq(failedVector, 0);
        assertEq(failure, arena.PRACTICE_RETURN_TOO_LARGE());
    }

    function testPracticeWorksAfterDeadlineAndOnCancelled() public {
        // Closed challenges stay practisable: learning from a
        // finished challenge must not need a live one.
        vm.warp(block.timestamp + 2 days);
        (bool passes,,,) = arena.practiceScore(challengeId, address(optimized));
        assertTrue(passes);
        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeClosed.selector, challengeId));
        arena.submit(challengeId, address(optimized));

        bytes[] memory inputs = new bytes[](1);
        inputs[0] = bytes("x");
        bytes32[] memory expected = new bytes32[](1);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
        uint256 cancelledId =
            arena.createChallenge("Soon cancelled", inputs, expected, 200_000, block.timestamp + 1 days);
        arena.cancelChallenge(cancelledId);
        address six = _etch(RETURNS_SIX);
        (bool cancelledPasses,,,) = arena.practiceScore(cancelledId, six);
        assertTrue(cancelledPasses);
    }

    function testBreakdownSumsToPracticeScore() public view {
        (uint8 failure, uint8[] memory vectorFailures, uint256[] memory gasUsed) =
            arena.practiceBreakdown(challengeId, address(naive));
        assertEq(failure, arena.PRACTICE_OK());
        assertEq(vectorFailures.length, 2);
        assertEq(gasUsed.length, 2);
        assertEq(vectorFailures[0], arena.PRACTICE_OK());
        assertEq(vectorFailures[1], arena.PRACTICE_OK());
        assertGt(gasUsed[0], 0);
        assertGt(gasUsed[1], 0);
        (, uint256 score,,) = arena.practiceScore(challengeId, address(naive));
        assertEq(gasUsed[0] + gasUsed[1], score);
    }

    function testBreakdownRunsEveryVectorPastFailure() public {
        // Wrong on vector 1 only: vector 0 still measured, and
        // the overall failure is the first (only) vector failure.
        SecondVectorWrong wrong = new SecondVectorWrong();
        (uint8 failure, uint8[] memory vectorFailures, uint256[] memory gasUsed) =
            arena.practiceBreakdown(challengeId, address(wrong));
        assertEq(failure, arena.PRACTICE_WRONG_ANSWER());
        assertEq(vectorFailures[0], arena.PRACTICE_OK());
        assertEq(vectorFailures[1], arena.PRACTICE_WRONG_ANSWER());
        assertGt(gasUsed[0], 0);
        assertGt(gasUsed[1], 0);
    }

    function testBreakdownGateFailureRunsNoVectors() public view {
        (uint8 failure, uint8[] memory vectorFailures, uint256[] memory gasUsed) =
            arena.practiceBreakdown(challengeId, alice);
        assertEq(failure, arena.PRACTICE_NOT_CONTRACT());
        assertEq(vectorFailures.length, 0);
        assertEq(gasUsed.length, 0);
    }

    function testBreakdownUnknownChallengeReverts() public {
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownChallenge.selector, 99));
        arena.practiceBreakdown(99, address(optimized));
    }

    function testPreviewOnEmptyBoardLeads() public view {
        SubmissionPreview memory preview = arena.previewSubmission(challengeId, alice, address(optimized));
        assertTrue(preview.passes);
        assertTrue(preview.submittable);
        assertEq(preview.entryFeeDue, 0);
        assertEq(preview.wouldRank, 1);
        assertEq(preview.gapToLeader, 0);
        assertTrue(preview.wouldLead);
        assertTrue(preview.personalBest);
    }

    function testPreviewBehindLeaderShowsGap() public {
        vm.prank(alice);
        uint256 aliceScore = arena.submit(challengeId, address(optimized));
        SubmissionPreview memory preview = arena.previewSubmission(challengeId, bob, address(naive));
        assertTrue(preview.passes);
        assertEq(preview.wouldRank, 2);
        assertEq(preview.gapToLeader, preview.score - aliceScore);
        assertFalse(preview.wouldLead);
        assertTrue(preview.personalBest);
        // Submitting lands exactly where the preview said.
        vm.prank(bob);
        arena.submit(challengeId, address(naive));
        (uint256 rank,, uint256 gap) = arena.rankOf(challengeId, bob);
        assertEq(rank, preview.wouldRank);
        assertEq(gap, preview.gapToLeader);
    }

    function testPreviewTieDoesNotPromiseLead() public {
        vm.prank(alice);
        arena.submit(challengeId, address(optimized));
        // Same code, same score: alice reached it first.
        SubmissionPreview memory preview = arena.previewSubmission(challengeId, bob, address(optimized));
        assertEq(preview.wouldRank, 2);
        assertEq(preview.gapToLeader, 0);
        assertFalse(preview.wouldLead);
        vm.prank(bob);
        arena.submit(challengeId, address(optimized));
        (uint256 rank,,) = arena.rankOf(challengeId, bob);
        assertEq(rank, 2);
    }

    function testPreviewNonImprovingKeepsCurrentRank() public {
        vm.prank(alice);
        arena.submit(challengeId, address(optimized));
        SubmissionPreview memory preview = arena.previewSubmission(challengeId, alice, address(naive));
        assertTrue(preview.passes);
        assertFalse(preview.personalBest);
        assertEq(preview.wouldRank, 1);
        assertEq(preview.gapToLeader, 0);
        assertTrue(preview.wouldLead);
        assertEq(preview.entryFeeDue, 0);
    }

    function testPreviewFailureAndEntryFee() public {
        bytes[] memory inputs = new bytes[](1);
        inputs[0] = bytes("x");
        bytes32[] memory expected = new bytes32[](1);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
        uint16[] memory shares = new uint16[](0);
        uint256 paidId = arena.createChallenge{value: 1 ether}(
            "Paid", inputs, expected, 200_000, block.timestamp + 1 days, 0.1 ether, shares
        );
        SecondVectorWrong wrong = new SecondVectorWrong();
        // Wrong returns 6, which passes this one-vector challenge;
        // use a reverting solution for the failure preview.
        PracticeReverting reverting = new PracticeReverting();
        SubmissionPreview memory preview = arena.previewSubmission(paidId, alice, address(reverting));
        assertFalse(preview.passes);
        assertEq(preview.failure, arena.PRACTICE_VECTOR_FAILED());
        assertTrue(preview.submittable);
        assertEq(preview.entryFeeDue, 0.1 ether);
        assertEq(preview.wouldRank, 0);
        assertFalse(preview.wouldLead);
        // A passing preview on the paid challenge still shows the
        // fee a first submission would owe.
        preview = arena.previewSubmission(paidId, alice, address(wrong));
        assertTrue(preview.passes);
        assertEq(preview.entryFeeDue, 0.1 ether);
        assertEq(preview.wouldRank, 1);
    }

    function testPreviewClosedChallengeNotSubmittable() public {
        vm.warp(block.timestamp + 2 days);
        SubmissionPreview memory preview = arena.previewSubmission(challengeId, alice, address(optimized));
        assertTrue(preview.passes);
        assertFalse(preview.submittable);
        assertEq(preview.wouldRank, 0);
        assertEq(preview.entryFeeDue, 0);
        assertFalse(preview.wouldLead);
    }
}
