// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {ISolution} from "../src/ISolution.sol";
import {SumArrayNaive, SumArrayOptimized} from "../src/examples/SumArray.sol";

contract WrongSolution is ISolution {
    function solve(bytes calldata) external pure returns (bytes memory) {
        return abi.encode(uint256(0));
    }
}

contract RevertingSolution is ISolution {
    function solve(bytes calldata) external pure returns (bytes memory) {
        revert("nope");
    }
}

/// @dev Tries to cache the answer in storage — exactly what staticcall
///   scoring must make impossible. Deliberately does not inherit
///   ISolution: a real cheat would not declare `view` either, and the
///   arena only cares about the selector.
contract StatefulSolution {
    uint256 public calls;

    function solve(bytes calldata input) external returns (bytes memory) {
        calls += 1;
        uint256[] memory values = abi.decode(input, (uint256[]));
        uint256 sum = 0;
        for (uint256 i = 0; i < values.length; ++i) {
            sum += values[i];
        }
        return abi.encode(sum);
    }
}

contract GasHogSolution is ISolution {
    function solve(bytes calldata) external pure returns (bytes memory) {
        uint256 acc = 0;
        for (uint256 i = 0; i < 1_000_000; ++i) {
            acc += i;
        }
        return abi.encode(acc);
    }
}

contract HugeReturnSolution is ISolution {
    function solve(bytes calldata) external pure returns (bytes memory) {
        return new bytes(16_384);
    }
}

