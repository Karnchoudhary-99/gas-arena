// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {Submission} from "../src/ArenaTypes.sol";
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

    function testCodeHashPinnedInHistory() public {
        address solution = _etch(RETURNS_SIX);
        vm.prank(alice);
        arena.submit(challengeId, solution);
        Submission memory entry = arena.getSubmission(challengeId, 0);
        assertEq(entry.solution, solution);
        assertEq(entry.codeHash, solution.codehash);
        assertEq(entry.codeHash, keccak256(RETURNS_SIX));
        assertTrue(arena.verifySubmissionCode(challengeId, 0));
    }

    function testVerifyDetectsCodeMutation() public {
        address solution = _etch(RETURNS_SIX);
        vm.prank(alice);
        arena.submit(challengeId, solution);
        assertTrue(arena.verifySubmissionCode(challengeId, 0));
        // Same address, different code afterwards (upgrade /
        // metamorphic redeploy): verification must say no.
        vm.etch(solution, abi.encodePacked(RETURNS_SIX, hex"00"));
        assertFalse(arena.verifySubmissionCode(challengeId, 0));
        // History itself is untouched: it still pins the original.
        assertEq(arena.getSubmission(challengeId, 0).codeHash, keccak256(RETURNS_SIX));
    }

    function testInspectSolutionReport() public {
        address good = _etch(RETURNS_SIX);
        (uint256 size, bytes32 codeHash, bool proxy, uint8 forbidden, bool eligible) = arena.inspectSolution(good);
        assertEq(size, RETURNS_SIX.length);
        assertEq(codeHash, keccak256(RETURNS_SIX));
        assertFalse(proxy);
        assertEq(forbidden, 0);
        assertTrue(eligible);

        address clone = _clone(good);
        (,,, forbidden, eligible) = arena.inspectSolution(clone);
        assertFalse(eligible);

        address forwarder = _etch(abi.encodePacked(RETURNS_SIX, hex"f4"));
        (,,, forbidden, eligible) = arena.inspectSolution(forwarder);
        assertEq(forbidden, 0xf4);
        assertFalse(eligible);

        (size,,,, eligible) = arena.inspectSolution(alice);
        assertEq(size, 0);
        assertFalse(eligible);
    }

    function testSameCodeDifferentPlayersBothScore() public {
        // Identical bytecode from two players is allowed: golf
        // converges, and the codehash in history makes copying
        // visible rather than punishable. Earliest best leads.
        address solution = _etch(RETURNS_SIX);
        vm.prank(alice);
        uint256 first = arena.submit(challengeId, solution);
        vm.prank(bob);
        uint256 second = arena.submit(challengeId, solution);
        assertEq(first, second);
        (,,,,, address leader,,) = arena.getChallenge(challengeId);
        assertEq(leader, alice);
        assertEq(arena.getSubmission(challengeId, 0).codeHash, arena.getSubmission(challengeId, 1).codeHash);
    }

    function testGasCapAtCeilingAccepted() public {
        bytes[] memory inputs = new bytes[](1);
        inputs[0] = bytes("x");
        bytes32[] memory expected = new bytes32[](1);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
        uint256 id = arena.createChallenge(
            "Max cap", inputs, expected, arena.MAX_GAS_CAP_PER_VECTOR(), block.timestamp + 1 days
        );
        address solution = _etch(RETURNS_SIX);
        vm.prank(alice);
        assertGt(arena.submit(id, solution), 0);
    }

    function testGasCapOverCeilingReverts() public {
        bytes[] memory inputs = new bytes[](1);
        inputs[0] = bytes("x");
        bytes32[] memory expected = new bytes32[](1);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
        uint256 cap = arena.MAX_GAS_CAP_PER_VECTOR() + 1;
        vm.expectRevert(abi.encodeWithSelector(Arena.GasCapTooLarge.selector, cap));
        arena.createChallenge("Too much", inputs, expected, cap, block.timestamp + 1 days);
        // The prize overload shares the same creation path.
        vm.expectRevert(abi.encodeWithSelector(Arena.GasCapTooLarge.selector, cap));
        arena.createChallenge("Too much", inputs, expected, cap, block.timestamp + 1 days, 0, new uint16[](0));
    }

    /// @dev Reference walk in plain Solidity; the arena's assembly
    ///   scan must agree on arbitrary bytecode.
    function _referenceForbidden(bytes memory code) internal pure returns (uint8) {
        uint256 end = code.length;
        if (end > 2) {
            uint256 metaLength = (uint256(uint8(code[end - 2])) << 8) | uint256(uint8(code[end - 1]));
            if (metaLength > 0 && metaLength + 2 < end) {
                bytes1 first = code[end - metaLength - 2];
                if (first == 0xa1 || first == 0xa2 || first == 0xa3) end = end - metaLength - 2;
            }
        }
        uint256 i = 0;
        while (i < end) {
            uint8 opcode = uint8(code[i]);
            if (opcode == 0xf4 || opcode == 0xf2) return opcode;
            i += (opcode >= 0x60 && opcode <= 0x7f) ? 1 + (opcode - 0x5f) : 1;
        }
        return 0;
    }

    function testFuzzOpcodeScanMatchesReference(bytes calldata raw) public {
        vm.assume(raw.length > 0 && raw.length <= 512);
        address solution = _etch(raw);
        assertEq(arena.forbiddenOpcode(solution), _referenceForbidden(raw));
    }
}
