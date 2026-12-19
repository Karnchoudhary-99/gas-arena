// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Script, console} from "forge-std/Script.sol";
import {Arena} from "../src/Arena.sol";
import {SumArrayOptimized} from "../src/examples/SumArray.sol";
import {HardcodedSumSolution} from "../src/examples/HardcodedSum.sol";

/// @notice Hidden-round walkthrough: a creator commits to hidden
///   vectors (with a reveal bond) before anyone enters, an
///   overfitter that hardcoded the public answers tops the public
///   board, and after the deadline the reveal + permissionless
///   hidden scoring disqualifies it — the honest solution takes
///   the final board and the whole pool, the bond returns to the
///   creator. Simulation only (it pranks the players), so run it
///   without --broadcast:
///     forge script script/HiddenDemo.s.sol
contract HiddenDemo is Script {
    bytes32 internal constant SALT = keccak256("demo-salt-never-use-a-guessable-one");

    function run() external {
        Arena arena = new Arena();
        HardcodedSumSolution hardcoded = new HardcodedSumSolution();
        SumArrayOptimized optimized = new SumArrayOptimized();
        address creator = makeAddr("creator");
        address alice = makeAddr("alice");
        address bob = makeAddr("bob");
        vm.deal(creator, 10 ether);
        vm.deal(alice, 1 ether);
        vm.deal(bob, 1 ether);

        uint256 challengeId = _createWithHiddenRound(arena, creator);
        vm.prank(alice);
        uint256 alicePublic = arena.submit{value: 0.1 ether}(challengeId, address(hardcoded));
        vm.prank(bob);
        uint256 bobPublic = arena.submit{value: 0.1 ether}(challengeId, address(optimized));
        console.log("public score, overfitter (alice)", alicePublic);
        console.log("public score, honest (bob)      ", bobPublic);
        (address[] memory board,) = arena.leaderboard(challengeId, 0, 10);
        console.log("public leader is the overfitter:", board[0] == alice);

        vm.warp(block.timestamp + 1 days + 1);
        _reveal(arena, challengeId);
        uint256 scored = arena.scoreHiddenBatch(challengeId, 0, 10);
        console.log("players hidden-scored", scored);
        console.log("alice disqualified", arena.disqualifiedOf(challengeId, alice));
        console.log("bob hidden score", arena.hiddenScoreOf(challengeId, bob));
        console.log("bob final score ", arena.finalScoreOf(challengeId, bob));

        arena.finalize(challengeId);
        console.log("bob claimable (wei)    ", arena.claimableOf(challengeId, bob));
        console.log("creator bond back (wei)", arena.claimableOf(challengeId, creator));
        vm.prank(bob);
        arena.claimPrize(challengeId);
        vm.prank(creator);
        arena.claimPrize(challengeId);
        console.log("arena balance (wei)", address(arena).balance);
    }

    /// @dev Prize challenge (1 ether seed, 0.1 ether entry fee,
    ///   70/30 split) plus a 0.5 ether-bond hidden round committed
    ///   before any submission, revealable for two days after the
    ///   one-day submission window.
    function _createWithHiddenRound(Arena arena, address creator) internal returns (uint256 challengeId) {
        (bytes[] memory inputs, bytes32[] memory expected) = _vectors(false);
        uint16[] memory shares = new uint16[](2);
        shares[0] = 7000;
        shares[1] = 3000;
        vm.startPrank(creator);
        challengeId = arena.createChallenge{value: 1 ether}(
            "Sum the array", inputs, expected, 200_000, block.timestamp + 1 days, 0.1 ether, shares
        );
        (bytes[] memory hiddenInputs, bytes32[] memory hiddenExpected) = _vectors(true);
        bytes32 commitment = arena.hiddenCommitmentFor(hiddenInputs, hiddenExpected, SALT);
        arena.enableHiddenRound{value: 0.5 ether}(challengeId, commitment, block.timestamp + 3 days);
        vm.stopPrank();
    }

    function _reveal(Arena arena, uint256 challengeId) internal {
        (bytes[] memory hiddenInputs, bytes32[] memory hiddenExpected) = _vectors(true);
        arena.revealHiddenVectors(challengeId, hiddenInputs, hiddenExpected, SALT);
        console.log("hidden vectors revealed", hiddenInputs.length);
    }

    /// @dev Public vectors are the two the overfitter memorised
    ///   (lengths 3 and 5); hidden vectors use lengths it has
    ///   never seen, so its canned answers are wrong there.
    function _vectors(bool hidden) internal pure returns (bytes[] memory inputs, bytes32[] memory expected) {
        uint256[] memory a = new uint256[](hidden ? 4 : 3);
        uint256[] memory b = new uint256[](hidden ? 1 : 5);
        if (hidden) {
            a[0] = 7;
            a[1] = 8;
            a[2] = 9;
            a[3] = 10;
            b[0] = 100;
        } else {
            a[0] = 1;
            a[1] = 2;
            a[2] = 3;
            for (uint256 i = 0; i < 5; ++i) {
                b[i] = (i + 1) * 10;
            }
        }
        inputs = new bytes[](2);
        inputs[0] = abi.encode(a);
        inputs[1] = abi.encode(b);
        expected = new bytes32[](2);
        expected[0] = keccak256(abi.encode(abi.encode(_sum(a))));
        expected[1] = keccak256(abi.encode(abi.encode(_sum(b))));
    }

    function _sum(uint256[] memory values) internal pure returns (uint256 total) {
        for (uint256 i = 0; i < values.length; ++i) {
            total += values[i];
        }
    }
}
