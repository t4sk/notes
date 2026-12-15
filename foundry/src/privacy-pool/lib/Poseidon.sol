// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.33;

// Linked to external Circom lib during deployment
// 1. Export Circom circuit as Solidity lib
// 2. Deploy Solidity lib
// 3. Link Solidity lib with contract that depends on it
// 4. Deploy the main contract

// Link = replace library call with library address
// Calls made to ext lib by delegatecall

library PoseidonT3 {
    // Returns hash < scalar field size R
    function poseidon(bytes32[2] memory input) public pure returns (bytes32) {}
}

library PoseidonT4 {
    // Returns hash < scalar field size R
    function poseidon(bytes32[3] memory input) public pure returns (bytes32) {}
}
