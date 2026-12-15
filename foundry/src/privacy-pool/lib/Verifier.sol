// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.33;

import {BN254} from "./BN254.sol";
import {Groth16} from "./Groth16.sol";
import {BoundParams} from "./Types.sol";

library Verifier {
    function hash(BoundParams calldata params) public pure returns (uint256) {
        return uint256(keccak256(abi.encode(params))) % BN254.R;
    }

    // Checks ZK proof
    function check(
        Groth16.VerifyingKey memory vk,
        bytes32 root,
        BoundParams calldata params,
        Groth16.Proof calldata proof,
        // Nullifiers
        bytes32[] calldata nulls,
        // Commitments
        bytes32[] memory commits
    ) internal view returns (bool) {
        require(vk.alpha1.x != 0, "Verifier: vk not set");

        uint256 nlen = nulls.length;
        uint256 clen = commits.length;

        // if vk is set, nlen and clen should be > 0
        require(nlen > 0, "Verifier: nullifiers len = 0");
        require(clen > 0, "Verifier: commitments len = 0");

        // inputs[0] = Merkle root
        // inputs[1] = hash(bound params)
        // inputs[...] = [nullifiers, ..., commitments, ...]
        uint256[] memory inputs = new uint256[](2 + nlen + clen);
        inputs[0] = uint256(root);
        inputs[1] = hash(params);

        for (uint256 i = 0; i < nlen; i++) {
            inputs[2 + i] = uint256(nulls[i]);
        }

        for (uint256 i = 0; i < clen; i++) {
            inputs[2 + nlen + i] = uint256(commits[i]);
        }

        return Groth16.verify(vk, proof, inputs);
    }
}
