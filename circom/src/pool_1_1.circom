pragma circom 2.2.3;

include "./pool.circom";

component main{public [root, bound, nullifiers, commitments]} = Pool(1, 1, 16);
