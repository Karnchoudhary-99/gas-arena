// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

/// @title BytecodeGate
/// @notice External (delegatecall) library holding Arena's solution
///   bytecode gate, extracted so Arena's runtime fits EIP-170
///   (24,576 bytes). All functions are `external`/`public`, so this
///   code lives in the deployed library, not in Arena; Foundry
///   deploys and links it automatically in tests and scripts.
/// @dev Full NatSpec for each check lives on the Arena wrapper of
///   the same name, which is the public API.
library BytecodeGate {
    /// @dev Mirrors Arena.MAX_SOLUTION_BYTES / PRACTICE_* codes.
    uint256 internal constant MAX_SOLUTION_BYTES = 24_576;

    function isMinimalProxy(address solution) public view returns (bool) {
        bytes memory code = solution.code;
        if (code.length != 45) return false;
        // EIP-1167 runtime: prefix, implementation, suffix.
        bytes memory prefix = hex"363d3d373d3d3d363d73";
        bytes memory suffix = hex"5af43d82803e903d91602b57fd5bf3";
        for (uint256 i = 0; i < prefix.length; ++i) {
            if (code[i] != prefix[i]) return false;
        }
        for (uint256 i = 0; i < suffix.length; ++i) {
            if (code[30 + i] != suffix[i]) return false;
        }
        return true;
    }

    function forbiddenOpcode(address solution) public view returns (uint8) {
        bytes memory code = solution.code;
        uint256 end = code.length;
        if (end > 2) {
            uint256 metaLength = (uint256(uint8(code[end - 2])) << 8) | uint256(uint8(code[end - 1]));
            if (metaLength > 0 && metaLength + 2 < end) {
                bytes1 first = code[end - metaLength - 2];
                if (first == 0xa1 || first == 0xa2 || first == 0xa3) {
                    end = end - metaLength - 2;
                }
            }
        }
        // Assembly walk: this runs on every submission over up to
        // MAX_SOLUTION_BYTES of code, and the submitter pays for
        // it — a Solidity byte loop costs several times more.
        uint8 found = 0;
        assembly {
            let data := add(code, 0x20)
            let i := 0
            for {} lt(i, end) {} {
                let opcode := byte(0, mload(add(data, i)))
                if or(eq(opcode, 0xf4), eq(opcode, 0xf2)) {
                    found := opcode
                    break
                }
                switch and(gt(opcode, 0x5f), lt(opcode, 0x80))
                case 1 {
                    // PUSH1..PUSH32: skip opcode + immediate bytes.
                    i := add(i, sub(opcode, 0x5e))
                }
                default { i := add(i, 1) }
            }
        }
        return found;
    }

    function inspectSolution(address solution)
        external
        view
        returns (uint256 size, bytes32 codeHash, bool minimalProxy, uint8 forbidden, bool eligible)
    {
        size = solution.code.length;
        codeHash = solution.codehash;
        minimalProxy = isMinimalProxy(solution);
        forbidden = forbiddenOpcode(solution);
        eligible = size > 0 && size <= MAX_SOLUTION_BYTES && !minimalProxy && forbidden == 0;
    }

    /// @notice The submit bytecode gate as a report: first PRACTICE_*
    ///   gate code that applies, or 0. Order matches submit revert order.
    function practiceGate(address solution) external view returns (uint8) {
        if (solution.code.length == 0) return 1;
        if (solution.code.length > MAX_SOLUTION_BYTES) return 2;
        if (isMinimalProxy(solution)) return 3;
        if (forbiddenOpcode(solution) != 0) return 4;
        return 0;
    }
}
