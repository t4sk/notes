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

library AddressSet {
    struct Set {
        address[] list;
        // value => index + 1 in list
        mapping(address => uint256) idx;
    }

    function has(Set storage s, address x) internal view returns (bool) {
        return s.idx[x] != 0;
    }

    function length(Set storage s) internal view returns (uint256) {
        return s.list.length;
    }

    function at(Set storage s, uint256 i) internal view returns (address) {
        return s.list[i];
    }

    function values(Set storage s) internal view returns (address[] memory) {
        return s.list;
    }

    function add(Set storage s, address x) internal returns (bool) {
        if (s.idx[x] != 0) return false;
        s.list.push(x);
        s.idx[x] = s.list.length;
        return true;
    }

    function remove(Set storage s, address x) internal returns (bool) {
        uint256 i = s.idx[x];
        if (i == 0) return false;
        address last = s.list[s.list.length - 1];
        s.list[i - 1] = last;
        s.idx[last] = i;
        s.list.pop();
        delete s.idx[x];
        return true;
    }
}

contract Index {
    using SafeTransfer for IERC20;
    using AddressSet for AddressSet.Set;

    error Locked();
    error BalanceQueryFailed(address coin);
    error AlreadyJoined(address coin);
    error NotJoined(address coin);

    uint256 public constant DURATION = 7 days;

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
        gem.safeTransferFrom(msg.sender, address(this), amt);
        tot += amt;
        bals[msg.sender] += amt;
        sync(msg.sender);
    }

    function unstake(uint256 amt) external lock {
        tot -= amt;
        bals[msg.sender] -= amt;
        // transfer before sync, otherwise (balance - tot) looks like income
        gem.safeTransfer(msg.sender, amt);
        sync(msg.sender);
    }

    // user => coins joined
    mapping(address => AddressSet.Set) private sets;

    function coins(address usr) external view returns (address[] memory) {
        return sets[usr].values();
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

    struct Jar {
        // received, not yet released to stakers
        uint256 locked;
        // locked + released but unclaimed
        uint256 tracked;
        // last release time
        uint32 upd;
        // time when locked is fully released
        uint32 end;
    }

    mapping(address => Jar) public jars;

    function bal(address coin) private view returns (uint256) {
        (bool ok, bytes memory res) =
            coin.staticcall(abi.encodeCall(IERC20.balanceOf, address(this)));
        require(ok && res.length >= 32, BalanceQueryFailed(coin));
        return abi.decode(res, (uint256));
    }

    function sync(address usr) private {
        AddressSet.Set storage set = sets[usr];
        for (uint256 i; i < set.length(); ++i) {
            sync(set.at(i), usr);
        }
    }

    function sync(address coin, address usr) private {
        Jar storage jar = jars[coin];

        // release vested part of locked (nothing to release if pie = 0)
        uint256 p = pie[coin];
        if (p > 0 && jar.locked > 0) {
            uint256 gain = block.timestamp >= jar.end
                ? jar.locked
                : jar.locked * (block.timestamp - jar.upd) / (jar.end - jar.upd);
            jar.locked -= gain;
            z[coin] += gain * W / p;
        }

        // new income (staked gem is not income)
        uint256 b = bal(coin);
        if (coin == address(gem)) {
            b -= tot;
        }
        if (b > jar.tracked) {
            jar.locked += b - jar.tracked;
            jar.tracked = b;
            jar.end = u32(block.timestamp + DURATION);
        }
        jar.upd = u32(block.timestamp);

        uint256 r = (z[coin] - zs[coin][usr]) * shares[coin][usr] / W;
        rewards[coin][usr] += r;
        zs[coin][usr] = z[coin];

        pie[coin] -= shares[coin][usr];
        shares[coin][usr] = bals[usr];
        pie[coin] += shares[coin][usr];
    }

    /*
    function sync(address coin, address usr) public lock {
        require(sets[usr].has(coin), NotJoined(coin));
        sync(coin, usr);
    }
    */

    function join(address coin) external lock {
        require(sets[msg.sender].add(coin), AlreadyJoined(coin));
        sync(coin, msg.sender);
    }

    function exit(address coin) external lock {
        require(sets[msg.sender].remove(coin), NotJoined(coin));

        sync(coin, msg.sender);
        pie[coin] -= shares[coin][msg.sender];
        shares[coin][msg.sender] = 0;
    }

    function claim(address coin) external lock {
        if (sets[msg.sender].has(coin)) {
            sync(coin, msg.sender);
        }

        uint256 amt = rewards[coin][msg.sender];
        rewards[coin][msg.sender] = 0;
        jars[coin].tracked -= amt;
        IERC20(coin).safeTransfer(msg.sender, amt);
    }
}
