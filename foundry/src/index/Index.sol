// SPDX-License-Identifier: MIT
pragma solidity 0.8.33;

import {IERC20} from "../lib/IERC20.sol";
import {SafeTransfer} from "../lib/SafeTransfer.sol";

error Uint32Overflow(uint256 x);

function u32(uint256 x) pure returns (uint32 z) {
    require(x <= type(uint32).max, Uint32Overflow(x));
    z = uint32(x);
}

contract Index {
    using SafeTransfer for IERC20;

    event Sync(uint256 gain, uint256 loss);

    error Locked();
    error BalanceQueryFailed();
    error NonZeroShares(uint256 shares);
    error ZeroClaimed();

    uint256 private constant YIELD_LOCK_DURATION = 10 days;

    // no fee on transfer
    // non-rebase
    IERC20 public immutable gem;

    // Total staked
    uint256 public pie;
    // User => amount staked
    mapping(address => uint256) public shares;

    // coin => total token claimed
    mapping(address => uint256) public out;
    // coin => user => total claimed
    mapping(address => mapping(address => uint256)) public claimed;

    // Yield lock
    struct Jar {
        uint256 amt;
        uint32 updated_at;
        uint32 expires_at;
    }

    // coin => Jar
    mapping(address => Jar) public jars;
    // coin => total amount of coin that can be withdrawn
    mapping(address => uint256) public pots;

    bool private transient locked;

    modifier lock() {
        require(!locked, Locked());
        locked = true;
        _;
        locked = false;
    }

    constructor(address g) {
        gem = IERC20(g);
    }

    function stake(uint256 amt) external lock {
        pie += amt;
        shares[msg.sender] += amt;
        gem.safeTransferFrom(msg.sender, address(this), amt);
    }

    function unstake(uint256 amt) external lock {
        pie -= amt;
        shares[msg.sender] -= amt;
        gem.safeTransfer(msg.sender, amt);
    }

    function bal(address coin) private view returns (uint256) {
        (bool ok, bytes memory res) =
            coin.staticcall(abi.encodeCall(IERC20.balanceOf, address(this)));
        require(ok && res.length >= 32, BalanceQueryFailed());

        uint256 b = abi.decode(res, (uint256));

        return coin == address(gem) ? b - pie : b;
    }

    function unlocked(address coin) public view returns (uint256) {
        Jar memory j = jars[coin];
        if (j.amt == 0) {
            return 0;
        }
        if (block.timestamp >= j.expires_at) {
            return j.amt;
        }
        return j.amt * (block.timestamp - j.updated_at)
            / (j.expires_at - j.updated_at);
    }

    function sync(address coin) public {
        uint256 free = unlocked(coin);

        Jar storage jar = jars[coin];
        if (free > 0) {
            jar.amt -= free;
            pots[coin] += free;
        }

        uint256 b = bal(coin);
        if (b > pots[coin] + jar.amt) {
            uint256 gain = b - (pots[coin] + jar.amt);
            jar.amt += gain;
            jar.expires_at = u32(block.timestamp + YIELD_LOCK_DURATION);
            emit Sync(gain, 0);
        } else if (b < pots[coin] + jar.amt) {
            uint256 loss = pots[coin] + jar.amt - b;
            if (loss <= jar.amt) {
                jar.amt -= loss;
            } else {
                jar.amt = 0;
                pots[coin] = b;
            }
            emit Sync(0, loss);
        }

        jar.updated_at = u32(block.timestamp);
    }

    function claim(address coin) external lock returns (uint256 rem) {
        sync(coin);

        if (pie == 0) {
            return 0;
        }

        uint256 tot = pots[coin] + out[coin];
        uint256 max = shares[msg.sender] * tot / pie;
        rem = max - claimed[coin][msg.sender];

        if (rem > 0) {
            pots[coin] -= rem;
            out[coin] += rem;
            claimed[coin][msg.sender] += rem;
            IERC20(coin).safeTransfer(msg.sender, rem);
        }
    }

    function clean(address coin) external {
        require(shares[msg.sender] == 0, NonZeroShares(shares[msg.sender]));
        require(claimed[coin][msg.sender] > 0, ZeroClaimed());
        claimed[coin][msg.sender] = 0;
    }
}
