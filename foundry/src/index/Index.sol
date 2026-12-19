// SPDX-License-Identifier: MIT
pragma solidity 0.8.33;

import {IERC20} from "../lib/IERC20.sol";
import {SafeTransfer} from "../lib/SafeTransfer.sol";

error Uint32Overflow(uint256 x);

uint256 constant W = 1e18;

function u32(uint256 x) pure returns (uint32 z) {
    require(x <= type(uint32).max, Uint32Overflow(x));
    z = uint32(x);
}

// TODO: enumerable set library

// TODO: multi delegate call
contract Index {
    using SafeTransfer for IERC20;

    error Locked();
    error BalanceQueryFailed(address coin);

    // no fee on transfer
    // non-rebase
    IERC20 public immutable gem;

    // Total staked
    uint256 public tot;
    // User => amount staked
    mapping(address => uint256) public bals;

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
        tot += amt;
        bals[msg.sender] += amt;
    }

    function unstake(uint256 amt) external lock {
        // require - for all coin in set, z[coin] = zs[coin][usr]
        tot -= amt;
        bals[msg.sender] -= amt;
    }

    // coin => total staked
    mapping(address => uint256) public pie;
    // coin => user => staked amount
    mapping(address => mapping(address => uint256)) public shares;

    // coin => accumulator
    mapping(address => uint256) public z;
    // coin => user => user accumulator
    mapping(address => mapping(address => uint256)) public zs;
    // coin => user => rewards
    mapping(address => mapping(address => uint256)) public rewards;

    function bal(address coin) private view returns (uint256) {
        (bool ok, bytes memory res) =
            coin.staticcall(abi.encodeCall(IERC20.balanceOf, address(this)));
        require(ok && res.length >= 32, BalanceQueryFailed(coin));
        return abi.decode(res, (uint256));
    }

    // stake
    // - sync all coins
    // - update stakes
    // - sync all shares

    // unstake
    // - sync all coins
    // - update stakes
    // - sync all shares

    // TODO: coin = gem
    function sync(address coin, address usr) public {
        // TODO: gain - linear lock
        uint256 gain;
        // TODO: pie = 0
        z[coin] += gain * W / pie[coin];

        uint256 r = (z[coin] - zs[coin][usr]) * shares[coin][usr] / W;
        rewards[coin][usr] += r;
        zs[coin][usr] = z[coin];

        pie[coin] -= shares[coin][usr];
        shares[coin][usr] = bals[usr];
        pie[coin] += shares[coin][usr];
    }

    function join(address coin) external {
        sync(coin, msg.sender);
        // add coin to set
    }

    function exit(address coin) external {
        sync(coin, msg.sender);
        // remove coin from set
    }

    function claim(address coin) external {}
}
