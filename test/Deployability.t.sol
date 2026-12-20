// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Arena} from "../src/Arena.sol";

/// @notice EIP-170 regression guard. Arena once grew to 31,250
///   bytes of runtime — past the 24,576-byte contract-size limit,
///   so it could not deploy to a real EVM chain at all, however
///   green the test suite was (Foundry's test EVM does not enforce
///   EIP-170 on `new Arena()`). The fix split feature clusters
///   into external libraries (src/libraries/); these tests pin
///   Arena and every library under the limit so the next feature
///   cannot silently re-break deployability. CI also runs
///   `forge build --sizes`, which fails on any oversized contract.
contract DeployabilityTest is Test {
    uint256 internal constant EIP170_LIMIT = 24_576;

    function test_arenaRuntimeFitsEip170() public {
        Arena arena = new Arena();
        assertLe(address(arena).code.length, EIP170_LIMIT, "Arena runtime exceeds EIP-170");
    }

    function test_librariesFitEip170() public {
        string[12] memory libraries = [
            "BytecodeGate.sol:BytecodeGate",
            "VectorMeasure.sol:VectorMeasure",
            "Practice.sol:Practice",
            "Ranking.sol:Ranking",
            "SeasonStandings.sol:SeasonStandings",
            "Discovery.sol:Discovery",
            "Settlement.sol:Settlement",
            "HiddenRound.sol:HiddenRound",
            "Tags.sol:Tags",
            "Cards.sol:Cards",
            "Scoring.sol:Scoring",
            "Creation.sol:Creation"
        ];
        for (uint256 i = 0; i < libraries.length; ++i) {
            address deployed = deployCode(libraries[i]);
            assertGt(deployed.code.length, 0, libraries[i]);
            assertLe(deployed.code.length, EIP170_LIMIT, libraries[i]);
        }
    }
}
