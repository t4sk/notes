// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.33;

import {BN254} from "./lib/BN254.sol";
import {Groth16} from "./lib/Groth16.sol";
import {Verifier} from "./lib/Verifier.sol";
import {PoseidonT3, PoseidonT4} from "./lib/Poseidon.sol";
import {BoundParams} from "./lib/Types.sol";

interface IPool {
    function vks(uint256 n, uint256 m)
        external
        view
        returns (Groth16.VerifyingKey memory);
}

contract View {
    IPool public immutable pool;

    constructor(address p) {
        pool = IPool(p);
    }

    function vks(uint256 n, uint256 m)
        external
        view
        returns (Groth16.VerifyingKey memory)
    {
        return pool.vks(n, m);
    }

    // Check if G1 is a valid point
    function check(BN254.G1 memory a) external pure returns (bool) {
        return BN254.check(a);
    }

    // Check if G2 is a valid point
    function check(BN254.G2 memory a) external pure returns (bool) {
        return BN254.check(a);
    }

    // Check Groth16 proof
    function check(
        bytes32 root,
        BoundParams calldata params,
        Groth16.Proof calldata proof,
        // Nullifiers
        bytes32[] calldata nulls,
        // Commitments
        bytes32[] memory commits
    ) external view returns (bool) {
        return Verifier.check(
            pool.vks(nulls.length, commits.length),
            root,
            params,
            proof,
            nulls,
            commits
        );
    }

    function hash(BoundParams calldata params) external pure returns (uint256) {
        return Verifier.hash(params);
    }

    function poseidon(bytes32 x, bytes32 y) external pure returns (bytes32) {
        return PoseidonT3.poseidon([x, y]);
    }

    function poseidon(bytes32 x, bytes32 y, bytes32 z)
        external
        pure
        returns (bytes32)
    {
        return PoseidonT4.poseidon([x, y, z]);
    }
}
