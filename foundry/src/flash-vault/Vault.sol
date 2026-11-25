// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.33;

import {IERC20} from "../lib/IERC20.sol";
import {SafeTransfer} from "../lib/SafeTransfer.sol";
import {IFlash} from "./IFlash.sol";

function u64(uint256 x) pure returns (uint64 z) {
    require(x <= type(uint64).max, "x > max uint64");
    z = uint64(x);
}

// TODO: events
// TODO: errors
contract Vault {
    using SafeTransfer for IERC20;

    // Yield lock
    struct Jar {
        uint256 amt;
        uint64 updated_at;
        uint64 expires_at;
    }

    uint256 private constant FEE = 0.001 * 1e5;
    uint256 private constant BASE = 1e5;
    uint256 private constant YIELD_LOCK_DURATION = 10 days;
    // Virtual shares offset (1 token = 10**offset shares)
    uint256 private constant OFFSET = 6;

    IERC20 public immutable token;
    // user => shares
    mapping(address => uint256) public shares;
    // Total shares
    uint256 public pie;
    // Yield lock
    Jar public jar;
    // Token amount that can be withdrawn
    uint256 public pot;

    bool private transient locked;

    modifier guard() {
        require(!locked, "locked");
        locked = true;
        _;
        locked = false;
    }

    constructor(address _token) {
        token = IERC20(_token);
    }

    function bal() private view returns (uint256) {
        (bool ok, bytes memory res) = address(token)
            .staticcall(abi.encodeCall(IERC20.balanceOf, address(this)));
        require(ok && res.length >= 32, "balance query failed");
        return abi.decode(res, (uint256));
    }

    function unlocked() public view returns (uint256) {
        Jar memory j = jar;
        if (j.amt == 0) {
            return 0;
        }
        if (block.timestamp >= j.expires_at) {
            return j.amt;
        }
        return j.amt * (block.timestamp - j.updated_at)
            / (j.expires_at - j.updated_at);
    }

    function sync() private {
        uint256 free = unlocked();
        if (free > 0) {
            jar.amt -= free;
            pot += free;
        }

        uint256 b = bal();
        if (b > pot + jar.amt) {
            uint256 gain = b - (pot + jar.amt);
            jar.amt += gain;
            jar.expires_at = u64(block.timestamp + YIELD_LOCK_DURATION);
        } else if (b < pot + jar.amt) {
            uint256 loss = pot + jar.amt - b;
            if (loss <= jar.amt) {
                jar.amt -= loss;
            } else {
                // pot -= loss - jar.amt
                // b + loss = pot + jar.amt
                pot = b;
                jar.amt = 0;
            }
        }
        jar.updated_at = u64(block.timestamp);
    }

    function deposit(uint256 amt) external guard returns (uint256 s) {
        sync();
        // TODO: use bal + full profit?
        s = amt * (pie + 10 ** OFFSET) / (pot + jar.amt + 1);
        pie += s;
        shares[msg.sender] += s;
        pot += amt;
        token.safeTransferFrom(msg.sender, address(this), amt);
    }

    function withdraw(uint256 s) external guard returns (uint256 amt) {
        sync();
        amt = s * (pot + 1) / (pie + 10 ** OFFSET);
        pie -= s;
        shares[msg.sender] -= s;
        pot -= amt;
        token.safeTransfer(msg.sender, amt);
    }

    function flash(uint256 amt) external guard {
        require(amt > 0, "amt = 0");

        sync();

        uint256 fee = amt * FEE / BASE;
        uint256 bal_before = bal();

        token.safeTransfer(msg.sender, amt);
        IFlash(msg.sender).flash(amt, fee);

        uint256 bal_after = bal();
        require(bal_after >= bal_before + fee, "bal after");

        jar.amt += bal_after - bal_before;
        jar.expires_at = u64(block.timestamp + YIELD_LOCK_DURATION);
    }
}
