// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.33;

import {BN254} from "./BN254.sol";

// CHECK: test
// CHECK: inputs (< P, < R, valid point)
library Groth16 {
    // a = witness vector
    // [X] = sum(a[i] * ic[i])
    // [A][B] = [alpha][beta] + [X][gamma] + [C][delta]
    struct Proof {
        BN254.G1 a;
        BN254.G2 b;
        BN254.G1 c;
    }

    struct VerifyingKey {
        BN254.G1 alpha1;
        BN254.G2 beta2;
        BN254.G2 gamma2;
        BN254.G2 delta2;
        // input commitments =  public psi
        // ic[i] = [(β·uᵢ(τ) + α·vᵢ(τ) + wᵢ(τ)) / γ]₁
        BN254.G1[] ic;
    }

    function verify(
        VerifyingKey memory vk,
        Proof memory p,
        // n = len nullifiers
        // m = len commitments
        // inputs length = 2 + n + m
        // inputs[0] = Merkle root
        // inputs[1] = keccak256 hash(bound params) % BN254.R
        // inputs[...] = [nullifiers, ..., commitments, ...]
        uint256[] memory inputs
    ) internal view returns (bool) {
        // a = witness vector
        // Build [X] = sum(a[i] * ic[i])
        BN254.G1 memory x = BN254.G1(0, 0);

        // X += a[0] * psi[0] / gamma (a[0] = 1)
        x = BN254.add(x, vk.ic[0]);

        // inputs[i] = a[i + 1]
        for (uint256 i; i < inputs.length; i++) {
            require(inputs[i] < BN254.R, "Groth16: input > BN254.R");
            // X += a[i + 1] * psi[i + 1] / gamma
            x = BN254.add(x, BN254.mul(vk.ic[i + 1], inputs[i]));
        }

        // Check [A][B] = [alpha][beta] + [X][gamma] + [C][delta]
        // [-A][B] * [alpha][beta] * [X][gamma] * [C][delta] = 1
        return BN254.pair(
            // -A
            BN254.neg(p.a),
            p.b,
            // B
            vk.alpha1,
            vk.beta2,
            // C
            x,
            vk.gamma2,
            // D
            p.c,
            vk.delta2
        );
    }
}
