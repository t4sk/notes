// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.33;

import {Groth16} from "./Groth16.sol";

// TODO: markdown notes on keys

// Commitment preimage
struct Note {
    bytes32 npk;
    address coin;
    // CHECK: why uint120?
    uint120 amt;
}

struct ShieldCiphertext {
    // Ciphertext //
    // CHECK: receiver VPK needed?
    //      16      16     16        16         32 bytes
    // IV shared | tag | random | IV sender | receiver VPK
    //                                            [R]
    bytes32[3] bundle;
    // Sender's public viewing public key
    // [S]
    bytes32 key;
}

struct CommitmentCiphertext {
    // TODO: why all this?
    // Ciphertext //
    // 16    16       32         16       16       32 bytes
    // IV | tag | encoded MPK | random | amount | token
    // encoded MPK = sender MPK XOR receiver MPK
    // 16 bytes = 128 bits for random and amount
    // IV = initialization vector
    bytes32[4] ciphertext;

    // Blinding scalar
    // shared random = note.random (symmetric encrypted for receiver)
    // b = blinding scalar = sha512(shared random and sender random)

    // Shared key
    // [S] = sender viewing pub key
    // [R] = receiver viewing pub key
    // y = shared symmetric key = sha256(b * S * R * G)
    //                          = sha256(S * b * [R]) (sender)
    //                          = sha256(R * [bS]) (receiver)
    // [bS]
    bytes32 sender;
    // [bR]
    bytes32 receiver;
}

struct ShieldRequest {
    Note note;
    ShieldCiphertext ciphertext;
}

// Extra parameters that are hashed, signed and checked in ZK circuit
struct BoundParams {
    // Chain id
    uint256 chain;
    // Tree number
    uint256 tree;
    // Encrypted messages used for transfers
    CommitmentCiphertext[] ciphertexts;
}

struct UnshieldRequest {
    Groth16.Proof proof;
    // Merkle root
    bytes32 root;
    bytes32[] nullifiers;
    // Unshield destination
    address dst;
    address coin;
    // CHECK: why uint120?
    uint120 amt;
    BoundParams params;
}

// Request to spend and nullify N notes and create M commitments
// All N notes must be in the same Merkle tree
struct TransferRequest {
    Groth16.Proof proof;
    // Merkle root
    bytes32 root;
    bytes32[] nullifiers;
    // Commitment hashes
    bytes32[] commitments;
    BoundParams params;
}

