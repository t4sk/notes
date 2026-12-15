pragma circom 2.2.3;

include "../node_modules/circomlib/circuits/eddsaposeidon.circom";
include "./merkle.circom";
include "./null.circom";

template Pool(n_inputs, n_outputs, merkle_tree_depth) {
    // 1. Compute EDDSA signed message hash
    // 2. Verify EDDSA signature (signed by spending key SPK)
    // 3. Verify nullifiers = poseidon(NK, leaf idx)
    // 4. Compute master public key MPK = poseidon(SPK, NK)
    // 5. Verify Merkle proof
    // 6. Verify output range (val out < u120)
    // 7. Verify output commitments (commitment hash = poseidon(NPK out, token, val out)
    // 8. Verify balance property (total in = total out)

    // Public inputs //
    // Merkle root
    signal input root;
    // Bound params hash
    signal input bound;
    signal input nullifiers[n_inputs];
    signal input commitments[n_outputs];

    // Private inputs //
    signal input coin;
    // Spending public key (SPK)
    signal input spk[2];
    // Signed by spending key (SK)
    // EDDSA signature (R, s) where R is a point (x,y) and s is a scalar
    signal input sig[3];
    // NPK = poseidon(MPK, random)
    signal input rands[n_inputs];
    signal input val_ins[n_inputs];
    // Merkle proof
    signal input paths[n_inputs][merkle_tree_depth];
    signal input leaf_idxs[n_inputs];
    // Nullifying key (NK)
    signal input nk;
    // Reciever note public keys (NPK)
    // unshield -> receiver 0x address
    // shielded -> NPK
    signal input npk_outs[n_outputs];
    signal input val_outs[n_outputs];

    // 1. Compute EDDSA signed message hash
    component msg_hash = Poseidon(2 + n_inputs + n_outputs);
    msg_hash.inputs[0] <== root;
    msg_hash.inputs[1] <== bound;
    for(var i = 0; i < n_inputs; i++) {
        msg_hash.inputs[2 + i] <== nullifiers[i];
    }
    for(var i = 0; i < n_outputs; i++) {
        msg_hash.inputs[2 + n_inputs + i] <== commitments[i];
    }

    // 2. Verify EDDSA signature (signed by spending key SPK)
    component eddsa = EdDSAPoseidonVerifier();
    eddsa.enabled <== 1;
    eddsa.Ax <== spk[0];
    eddsa.Ay <== spk[1];
    eddsa.R8x <== sig[0];
    eddsa.R8y <== sig[1];
    eddsa.S <== sig[2];
    eddsa.M <== msg_hash.out;

    // 3. Verify nullifiers = poseidon(NK, leaf idx)
    component null_hashes[n_inputs];
    for(var i = 0; i < n_inputs; i++) {
        // nullifier = poseidon(nk, leaf idx)
        null_hashes[i] = Null();
        null_hashes[i].nk <== nk;
        null_hashes[i].idx <== leaf_idxs[i];
        null_hashes[i].nullifier <== nullifiers[i];
    }

    // 4. Compute master public key MPK = poseidon(SPK, NK)
    component mpk = Poseidon(3);
    mpk.inputs[0] <== spk[0];
    mpk.inputs[1] <== spk[1];
    mpk.inputs[2] <== nk;

    // 5. Verify Merkle proof
    // Input commitments
    component comm_ins[n_inputs];
    component npk_ins[n_inputs];
    component merkles[n_inputs];
    var sum_in = 0;

    for(var i = 0; i < n_inputs; i++) {
        // Compute NPK = poseidon(MPK, rand)
        npk_ins[i] = Poseidon(2);
        npk_ins[i].inputs[0] <== mpk.out;
        npk_ins[i].inputs[1] <== rands[i];

        // Compute note commitment = poseidon(NPK, token, val)
        comm_ins[i] = Poseidon(3);
        comm_ins[i].inputs[0] <== npk_ins[i].out;
        comm_ins[i].inputs[1] <== coin;
        comm_ins[i].inputs[2] <== val_ins[i];

        merkles[i] = Merkle(merkle_tree_depth);
        merkles[i].leaf <== comm_ins[i].out;
        merkles[i].idx <== leaf_idxs[i];
        for(var j = 0; j < merkle_tree_depth; j++) {
            merkles[i].proof[j] <== paths[i][j];
        }
        merkles[i].root <== root;

        sum_in += val_ins[i];
    }

    component n2b[n_outputs];
    // Output commitments
    component comms_out[n_outputs];
    var sum_out = 0;
    for(var i = 0; i < n_outputs; i++){
        // 6. Verify output range (val out < u120)
        n2b[i] = Num2Bits(120);
        n2b[i].in <== val_outs[i];

        // 7. Verify output commitments (commitment hash = poseidon(NPK out, token, val out)
        comms_out[i] = Poseidon(3);
        comms_out[i].inputs[0] <== npk_outs[i];
        comms_out[i].inputs[1] <== coin;
        comms_out[i].inputs[2] <== val_outs[i];
        comms_out[i].out === commitments[i];

        sum_out += val_outs[i];
    }

    // 8. Verify balance property (total in = total out)
    sum_in === sum_out;
}

