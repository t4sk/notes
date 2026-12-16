pragma circom 2.2.3;

include "../node_modules/circomlib/circuits/poseidon.circom";

// Nullifier check
template NullifierCheck() {
    signal input nullifier;
    // Nullifier key
    signal input nk;
    // Leaf index
    signal input idx;

    component hasher = Poseidon(2);
    hasher.inputs[0] <== nk;
    hasher.inputs[1] <== idx;

    nullifier === hasher.out;
}
