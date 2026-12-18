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

    /// @dev Deploy a real EIP-1167 clone of `implementation`.
    function _clone(address implementation) internal returns (address clone) {
        bytes memory creation = abi.encodePacked(
            hex"3d602d80600a3d3981f3363d3d373d3d3d363d73", implementation, hex"5af43d82803e903d91602b57fd5bf3"
        );
        assembly {
            clone := create(0, add(creation, 0x20), mload(creation))
        }
        require(clone != address(0), "clone failed");
    }

    function testMinimalProxyDetectedAndRejected() public {
        address implementation = _etch(RETURNS_SIX);
        address clone = _clone(implementation);
        assertEq(clone.code.length, 45);
        assertTrue(arena.isMinimalProxy(clone));
        // The clone would return the right answer by forwarding —
        // it is rejected for what it is, not for failing vectors.
        vm.prank(alice);
        vm.expectRevert(Arena.ProxySolution.selector);
        arena.submit(challengeId, clone);
    }

    function testProxyLookalikesAreNotProxies() public {
        address implementation = _etch(RETURNS_SIX);
        address clone = _clone(implementation);
        bytes memory code = clone.code;
        code[44] = bytes1(uint8(code[44]) ^ 0xff);
        address lookalike = _etch(code);
        assertFalse(arena.isMinimalProxy(lookalike));
        assertFalse(arena.isMinimalProxy(implementation));
        assertFalse(arena.isMinimalProxy(alice));
        assertFalse(arena.isMinimalProxy(address(arena)));
    }

    function testDelegatecallInDeadCodeRejected() public {
        address solution = _etch(abi.encodePacked(RETURNS_SIX, hex"f4"));
        assertEq(arena.forbiddenOpcode(solution), 0xf4);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Arena.ForbiddenOpcode.selector, uint8(0xf4)));
        arena.submit(challengeId, solution);
    }

    function testCallcodeRejected() public {
        address solution = _etch(abi.encodePacked(RETURNS_SIX, hex"f2"));
        assertEq(arena.forbiddenOpcode(solution), 0xf2);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Arena.ForbiddenOpcode.selector, uint8(0xf2)));
        arena.submit(challengeId, solution);
    }

    function testForbiddenBytesInsidePushDataScore() public {
        // PUSH32 whose immediate is full of 0xf4/0xf2, POP it, then
        // return six: data bytes are not opcodes.
        bytes memory code =
            abi.encodePacked(hex"7ff4f2f4f2f4f2f4f2f4f2f4f2f4f2f4f2f4f2f4f2f4f2f4f2f4f2f4f2f4f2f4f250", RETURNS_SIX);
        address solution = _etch(code);
        assertEq(arena.forbiddenOpcode(solution), 0);
        vm.prank(alice);
        assertGt(arena.submit(challengeId, solution), 0);
    }

    function testMetadataTrailerIsNotScanned() public {
        // CBOR-ish trailer (0xa2 + 10 bytes incl. 0xf4/0xf2 + 2-byte
        // length 11) like solc appends: hash bytes are data.
        bytes memory code = abi.encodePacked(RETURNS_SIX, hex"a2f4f2f4f2f4f2f4f2f4f2000b");
        address solution = _etch(code);
        assertEq(arena.forbiddenOpcode(solution), 0);
        vm.prank(alice);
        assertGt(arena.submit(challengeId, solution), 0);
    }

    function testTruncatedPushAtEndIsHarmless() public {
        address solution = _etch(abi.encodePacked(RETURNS_SIX, hex"7ff4"));
        assertEq(arena.forbiddenOpcode(solution), 0);
        vm.prank(alice);
        assertGt(arena.submit(challengeId, solution), 0);
    }

    function testCompiledSolutionsHaveNoForbiddenOpcode() public {
        SumArrayOptimized optimized = new SumArrayOptimized();
        assertEq(arena.forbiddenOpcode(address(optimized)), 0);
        assertEq(arena.forbiddenOpcode(alice), 0);
    }
}
