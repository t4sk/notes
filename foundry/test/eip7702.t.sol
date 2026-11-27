// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.33;

import {Test, console} from "forge-std/Test.sol";

contract Verifier {
    uint256 public nonce;

    function check(bytes32 data, uint8 v, bytes32 r, bytes32 s) external {
        console.log("msg.sender:", msg.sender);

        bytes32 msg_hash = keccak256(abi.encode(data, nonce));

        address signer = ecrecover(msg_hash, v, r, s);
        require(signer == address(this), "bad sig");

        nonce += 1;
    }
}

contract Counter {
    uint256 public count;

    function inc() public {
        count += 1;
    }
}

// EIP-7702 lets EOA execute smart contract code, while keeping the same address
contract Eip7702Test is Test {
    uint256 constant ALICE_PK = 0xaaaa;
    address alice = vm.addr(ALICE_PK);

    address constant relayer = address(0xbbbb);

    Verifier verifier;
    Counter counter;

    function setUp() public {
        verifier = new Verifier();
        counter = new Counter();
    }

    function test_sig() public {
        bytes32 data = bytes32(uint256(123));
        (uint8 v, bytes32 r, bytes32 s) =
            vm.sign(ALICE_PK, keccak256(abi.encode(data, verifier.nonce())));

        // EIP7702 Alice signs to authorize code at Verifier to be executed using Alice's storage and balance
        // Hands over the authorization signature to relayer
        // Signature is valid for one time use (Signed with Alice's account nonce)
        vm.signAndAttachDelegation(address(verifier), ALICE_PK);

        // Anyone can submit it: msg.sender is the relayer
        vm.prank(relayer);
        Verifier(alice).check(data, v, r, s);

        assertEq(Verifier(alice).nonce(), 1);

        // Counter - storage collision at slot 0
        vm.signAndAttachDelegation(address(counter), ALICE_PK);

        vm.prank(relayer);
        Counter(alice).inc();

        // 1 + 1 = 2
        // +1 from Verifier.check
        // +1 from Counter.inc
        assertEq(Counter(alice).count(), 2);
    }
}
