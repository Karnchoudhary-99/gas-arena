// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Challenge} from "../ArenaTypes.sol";

/// @title Tags
/// @notice External (delegatecall) library holding Arena's
///   challenge-tag validation, storage and tag feeds, extracted
///   so Arena's runtime fits EIP-170 (24,576 bytes). A tag is a
///   short canonical slug ("arrays", "bit-tricks", "sorting"):
///   lowercase ASCII letters, digits and single interior hyphens.
///   Canonical form is enforced, never normalised, so the string a
///   creator sets is exactly the string every client looks up —
///   there is no second spelling of the same tag to fragment the
///   index.
/// @dev Full NatSpec lives on the Arena wrappers, the public API.
///   Errors and the event mirror Arena's signatures, so selectors
///   and topics match and delegatecall makes the emitting address
///   Arena (see docs/architecture.md).
library Tags {
    /// @dev Mirrors Arena.MAX_TAGS / MIN_TAG_BYTES / MAX_TAG_BYTES.
    uint256 internal constant MAX_TAGS = 5;
    uint256 internal constant MIN_TAG_BYTES = 2;
    uint256 internal constant MAX_TAG_BYTES = 24;
    /// @dev Mirrors Arena.MAX_PAGE.
    uint256 internal constant MAX_PAGE = 100;

    event ChallengeTagged(uint256 indexed challengeId, string[] tags);

    error NoTags();
    error TooManyTags();
    error InvalidTag(uint256 index);
    error DuplicateTag(uint256 index);
    // Mirrors of Arena lifecycle errors the set-once fence raises.
    error NotChallengeCreator(uint256 challengeId);
    error ChallengeIsCancelled(uint256 challengeId);
    error ChallengeHasSubmissions(uint256 challengeId);
    error ChallengeClosed(uint256 challengeId);
    error TagsAlreadySet(uint256 challengeId);

    /// @notice True when `tag` is a canonical tag slug: 2-24 bytes
    ///   of lowercase letters, digits and hyphens, starting and
    ///   ending with a letter or digit, with no two hyphens in a
    ///   row. Uppercase is invalid rather than folded to lowercase:
    ///   one tag, one spelling.
    function isValidTag(string memory tag) external pure returns (bool) {
        return _isValid(bytes(tag));
    }

    function _isValid(bytes memory tag) internal pure returns (bool) {
        uint256 len = tag.length;
        if (len < MIN_TAG_BYTES || len > MAX_TAG_BYTES) return false;
        for (uint256 i = 0; i < len; ++i) {
            bytes1 ch = tag[i];
            bool lower = ch >= "a" && ch <= "z";
            bool digit = ch >= "0" && ch <= "9";
            if (lower || digit) continue;
            if (ch != "-") return false;
            // A hyphen may only sit between two slug characters:
            // never first, never last, never doubled.
            if (i == 0 || i == len - 1) return false;
            if (tag[i - 1] == "-") return false;
        }
        return true;
    }

    /// @notice Validate and store `tags` on the challenge and append
    ///   the challenge to each tag's index. Owns the whole fence —
    ///   creator, lifecycle, set-once and the tag rules — so the
    ///   Arena wrapper is a single delegatecall. Validation of the
    ///   whole list runs
    ///   before any write, so a bad tag late in the list cannot
    ///   leave a half-tagged challenge behind (the revert would
    ///   undo it anyway — the order keeps the intent obvious).
    function setTags(
        Challenge storage c,
        uint256 challengeId,
        address caller,
        string[] calldata tags,
        mapping(bytes32 => uint256[]) storage byTag
    ) external {
        if (caller != c.creator) revert NotChallengeCreator(challengeId);
        if (c.cancelled) revert ChallengeIsCancelled(challengeId);
        if (c.submissions > 0) revert ChallengeHasSubmissions(challengeId);
        if (block.timestamp > c.deadline) revert ChallengeClosed(challengeId);
        if (c.tags.length > 0) revert TagsAlreadySet(challengeId);
        if (tags.length == 0) revert NoTags();
        if (tags.length > MAX_TAGS) revert TooManyTags();
        for (uint256 i = 0; i < tags.length; ++i) {
            if (!_isValid(bytes(tags[i]))) revert InvalidTag(i);
            bytes32 key = keccak256(bytes(tags[i]));
            for (uint256 j = 0; j < i; ++j) {
                if (keccak256(bytes(tags[j])) == key) revert DuplicateTag(i);
            }
        }
        for (uint256 i = 0; i < tags.length; ++i) {
            c.tags.push(tags[i]);
            byTag[keccak256(bytes(tags[i]))].push(challengeId);
        }
        emit ChallengeTagged(challengeId, tags);
    }

    /// @notice True when the challenge carries exactly `tag`. An
    ///   invalid or unknown tag is simply absent, never a revert,
    ///   so clients can probe freely.
    function hasTag(Challenge storage c, string calldata tag) external view returns (bool) {
        bytes32 key = keccak256(bytes(tag));
        for (uint256 i = 0; i < c.tags.length; ++i) {
            if (keccak256(bytes(c.tags[i])) == key) return true;
        }
        return false;
    }

    /// @notice The open challenges carrying one tag, soonest
    ///   deadline first (ties keep tag-index order), paged, with
    ///   the total open count for "page 1 of N". Open means exactly
    ///   what Arena.submit accepts — the same rule as the untagged
    ///   openChallenges feed, narrowed to one tag's index so the
    ///   scan is bounded by the tag's popularity, not the arena's.
    function openChallengesByTag(uint256[] storage ids, Challenge[] storage challenges, uint256 offset, uint256 limit)
        external
        view
        returns (uint256[] memory page, uint256 totalOpen)
    {
        uint256[] memory open = new uint256[](ids.length);
        for (uint256 i = 0; i < ids.length; ++i) {
            Challenge storage c = challenges[ids[i]];
            if (!c.cancelled && !c.finalized && block.timestamp <= c.deadline) {
                open[totalOpen] = ids[i];
                ++totalOpen;
            }
        }
        for (uint256 i = 1; i < totalOpen; ++i) {
            uint256 id = open[i];
            uint256 deadline = challenges[id].deadline;
            uint256 j = i;
            while (j > 0 && challenges[open[j - 1]].deadline > deadline) {
                open[j] = open[j - 1];
                --j;
            }
            open[j] = id;
        }
        uint256 count = _pageSize(totalOpen, offset, limit);
        page = new uint256[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = open[offset + i];
        }
    }

    /// @dev Entries in the page starting at `offset`: at most
    ///   `limit` (clamped to MAX_PAGE) and never past `total`.
    function _pageSize(uint256 total, uint256 offset, uint256 limit) internal pure returns (uint256) {
        if (offset >= total || limit == 0) return 0;
        if (limit > MAX_PAGE) limit = MAX_PAGE;
        uint256 remaining = total - offset;
        return limit < remaining ? limit : remaining;
    }
}
