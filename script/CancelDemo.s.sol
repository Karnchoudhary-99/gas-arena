// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Script, console} from "forge-std/Script.sol";
import {Arena} from "../src/Arena.sol";
import {SumArrayOptimized} from "../src/examples/SumArray.sol";

/// @notice Cancellation walkthrough: a creator seeds a challenge, a
///   sponsor tops it up, then the creator spots a mistake in the
///   vectors and cancels before anyone enters — seed and top-up
///   come back to whoever put them in, pulled with claimPrize.
///   Then the fence: once a player has entered, cancelling is
///   refused, so nobody can cancel out of paying a winner.
///   Simulation only (it pranks the players), so run it without
///   --broadcast:
///     forge script script/CancelDemo.s.sol
contract CancelDemo is Script {
    function run() external {
        Arena arena = new Arena();
        SumArrayOptimized optimized = new SumArrayOptimized();
        address creator = makeAddr("creator");
        address sponsor = makeAddr("sponsor");
        address alice = makeAddr("alice");
        vm.deal(creator, 10 ether);
        vm.deal(sponsor, 10 ether);
        vm.deal(alice, 1 ether);

        uint256 mistaken = _create(arena, creator, 1 ether);
        vm.prank(sponsor);
        arena.addPrize{value: 0.5 ether}(mistaken);
        console.log("pool before cancel (wei)", _pool(arena, mistaken));

        vm.prank(creator);
        arena.cancelChallenge(mistaken);
        console.log("cancelled", arena.isCancelled(mistaken));
        console.log("creator refund claimable (wei)", arena.claimableOf(mistaken, creator));
        console.log("sponsor refund claimable (wei)", arena.claimableOf(mistaken, sponsor));
        vm.prank(creator);
        arena.claimPrize(mistaken);
        vm.prank(sponsor);
        arena.claimPrize(mistaken);
        console.log("arena balance after refunds (wei)", address(arena).balance);

        // The fence: a challenge with an entry cannot be cancelled.
        uint256 live = _create(arena, creator, 1 ether);
        vm.prank(alice);
        arena.submit(live, address(optimized));
        vm.prank(creator);
        try arena.cancelChallenge(live) {
            console.log("cancel after entry: ALLOWED (bug)");
        } catch {
            console.log("cancel after entry: refused, as it must be");
        }
        console.log("live challenge still open", !arena.isCancelled(live));
    }

    function _pool(Arena arena, uint256 challengeId) internal view returns (uint256 pool) {
        (, pool,,) = arena.getPrizeInfo(challengeId);
    }

    function _create(Arena arena, address creator, uint256 seed) internal returns (uint256 challengeId) {
        uint256[] memory a = new uint256[](3);
        a[0] = 1;
        a[1] = 2;
        a[2] = 3;
        bytes[] memory inputs = new bytes[](1);
        inputs[0] = abi.encode(a);
        bytes32[] memory expected = new bytes32[](1);
        expected[0] = arena.expectedHash(abi.encode(uint256(6)));
        uint16[] memory noShares = new uint16[](0);
        vm.prank(creator);
        challengeId = arena.createChallenge{value: seed}(
            "Sum the array", inputs, expected, 1_000_000, block.timestamp + 1 days, 0, noShares
        );
    }
}
