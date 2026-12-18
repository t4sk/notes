# Keys

```
mnemoic -> SK = spending private key (BabyJubJub)
           SPK = spending public key
           VK = viewing private key (Ed25519)
           VPK = viewing public key

NK = nullifying key = poseidon(VK)

MPK = master public key = poseidon(SPK, NK)

NPK = note public key = poseidon(MPK, rand)

commitment = poseidon(NPK, token, val)

nullifier = poseidon(NK, leaf idx)

0zk address = bech32(version | MPK | network id | VPK)
bech32(data) = 0zk1 | data | checksum(data)

                                                                                rand picked by sender                      token, val
                                                                                         |                                      |
mnemoic +-> SK                                                                           v                                      v
        |-> SPK --------------------+-> MPK = poseidon(SPK, NK) -> NPK = poseidon(MPK, rand) -> commitment = poseidon(NPK, token, val)
        |                           |    |                                                                                      |
        |                           |    |                                                                                      v
        |-> VK -> NK = poseidon(VK) +---------------------------------------------------------> nullifier = poseidon(NK, leaf idx where commitment is inserted)
        |                                |
        +-> VPK -------------------------+---------------------> 0zk addr = bech32(version | MPK | network id | VPK)

SK = used for spend and receive
VK = used for decrypting notes and nullifier
```

# Note encryption and decryption

ECDH shared secret derivation

```
[R] = receiver public viewing key
[S] = sender public viewing key

b = blinding random scalar
  -> 1 (for shield)
  -> sha512(note.random ^ sender random) (for transact)

y = shared encryption key's seed
  = b * S * R * G
  = S * [bR] (sender)
  = [bS] * R (receiver)

k = shared symmetric encryption key
  = sha256(y)

c = symmetric encrypted ciphertext
  = sym_enc(text, k)
```

## Shield

### Sender

0. Extract `MPK` and `VPK = [R]` of receiver from `0zk` addr
1. Pick random `r` (`r = note.random`)
2. Compute `NPK = poseidon(MPK, r)`
3. Calculate shared key `k = sha256(S * [R])`
4. Encrypt random `c_r = enc_aes_gcm(r, k)`
5. Encrypt receiver pub key `c_R = enc_aes_ctr([R], S)` <- CHECK: wat dis for?
6. Send `[S]`, `c_r`, `c_R`, `NPK` and commitment
    - `NPK` hides receiver
    - `c_r` can only be decoded by `[R]`

### Receiver

0. Scrapes `[S]`, `c_r`, `c_R`, `NPK` and commitment from every tx
1. Calculate shared key `k = sha256(R * [S])`
2. Try decrypt `c_r` and `c_R`
    ```
    r = decrypt_aes_gcm(c_r, k)
    [R] = decrypt_aex_ctr(c_R, S) <- CHECK: leaks ZK? assumes S = R
    NPK' = poseidon(receiver's MPK, r)
   ```
3. Check `NPK` = `NPK'`

## Transact (V2)

### Sender

0. Extract `MPK` and `VPK` of receiver from `0zk` addr
1. Generate note random `r` and sender random `r_s`
2. Compute `NPK = poseidon(MPK, r)`
3. Calculate shared key `k`
   ```
   b = sha512(r ^ s_r)
   k = sha256(b * [R] * S)
   ```
4. Encrypt `c`
   ```
   text = [
      encoded MPK = receiver MPK ^ sender MPK,
      token hash,
      note random,
      value,
      encoded memo
   ]
   c = enc_aes_gcm(text, k)
   ```

If `s_r = undefined`, encoded MPK = receiver MPK

Encoded MPK used to identify sender

5. Sends `[bS]`, `[bR]`, `c` and commitment hash

### Receiver

0. Scrapes `[bS]`, `[bR]`, `c` and commitment hash from every tx
1. Calculate shared key `k = sha256(R * [bS])`
2. Try decrypt `c`
   ```
   encoded MPK, note random, token value, ... = decrypt_aes_gcm(c, k)
   NPK' = poseidon(receiver's MPK, note random)
   ```
3. Check `NPK` = `NPK'`
4. Check commitment hash with `hash(NPK, token, value)`
