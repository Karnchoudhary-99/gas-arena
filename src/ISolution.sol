// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

/// @title ISolution
/// @notice The one function every gas-arena submission must expose.
/// @dev The arena calls this with `staticcall`, so implementations must
///   be `view`/`pure` in effect: any state write, value transfer, or
///   reentrant call into the arena reverts the whole submission. The
///   input encoding is defined by each challenge (commonly
///   `abi.encode(...)` of the task arguments) and the returned bytes
///   are hashed and compared against the challenge's expected hash, so
///   solutions should return `abi.encode(result)` unless the challenge
///   says otherwise.
interface ISolution {
    /// @notice Compute the challenge output for one test vector.
    /// @param input The test vector's input bytes, exactly as the
    ///   challenge creator registered them.
    /// @return output The result bytes; `keccak256(abi.encode(output))`
    ///   must equal the vector's expected hash.
    function solve(bytes calldata input) external view returns (bytes memory output);
}
