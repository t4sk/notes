// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.33;

import {IERC20} from "../lib/IERC20.sol";
import {SafeTransfer} from "../lib/SafeTransfer.sol";

error Uint64Overflow(uint256 x);

function u32(uint256 x) pure returns (uint32 z) {
    require(x <= type(uint32).max, Uint64Overflow(x));
    z = uint32(x);
}

interface IFlash {
    function flash(uint256 amt, uint256 fee) external;
}

contract FlashVault {
    using SafeTransfer for IERC20;

    event Deposit(address indexed user, uint256 amt, uint256 shares);
    event Withdraw(address indexed user, uint256 shares, uint256 amt);
    event Flash(address indexed user, uint256 amt, uint256 fee);
    event Sync(uint256 gain, uint256 loss);

    error Locked();
    error BalanceQueryFailed();
    error ZeroAmount();
    error MinShares(uint256 shares, uint256 min);
    error MinAmt(uint256 amt, uint256 min);
    error InsufficientFlashRepayment(uint256 bal_after, uint256 required);

    // Yield lock
    struct Jar {
        uint256 amt;
        uint32 updated_at;
        uint32 expires_at;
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

    modifier lock() {
        require(!locked, Locked());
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
        require(ok && res.length >= 32, BalanceQueryFailed());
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
            jar.expires_at = u32(block.timestamp + YIELD_LOCK_DURATION);
            emit Sync(gain, 0);
        } else if (b < pot + jar.amt) {
            uint256 loss = pot + jar.amt - b;
            if (loss <= jar.amt) {
                jar.amt -= loss;
            } else {
                jar.amt = 0;
                pot = b;
            }
            emit Sync(0, loss);
        }
        jar.updated_at = u32(block.timestamp);
    }

    function deposit(uint256 amt, uint256 min)
        external
        lock
        returns (uint256 s)
    {
        sync();
        // Minted with full pool value (pot + jar.amt)
        s = amt * (pie + 10 ** OFFSET) / (pot + jar.amt + 1);
        require(s >= min, MinShares(s, min));
        pie += s;
        shares[msg.sender] += s;
        pot += amt;
        token.safeTransferFrom(msg.sender, address(this), amt);
        emit Deposit(msg.sender, amt, s);
    }

    function withdraw(uint256 s, uint256 min)
        external
        lock
        returns (uint256 amt)
    {
        sync();
        // Minted with current pool value (pot)
        amt = s * (pot + 1) / (pie + 10 ** OFFSET);
        require(amt >= min, MinAmt(amt, min));
        pie -= s;
        shares[msg.sender] -= s;
        pot -= amt;
        token.safeTransfer(msg.sender, amt);
        emit Withdraw(msg.sender, s, amt);
    }

    function flash(uint256 amt) external lock {
        require(amt > 0, ZeroAmount());

        sync();

        uint256 fee = amt * FEE / BASE;
        uint256 bal_before = bal();

        token.safeTransfer(msg.sender, amt);
        IFlash(msg.sender).flash(amt, fee);

        uint256 bal_after = bal();
        require(
            bal_after >= bal_before + fee,
            InsufficientFlashRepayment(bal_after, bal_before + fee)
        );

        jar.amt += bal_after - bal_before;
        jar.expires_at = u32(block.timestamp + YIELD_LOCK_DURATION);

        emit Flash(msg.sender, amt, fee);
    }
}
