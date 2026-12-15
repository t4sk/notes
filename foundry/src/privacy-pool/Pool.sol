// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.33;

import {IERC20} from "./lib/IERC20.sol";
import {SafeTransfer} from "./lib/SafeTransfer.sol";
import {Auth} from "./lib/Auth.sol";
import {BN254} from "./lib/BN254.sol";
import {Groth16} from "./lib/Groth16.sol";
import {Verifier} from "./lib/Verifier.sol";
import {MerkleTree} from "./lib/MerkleTree.sol";
import {PoseidonT4} from "./lib/Poseidon.sol";
import "./lib/Types.sol";

// TODO: circom
// TODO: deploy to testnet
contract Pool is Auth, MerkleTree {
    using SafeTransfer for IERC20;

    event Set(
        // Num nullifiers
        uint256 n,
        // Num output commitments
        uint256 m,
        Groth16.VerifyingKey vk
    );
    // TODO: add / remove data
    event Shield(
        // Tree number
        uint256 tree,
        // Leaf index
        uint256 leaf,
        Note[] notes,
        ShieldCiphertext[] ciphertexts
    );
    event Nullify(uint256 tree, bytes32[] nullifier);
    event Transfer(
        // Tree number
        uint256 tree,
        // Leaf index
        uint256 leaf,
        bytes32[] commitments,
        CommitmentCiphertext[] ciphertexts
    );

    // 1e5 = 100%, 100 = 1%
    uint256 private constant FEE = 25;
    address public immutable treasury;
    // Num nullifiers => num commitments (includes unshield commitment hash) => VerifyingKey
    mapping(uint256 => mapping(uint256 => Groth16.VerifyingKey)) public vks;
    // Commitment nullifiers
    // Tree number => nullifier => spent
    mapping(uint256 => mapping(bytes32 => bool)) public nullifiers;

    bool private transient locked;

    modifier lock() {
        require(!locked, "Pool: locked");
        locked = true;
        _;
        locked = false;
    }

    constructor(address _treasury) {
        treasury = _treasury;
    }

    function set(uint256 n, uint256 m, Groth16.VerifyingKey calldata vk)
        external
        auth
    {
        require(n > 0, "Pool: n = 0");
        require(m > 0, "Pool: m = 0");
        // Skips checks for
        // - valid verifying keys
        // - existing keys at (n, m)
        vks[n][m] = vk;
        emit Set(n, m, vk);
    }

    function shield(ShieldRequest[] calldata reqs) external lock {
        bytes32[] memory commitments = new bytes32[](reqs.length);
        Note[] memory notes = new Note[](reqs.length);
        ShieldCiphertext[] memory ciphertexts =
            new ShieldCiphertext[](reqs.length);

        for (uint256 i = 0; i < reqs.length; i++) {
            require(reqs[i].note.amt > 0, "Pool: amt = 0");
            require(uint256(reqs[i].note.npk) < BN254.R, "Pool: NPK >= BN254.R");

            IERC20(reqs[i].note.coin)
                .safeTransferFrom(
                    msg.sender, address(this), uint256(reqs[i].note.amt)
                );

            uint256 fee = uint256(reqs[i].note.amt) * FEE / 1e5;
            uint256 amt = uint256(reqs[i].note.amt) - fee;

            if (fee > 0) {
                IERC20(reqs[i].note.coin).safeTransfer(treasury, fee);
            }

            commitments[i] = PoseidonT4.poseidon(
                [
                    reqs[i].note.npk,
                    bytes32(uint256(uint160(reqs[i].note.coin))),
                    bytes32(amt)
                ]
            );

            notes[i] = reqs[i].note;
            // amt = note.amt - fee
            notes[i].amt = uint120(amt);

            ciphertexts[i] = reqs[i].ciphertext;
        }

        (uint256 tree, uint256 leaf) = MerkleTree.get_idx(commitments.length);

        emit Shield(tree, leaf, notes, ciphertexts);

        MerkleTree.insert(commitments);
    }

    function nullify(
        bytes32 root,
        BoundParams calldata params,
        Groth16.Proof calldata proof,
        // Nullifiers
        bytes32[] calldata nulls,
        // Commitments
        bytes32[] memory commits
    ) private {
        require(
            params.chain == block.chainid,
            "Pool: bound params chain id != block chain id"
        );

        require(hist[params.tree][root], "Pool: Merkle root doesn't exist");

        for (uint256 i = 0; i < nulls.length; i++) {
            require(!nullifiers[params.tree][nulls[i]], "Pool: nullifier spent");
            nullifiers[params.tree][nulls[i]] = true;
        }

        emit Nullify(params.tree, nulls);

        bool ok = Verifier.check(
            vks[nulls.length][commits.length],
            root,
            params,
            proof,
            nulls,
            commits
        );
        require(ok, "Pool: invalid proof");
    }

    function unshield(UnshieldRequest[] calldata reqs) external lock {
        for (uint256 i = 0; i < reqs.length; i++) {
            require(reqs[i].amt > 0, "Pool: amt = 0");
            // Cannot have encrypted message (only used for transfer)
            require(
                reqs[i].params.ciphertexts.length == 0,
                "Pool: ciphertexts len > 0"
            );

            bytes32[] memory commitments = new bytes32[](1);
            commitments[1] = PoseidonT4.poseidon(
                [
                    bytes32(uint256(uint160(reqs[i].dst))),
                    bytes32(uint256(uint160(reqs[i].coin))),
                    bytes32(uint256(reqs[i].amt))
                ]
            );

            nullify(
                reqs[i].root,
                reqs[i].params,
                reqs[i].proof,
                reqs[i].nullifiers,
                commitments
            );

            uint256 fee = uint256(reqs[i].amt) * FEE / 1e5;
            uint256 amt = uint256(reqs[i].amt) - fee;

            IERC20(reqs[i].coin).safeTransfer(reqs[i].dst, amt);

            if (fee > 0) {
                IERC20(reqs[i].coin).safeTransfer(treasury, fee);
            }
        }
    }

    function transfer(TransferRequest[] calldata reqs) external lock {
        // Commitment count
        uint256 m = 0;
        for (uint256 i = 0; i < reqs.length; i++) {
            require(
                reqs[i].commitments.length == reqs[i].params.ciphertexts.length,
                "Pool: commitments len != ciphertexts len"
            );
            m += reqs[i].commitments.length;
        }

        bytes32[] memory commitments = new bytes32[](m);
        CommitmentCiphertext[] memory ciphertexts =
            new CommitmentCiphertext[](m);

        // Index to insert for commitments and ciphertexts
        uint256 c = 0;
        for (uint256 i = 0; i < reqs.length; i++) {
            for (uint256 j = 0; j < reqs[i].commitments.length; j++) {
                commitments[c] = reqs[i].commitments[j];
                ciphertexts[c] = reqs[i].params.ciphertexts[j];
                c += 1;
            }

            nullify(
                reqs[i].root,
                reqs[i].params,
                reqs[i].proof,
                reqs[i].nullifiers,
                reqs[i].commitments
            );
        }

        (uint256 tree, uint256 leaf) = MerkleTree.get_idx(commitments.length);

        emit Transfer(tree, leaf, commitments, ciphertexts);

        MerkleTree.insert(commitments);
    }
}
