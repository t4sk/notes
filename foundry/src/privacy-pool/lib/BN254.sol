// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.33;

// CHECK: test
// CHECK: inputs (< P, < R, valid point)
library BN254 {
    // BN254 curve prime
    // Prime over which the curve is defined: y² = x³ + 3 (mod P)
    uint256 constant P =
        21888242871839275222246405745257275088696311157297823662689037894645226208583;

    // Order of generator of G1 = (1, 2)
    // I = point at infinity = (0, 0) by convention
    // For any P, P + I = P
    // R * G1 = I
    uint256 constant R =
        21888242871839275222246405745257275088548364400416034343698204186575808495617;

    // b' = 3 / (9 + i)
    uint256 constant TWIST_B0 =
        19485874751759354771024239261021720505790618469301721065564631296452457478373; // real
    uint256 constant TWIST_B1 =
        266929791119991161246907387137283842545076965332900288569378510910307636690; // imag

    // y^2 = x^3 + 3 % P
    // x, y < P
    struct G1 {
        uint256 x;
        uint256 y;
    }

    // y^2 = x^3 + 3 / (9 + i)
    // x, y < P
    // x = [imaginary, real]
    // y = [imaginary, real]
    struct G2 {
        uint256[2] x;
        uint256[2] y;
    }

    // Complex mul % P
    function mul(uint256[2] memory u, uint256[2] memory v)
        internal
        pure
        returns (uint256[2] memory w)
    {
        // (a + bi)(c + di) = (ac - bd) + (ad + bc)i
        uint256 ac = mulmod(u[0], v[0], P);
        uint256 bd = mulmod(u[1], v[1], P);
        uint256 ad = mulmod(u[0], v[1], P);
        uint256 bc = mulmod(u[1], v[0], P);
        w[0] = addmod(ac, P - bd, P);
        w[1] = addmod(ad, bc, P);
    }

    // Check valid G1 point y^2 = x^3 + 3 % P
    function check(G1 memory a) internal pure returns (bool) {
        if (a.x >= P || a.y >= P) {
            return false;
        }
        // mulmod = 512 bit mul and mod
        uint256 l = mulmod(a.y, a.y, P);
        uint256 r = mulmod(a.x, a.x, P);
        r = mulmod(r, a.x, P);
        r = addmod(r, 3, P);
        return l == r;
    }

    // Check valid G2 point y^2 = x^3 + 3 / (9 + i)
    function check(G2 memory a) internal pure returns (bool) {
        if (a.x[0] >= P || a.x[1] >= P || a.y[0] >= P || a.y[1] >= P) {
            return false;
        }

        // l = y^2
        uint256[2] memory l = mul(a.y, a.y);

        // r = x^3 + b'
        // b' = 3 / (9 + i)
        uint256[2] memory r = mul(a.x, a.x);
        r = mul(r, a.x);
        r[0] = addmod(r[0], TWIST_B0, P);
        r[1] = addmod(r[1], TWIST_B1, P);

        return l[0] == r[0] && l[1] == r[1];
    }

    function neg(G1 memory a) internal pure returns (G1 memory) {
        if (a.x == 0 && a.y == 0) {
            return G1(0, 0);
        }

        require(check(a), "BN254: invalid negation");

        // - (x, y) = (x, p - y)
        return G1(a.x, P - (a.y % P));
    }

    // [a] + [b]
    function add(G1 memory a, G1 memory b) internal view returns (G1 memory c) {
        // CHECK: P + I = P
        // Call fails if x or y >= P
        // Call fails if point is not on the curve
        // y^2 = (x^3 + 3) % P

        uint256[4] memory input;
        input[0] = a.x;
        input[1] = a.y;
        input[2] = b.x;
        input[3] = b.y;

        bool ok;
        assembly {
            ok := staticcall(
                gas(),
                // EC add
                6,
                input,
                // input length = 128 bytes
                0x80,
                c,
                // output length = 64 bytes
                0x40
            )
        }
        require(ok, "BN254: EC add failed");
    }

    // s * [a]
    function mul(G1 memory a, uint256 s) internal view returns (G1 memory b) {
        // CHECK: Call fails if x or y >= P
        // CHECK: Call fails if point is not on the curve
        uint256[3] memory input;
        input[0] = a.x;
        input[1] = a.y;
        input[2] = s;

        bool ok;
        assembly {
            ok := staticcall(
                gas(),
                // EC scalar mul
                7,
                input,
                // input length = 128 bytes
                0x80,
                b,
                // output length = 64 bytes
                0x40
            )
        }
        require(ok, "BN254: EC mul failed");
    }

    function pair(
        G1 memory a1,
        G2 memory a2,
        G1 memory b1,
        G2 memory b2,
        G1 memory c1,
        G2 memory c2,
        G1 memory d1,
        G2 memory d2
    ) internal view returns (bool) {
        // CHECK: Call fails if x or y >= P
        // CHECK: Call fails if point is not on the curve

        // 6 uint256 per (G1, G2) pair * 4 pairs = 24 uint256
        uint256[24] memory input = [
            // A
            a1.x,
            a1.y,
            a2.x[0],
            a2.x[1],
            a2.y[0],
            a2.y[1],
            // B
            b1.x,
            b1.y,
            b2.x[0],
            b2.x[1],
            b2.y[0],
            b2.y[1],
            // C
            c1.x,
            c1.y,
            c2.x[0],
            c2.x[1],
            c2.y[0],
            c2.y[1],
            // D
            d1.x,
            d1.y,
            d2.x[0],
            d2.x[1],
            d2.y[0],
            d2.y[1]
        ];

        // Fixed size array, no length stored
        uint256[1] memory out;
        bool ok;

        assembly {
            ok := staticcall(
                sub(gas(), 2000),
                // EC pairing address
                8,
                input,
                // Calldata size in bytes (24 * 32)
                768,
                // Writes 32 bytes to 0th element in out
                out,
                0x20
            )
        }

        require(ok, "BN254: EC pairing failed");

        // Returns 1 if e(p1[0], p2[0]) *  .... * e(p1[n], p2[n]) = 1
        //         0 otherwise
        // e(A1, A2) * e(B1, B2) * e(C1, C2) * e(D1, D2) = 1
        return out[0] != 0;
    }
}
