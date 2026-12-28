// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.33;

error Uint32Overflow(uint256 x);

// TODO: use 1e18 or 1e27
uint256 constant W = 1e18;

function u32(uint256 x) pure returns (uint32 z) {
    require(x <= type(uint32).max, Uint32Overflow(x));
    z = uint32(x);
}

