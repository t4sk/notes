// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.33;

interface IFlash {
    function flash(uint256 amt, uint256 fee) external;
}

