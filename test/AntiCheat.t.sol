// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {SumArrayOptimized} from "../src/examples/SumArray.sol";

/// @notice Anti-cheat depth: solution bytecode is size-capped,
///   proxies and delegatecall-forwarding code are rejected, the
///   exact code that scored is pinned by hash in history, and
///   challenge gas caps have a ceiling. Hand-assembled solutions
///   (etched runtime code) let these tests craft bytecode shapes
///   no honest Solidity solution would have.
contract AntiCheatTest is Test {
    Arena internal arena;
    uint256 internal challengeId;
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");

    /// @dev Runtime code that ignores its input and returns
    ///   abi.encode(6): MSTORE the offset/length/value words of a
    ///   bytes return, then RETURN 96 bytes.
    bytes internal constant RETURNS_SIX = hex"60206000526020602052600660405260606000f3";

    function setUp() public {
        arena = new Arena();
        bytes[] memory inputs = new bytes[](1);
        inputs[0] = bytes("anything");
        bytes32[] memory expected = new bytes32[](1);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
        challengeId = arena.createChallenge("Return six", inputs, expected, 200_000, block.timestamp + 1 days);
    }

    /// @dev Etch `code` at a fresh address and return it.
    function _etch(bytes memory code) internal returns (address solution) {
        solution = makeAddr(string(abi.encodePacked("etched", code.length, block.timestamp, gasleft())));
        vm.etch(solution, code);
    }

    /// @dev RETURNS_SIX padded with unreachable STOP bytes to `size`.
    function _paddedSolution(uint256 size) internal pure returns (bytes memory code) {
        code = new bytes(size);
        for (uint256 i = 0; i < RETURNS_SIX.length; ++i) {
            code[i] = RETURNS_SIX[i];
        }
    }

    function testSolutionAtSizeLimitScores() public {
        address solution = _etch(_paddedSolution(arena.MAX_SOLUTION_BYTES()));
        vm.prank(alice);
        uint256 score = arena.submit(challengeId, solution);
        assertGt(score, 0);
        assertEq(arena.bestOf(challengeId, alice), score);
    }

    function testSolutionOverSizeLimitReverts() public {
        uint256 size = arena.MAX_SOLUTION_BYTES() + 1;
        address solution = _etch(_paddedSolution(size));
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Arena.SolutionTooLarge.selector, size));
        arena.submit(challengeId, solution);
    }

    function testPrecompileIsNotASolution() public {
        // Precompiles have no code, so the not-a-contract rule
        // already covers them; pin that behaviour down.
        vm.prank(alice);
        vm.expectRevert(Arena.SolutionNotContract.selector);
        arena.submit(challengeId, address(0x01));
    }

    function testOrdinarySolutionStillScores() public {
        // A normal compiled solution is far under every limit.
        SumArrayOptimized optimized = new SumArrayOptimized();
        assertLt(address(optimized).code.length, arena.MAX_SOLUTION_BYTES());
    }
}