contract ArenaTest is Test {
    Arena internal arena;
    SumArrayNaive internal naive;
    SumArrayOptimized internal optimized;
    uint256 internal challengeId;
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");

    function _sumInput(uint256[] memory values) internal pure returns (bytes memory) {
        return abi.encode(values);
    }

    function _sumExpected(uint256[] memory values) internal view returns (bytes32) {
        uint256 sum = 0;
        for (uint256 i = 0; i < values.length; ++i) {
            sum += values[i];
        }
        return arena.expectedHash(abi.encode(sum));
    }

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
        inputs[0] = _sumInput(a);
        inputs[1] = _sumInput(b);
        bytes32[] memory expected = new bytes32[](2);
        expected[0] = _sumExpected(a);
        expected[1] = _sumExpected(b);
        challengeId = arena.createChallenge("Sum the array", inputs, expected, 200_000, block.timestamp + 1 days);
    }

    function testCreateChallengeStoresVectors() public view {
        (address creator, string memory title, uint256 vectors,,,,,) = arena.getChallenge(challengeId);
        assertEq(creator, address(this));
        assertEq(title, "Sum the array");
        assertEq(vectors, 2);
        assertEq(arena.challengeCount(), 1);
        (bytes memory input, bytes32 expected) = arena.getVector(challengeId, 0);
        uint256[] memory a = new uint256[](3);
        a[0] = 1;
        a[1] = 2;
        a[2] = 3;
        assertEq(input, _sumInput(a));
        assertEq(expected, _sumExpected(a));
    }

    function testSubmitScoresAndCrownsLeader() public {
        vm.prank(alice);
        uint256 score = arena.submit(challengeId, address(naive));
        assertGt(score, 0);
        assertEq(arena.bestOf(challengeId, alice), score);
        (,,,,, address leader, uint256 bestScore, uint256 submissions) = arena.getChallenge(challengeId);
        assertEq(leader, alice);
        assertEq(bestScore, score);
        assertEq(submissions, 1);
    }

    function testOptimizedBeatsNaiveAndTakesLead() public {
        vm.prank(alice);
        uint256 naiveScore = arena.submit(challengeId, address(naive));
        vm.prank(bob);
        uint256 optimizedScore = arena.submit(challengeId, address(optimized));
        assertLt(optimizedScore, naiveScore);
        (,,,,, address leader, uint256 bestScore,) = arena.getChallenge(challengeId);
        assertEq(leader, bob);
        assertEq(bestScore, optimizedScore);
    }

    function testWorseResubmissionKeepsPersonalBest() public {
        vm.startPrank(alice);
        uint256 good = arena.submit(challengeId, address(optimized));
        uint256 worse = arena.submit(challengeId, address(naive));
        vm.stopPrank();
        assertGt(worse, good);
        assertEq(arena.bestOf(challengeId, alice), good);
        (,,,,,, uint256 bestScore, uint256 submissions) = arena.getChallenge(challengeId);
        assertEq(bestScore, good);
        assertEq(submissions, 2);
    }

    function testWrongAnswerReverts() public {
        WrongSolution wrong = new WrongSolution();
        vm.expectRevert(abi.encodeWithSelector(Arena.WrongAnswer.selector, 0));
        arena.submit(challengeId, address(wrong));
    }

    function testRevertingSolutionReverts() public {
        RevertingSolution reverting = new RevertingSolution();
        vm.expectRevert(abi.encodeWithSelector(Arena.VectorFailed.selector, 0));
        arena.submit(challengeId, address(reverting));
    }

    function testStatefulCheatCannotWriteUnderStaticcall() public {
        StatefulSolution stateful = new StatefulSolution();
        vm.expectRevert(abi.encodeWithSelector(Arena.VectorFailed.selector, 0));
        arena.submit(challengeId, address(stateful));
        assertEq(stateful.calls(), 0);
    }

    function testGasCapStopsGasHog() public {
        GasHogSolution hog = new GasHogSolution();
        vm.expectRevert(abi.encodeWithSelector(Arena.VectorFailed.selector, 0));
        arena.submit(challengeId, address(hog));
    }

    function testHugeReturnRejected() public {
        HugeReturnSolution huge = new HugeReturnSolution();
        vm.expectRevert(abi.encodeWithSelector(Arena.ReturnTooLarge.selector, 0));
        arena.submit(challengeId, address(huge));
    }

    function testSubmitGuards() public {
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownChallenge.selector, 99));
        arena.submit(99, address(naive));

        vm.expectRevert(Arena.SolutionNotContract.selector);
        arena.submit(challengeId, alice);

        vm.warp(block.timestamp + 1 days + 1);
        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeClosed.selector, challengeId));
        arena.submit(challengeId, address(naive));
    }

    function testCreateValidation() public {
        bytes[] memory inputs = new bytes[](1);
        inputs[0] = hex"00";
        bytes32[] memory expected = new bytes32[](1);
        uint256 deadline = block.timestamp + 1 days;

        vm.expectRevert(Arena.EmptyTitle.selector);
        arena.createChallenge("", inputs, expected, 100_000, deadline);

        vm.expectRevert(Arena.VectorLengthMismatch.selector);
        arena.createChallenge("x", inputs, new bytes32[](2), 100_000, deadline);

        vm.expectRevert(Arena.NoVectors.selector);
        arena.createChallenge("x", new bytes[](0), new bytes32[](0), 100_000, deadline);

        vm.expectRevert(Arena.ZeroGasCap.selector);
        arena.createChallenge("x", inputs, expected, 0, deadline);

        vm.expectRevert(Arena.DeadlineInPast.selector);
        arena.createChallenge("x", inputs, expected, 100_000, block.timestamp);
    }

    function testFuzzOptimizedSumMatchesExpected(uint256[] memory values) public {
        vm.assume(values.length <= 32);
        uint256 total = 0;
        for (uint256 i = 0; i < values.length; ++i) {
            values[i] = bound(values[i], 0, 1e18);
            total += values[i];
        }
        bytes[] memory inputs = new bytes[](1);
        inputs[0] = abi.encode(values);
        bytes32[] memory expected = new bytes32[](1);
        expected[0] = arena.expectedHash(abi.encode(total));
        uint256 id = arena.createChallenge("fuzz sum", inputs, expected, 500_000, block.timestamp + 1 hours);
        uint256 score = arena.submit(id, address(optimized));
        assertGt(score, 0);
        assertEq(arena.bestOf(id, address(this)), score);
    }
}
