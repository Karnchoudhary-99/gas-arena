// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";
import {SumArrayOptimized} from "../src/examples/SumArray.sol";

/// @notice Challenge tags: canonical slugs a creator sets exactly
///   once, before anyone enters, so topic discovery from chain
///   state can trust the labels players entered under.
contract TagsTest is Test {
    Arena internal arena;
    SumArrayOptimized internal optimized;
    address internal creator = makeAddr("creator");
    address internal alice = makeAddr("alice");

    event ChallengeTagged(uint256 indexed challengeId, string[] tags);

    function setUp() public {
        arena = new Arena();
        optimized = new SumArrayOptimized();
        vm.deal(creator, 10 ether);
        vm.deal(alice, 10 ether);
    }

    function _create(uint256 deadline) internal returns (uint256) {
        uint256[] memory a = new uint256[](3);
        a[0] = 1;
        a[1] = 2;
        a[2] = 3;
        bytes[] memory inputs = new bytes[](1);
        inputs[0] = abi.encode(a);
        bytes32[] memory expected = new bytes32[](1);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
        vm.prank(creator);
        return arena.createChallenge("Sum the array", inputs, expected, 200_000, deadline);
    }

    function _tags(string memory a) internal pure returns (string[] memory tags) {
        tags = new string[](1);
        tags[0] = a;
    }

    function _tags(string memory a, string memory b) internal pure returns (string[] memory tags) {
        tags = new string[](2);
        tags[0] = a;
        tags[1] = b;
    }

    function testSetGetAndHasTag() public {
        uint256 id = _create(block.timestamp + 1 days);
        assertEq(arena.getChallengeTags(id).length, 0, "untagged by default");
        assertFalse(arena.hasTag(id, "arrays"));

        string[] memory tags = _tags("arrays", "calldata");
        vm.expectEmit(true, false, false, true, address(arena));
        emit ChallengeTagged(id, tags);
        vm.prank(creator);
        arena.setChallengeTags(id, tags);

        string[] memory stored = arena.getChallengeTags(id);
        assertEq(stored.length, 2);
        assertEq(stored[0], "arrays");
        assertEq(stored[1], "calldata");
        assertTrue(arena.hasTag(id, "arrays"));
        assertTrue(arena.hasTag(id, "calldata"));
        assertFalse(arena.hasTag(id, "sorting"));
        // Probing with a non-canonical spelling is absent, not a
        // revert and never a match: one tag, one spelling.
        assertFalse(arena.hasTag(id, "Arrays"));
        assertFalse(arena.hasTag(id, ""));
    }

    function testUnknownChallengeReverts() public {
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownChallenge.selector, 7));
        arena.getChallengeTags(7);
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownChallenge.selector, 7));
        arena.hasTag(7, "arrays");
        vm.prank(creator);
        vm.expectRevert(abi.encodeWithSelector(Arena.UnknownChallenge.selector, 7));
        arena.setChallengeTags(7, _tags("arrays"));
    }

    function testIsValidTagTable() public view {
        // Valid: bounds, digits, single interior hyphens.
        assertTrue(arena.isValidTag("ab"));
        assertTrue(arena.isValidTag("arrays"));
        assertTrue(arena.isValidTag("bit-tricks"));
        assertTrue(arena.isValidTag("a1-b2"));
        assertTrue(arena.isValidTag("123"));
        assertTrue(arena.isValidTag("abcdefghijklmnopqrstuvwx")); // 24 bytes
        // Invalid: length outside 2-24.
        assertFalse(arena.isValidTag(""));
        assertFalse(arena.isValidTag("a"));
        assertFalse(arena.isValidTag("abcdefghijklmnopqrstuvwxy")); // 25 bytes
        // Invalid: charset — uppercase is not folded, ever.
        assertFalse(arena.isValidTag("Arrays"));
        assertFalse(arena.isValidTag("bit_tricks"));
        assertFalse(arena.isValidTag("bit tricks"));
        assertFalse(arena.isValidTag("arrays!"));
        assertFalse(arena.isValidTag(unicode"café"));
        // Invalid: hyphen placement.
        assertFalse(arena.isValidTag("-arrays"));
        assertFalse(arena.isValidTag("arrays-"));
        assertFalse(arena.isValidTag("bit--tricks"));
    }

    /// @notice Whatever the fuzzer hands in, a tag the arena calls
    ///   valid must satisfy every canonical rule — the properties
    ///   the index relies on, checked without re-implementing the
    ///   validator as its own oracle.
    function testFuzzValidTagProperties(string memory tag) public view {
        if (!arena.isValidTag(tag)) return;
        bytes memory b = bytes(tag);
        assertGe(b.length, 2);
        assertLe(b.length, 24);
        for (uint256 i = 0; i < b.length; ++i) {
            bytes1 ch = b[i];
            bool slug = (ch >= "a" && ch <= "z") || (ch >= "0" && ch <= "9") || ch == "-";
            assertTrue(slug, "valid tag outside slug charset");
            if (ch == "-") {
                assertGt(i, 0, "leading hyphen");
                assertLt(i, b.length - 1, "trailing hyphen");
                assertTrue(b[i - 1] != "-", "double hyphen");
            }
        }
    }

    function testOnlyCreatorSetsTags() public {
        uint256 id = _create(block.timestamp + 1 days);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Arena.NotChallengeCreator.selector, id));
        arena.setChallengeTags(id, _tags("arrays"));
        assertEq(arena.getChallengeTags(id).length, 0);
    }

    function testTagsAreSetExactlyOnce() public {
        uint256 id = _create(block.timestamp + 1 days);
        vm.startPrank(creator);
        arena.setChallengeTags(id, _tags("arrays"));
        vm.expectRevert(abi.encodeWithSelector(Arena.TagsAlreadySet.selector, id));
        arena.setChallengeTags(id, _tags("sorting"));
        vm.stopPrank();
        assertEq(arena.getChallengeTags(id)[0], "arrays", "original labels stand");
    }

    function testNoTagsAfterFirstSubmission() public {
        uint256 id = _create(block.timestamp + 1 days);
        vm.prank(alice);
        arena.submit(id, address(optimized));
        vm.prank(creator);
        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeHasSubmissions.selector, id));
        arena.setChallengeTags(id, _tags("arrays"));
    }

    function testNoTagsAfterDeadline() public {
        uint256 deadline = block.timestamp + 1 days;
        uint256 id = _create(deadline);
        // The deadline second itself is still open, matching submit.
        vm.warp(deadline);
        vm.prank(creator);
        arena.setChallengeTags(id, _tags("arrays"));

        uint256 late = _create(deadline + 1 days);
        vm.warp(deadline + 1 days + 1);
        vm.prank(creator);
        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeClosed.selector, late));
        arena.setChallengeTags(late, _tags("arrays"));
    }

    function testNoTagsOnCancelledChallenge() public {
        uint256 id = _create(block.timestamp + 1 days);
        vm.startPrank(creator);
        arena.cancelChallenge(id);
        vm.expectRevert(abi.encodeWithSelector(Arena.ChallengeIsCancelled.selector, id));
        arena.setChallengeTags(id, _tags("arrays"));
        vm.stopPrank();
    }

    function testTagListRules() public {
        uint256 id = _create(block.timestamp + 1 days);
        vm.startPrank(creator);

        vm.expectRevert(Arena.NoTags.selector);
        arena.setChallengeTags(id, new string[](0));

        string[] memory six = new string[](6);
        six[0] = "aa";
        six[1] = "bb";
        six[2] = "cc";
        six[3] = "dd";
        six[4] = "ee";
        six[5] = "ff";
        vm.expectRevert(Arena.TooManyTags.selector);
        arena.setChallengeTags(id, six);

        // The offending index is reported, wherever it sits.
        vm.expectRevert(abi.encodeWithSelector(Arena.InvalidTag.selector, 1));
        arena.setChallengeTags(id, _tags("arrays", "Not Canonical"));

        vm.expectRevert(abi.encodeWithSelector(Arena.DuplicateTag.selector, 1));
        arena.setChallengeTags(id, _tags("arrays", "arrays"));

        vm.stopPrank();
        // Every failure above left the challenge untagged, so the
        // creator can fix the list and set it for real.
        assertEq(arena.getChallengeTags(id).length, 0);
        vm.prank(creator);
        arena.setChallengeTags(id, _tags("arrays"));
        assertTrue(arena.hasTag(id, "arrays"));
    }

    function testMaxTagsAccepted() public {
        uint256 id = _create(block.timestamp + 1 days);
        string[] memory five = new string[](5);
        five[0] = "arrays";
        five[1] = "calldata";
        five[2] = "loops";
        five[3] = "memory";
        five[4] = "unchecked";
        vm.prank(creator);
        arena.setChallengeTags(id, five);
        assertEq(arena.getChallengeTags(id).length, arena.MAX_TAGS());
    }

    function _createTagged(uint256 deadline, string[] memory tags) internal returns (uint256 id) {
        id = _create(deadline);
        vm.prank(creator);
        arena.setChallengeTags(id, tags);
    }

    function testTagIndexOrderCountAndPaging() public {
        uint256 first = _createTagged(block.timestamp + 3 days, _tags("arrays", "loops"));
        uint256 untagged = _create(block.timestamp + 3 days);
        uint256 second = _createTagged(block.timestamp + 2 days, _tags("arrays"));
        uint256 third = _createTagged(block.timestamp + 1 days, _tags("sorting", "arrays"));

        assertEq(arena.tagChallengeCount("arrays"), 3);
        assertEq(arena.tagChallengeCount("loops"), 1);
        assertEq(arena.tagChallengeCount("sorting"), 1);
        assertEq(arena.tagChallengeCount("unknown"), 0);
        assertEq(arena.tagChallengeCount("Not Canonical"), 0, "invalid tags were never indexed");

        (uint256[] memory page, uint256 total) = arena.challengesByTag("arrays", 0, 100);
        assertEq(total, 3);
        assertEq(page.length, 3);
        assertEq(page[0], first, "tagging order, not deadline order");
        assertEq(page[1], second);
        assertEq(page[2], third);
        assertTrue(untagged != page[0] && untagged != page[1] && untagged != page[2]);

        (uint256[] memory tail, uint256 tailTotal) = arena.challengesByTag("arrays", 2, 100);
        assertEq(tailTotal, 3, "total survives paging");
        assertEq(tail.length, 1);
        assertEq(tail[0], third);
        (uint256[] memory past, uint256 pastTotal) = arena.challengesByTag("arrays", 3, 10);
        assertEq(past.length, 0);
        assertEq(pastTotal, 3);
        (uint256[] memory none, uint256 noneTotal) = arena.challengesByTag("unknown", 0, 10);
        assertEq(none.length, 0);
        assertEq(noneTotal, 0);
    }

    function testOpenChallengesByTagSoonestDeadlineFirst() public {
        uint256 late = _createTagged(block.timestamp + 3 days, _tags("arrays"));
        uint256 soon = _createTagged(block.timestamp + 1 days, _tags("arrays"));
        uint256 mid = _createTagged(block.timestamp + 2 days, _tags("arrays"));
        _createTagged(block.timestamp + 1 days, _tags("sorting"));

        (uint256[] memory page, uint256 totalOpen) = arena.openChallengesByTag("arrays", 0, 100);
        assertEq(totalOpen, 3);
        assertEq(page[0], soon);
        assertEq(page[1], mid);
        assertEq(page[2], late);

        (uint256[] memory secondPage, uint256 totalAgain) = arena.openChallengesByTag("arrays", 1, 1);
        assertEq(totalAgain, 3);
        assertEq(secondPage.length, 1);
        assertEq(secondPage[0], mid);
    }

    function testOpenChallengesByTagExcludesClosedStates() public {
        uint256 open = _createTagged(block.timestamp + 2 days, _tags("arrays"));
        uint256 cancelled = _createTagged(block.timestamp + 2 days, _tags("arrays"));
        uint256 expiring = _createTagged(block.timestamp + 1 days, _tags("arrays"));
        vm.prank(creator);
        arena.cancelChallenge(cancelled);

        // At the deadline second the expiring challenge is still
        // open, exactly as submit sees it; one second later it is
        // out of the feed but stays in the archive.
        vm.warp(block.timestamp + 1 days);
        (, uint256 atDeadline) = arena.openChallengesByTag("arrays", 0, 100);
        assertEq(atDeadline, 2, "open + expiring, cancelled excluded");
        vm.warp(block.timestamp + 1);
        (uint256[] memory page, uint256 totalOpen) = arena.openChallengesByTag("arrays", 0, 100);
        assertEq(totalOpen, 1);
        assertEq(page[0], open);
        assertEq(arena.tagChallengeCount("arrays"), 3, "archive keeps every lifecycle state");

        // Finalized challenges leave the open feed too.
        vm.warp(block.timestamp + 2 days);
        arena.finalize(open);
        (, uint256 afterFinalize) = arena.openChallengesByTag("arrays", 0, 100);
        assertEq(afterFinalize, 0);
    }

    /// @notice Random tag assignments over a small tag set: the
    ///   index must contain exactly the challenges carrying each
    ///   tag, once each, agreeing with hasTag on every entry.
    function testFuzzTagIndexConsistency(uint256 seed) public {
        string[3] memory pool = ["arrays", "sorting", "bit-tricks"];
        uint256[3] memory expected;
        for (uint256 i = 0; i < 12; ++i) {
            uint256 pick = uint256(keccak256(abi.encode(seed, i))) % 4; // 3 = untagged
            if (pick == 3) {
                _create(block.timestamp + 1 days);
            } else {
                _createTagged(block.timestamp + 1 days, _tags(pool[pick]));
                ++expected[pick];
            }
        }
        for (uint256 t = 0; t < 3; ++t) {
            assertEq(arena.tagChallengeCount(pool[t]), expected[t]);
            (uint256[] memory page, uint256 total) = arena.challengesByTag(pool[t], 0, 100);
            assertEq(total, expected[t]);
            assertEq(page.length, expected[t]);
            for (uint256 i = 0; i < page.length; ++i) {
                assertTrue(arena.hasTag(page[i], pool[t]), "indexed challenge carries the tag");
                for (uint256 j = i + 1; j < page.length; ++j) {
                    assertTrue(page[i] != page[j], "no challenge indexed twice");
                }
            }
            (, uint256 totalOpen) = arena.openChallengesByTag(pool[t], 0, 100);
            assertEq(totalOpen, expected[t], "all tagged challenges still open");
        }
    }
}
