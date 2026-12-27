// SPDX-License-Identifier: MIT
pragma solidity 0.8.33;

import {IERC20} from "../lib/IERC20.sol";
import {SafeTransfer} from "../lib/SafeTransfer.sol";
import {AddressSet} from "./AddressSet.sol";

error Uint32Overflow(uint256 x);

// TODO: use 1e18 or 1e27
uint256 constant W = 1e18;

function u32(uint256 x) pure returns (uint32 z) {
    require(x <= type(uint32).max, Uint32Overflow(x));
    z = uint32(x);
}

// TODO: test
// TODO: use uint128?
// TODO: multi-delegatecall

// TODO: assume no fee on transfer, no rebase

contract Pot {
    using SafeTransfer for IERC20;
    using AddressSet for AddressSet.Set;

    error Locked();
    error BalanceQueryFailed(address coin);
    error AlreadyJoined(address coin);
    error NotJoined(address coin);
    error DelegateCallFailed(uint256 idx);

    // Locked profit
    struct Jar {
        // Locked profit
        uint256 locked;
        // Total = token balance = locked + released profits
        uint256 bal;
        uint32 updated_at;
        uint32 expires_at;
    }

    uint256 public constant LOCK_DURATION = 7 days;

    // no fee on transfer
    // non-rebase
    IERC20 public immutable gem;

    // Total staked
    uint256 public tot;
    // User => amount staked
    mapping(address => uint256) public stakes;

    // user => coins
    mapping(address => AddressSet.Set) private sets;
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

    // coin => locked profit
    mapping(address => Jar) public jars;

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

    // TODO: return errors and resps?
    function multicall(bytes[] calldata data) external {
        for (uint256 i; i < data.length; ++i) {
            (bool ok,) = address(this).delegatecall(data[i]);
            require(ok, DelegateCallFailed(i));
        }
    }

    function _bal(address coin) private view returns (uint256) {
        (bool ok, bytes memory res) =
            coin.staticcall(abi.encodeCall(IERC20.balanceOf, address(this)));
        require(ok && res.length >= 32, BalanceQueryFailed(coin));
        return abi.decode(res, (uint256));
    }

    function _sync(address coin, address usr) private {
        Jar storage jar = jars[coin];

        // Release profit
        uint256 p = pie[coin];
        if (p > 0 && jar.locked > 0) {
            uint256 free = block.timestamp >= jar.expires_at
                ? jar.locked
                : jar.locked * (block.timestamp - jar.updated_at)
                    / (jar.expires_at - jar.updated_at);
            jar.locked -= free;
            z[coin] += free * W / p;
        }

        // Calculate balance
        uint256 b = _bal(coin);
        if (coin == address(gem)) {
            b -= tot;
        }

        // Lock profit
        // TODO: assert bal >= jar.bal?
        if (b > jar.bal) {
            jar.locked += b - jar.bal;
            jar.bal = b;
            jar.expires_at = u32(block.timestamp + LOCK_DURATION);
        }
        jar.updated_at = u32(block.timestamp);

        // Sync user
        if (usr != address(0)) {
            require(sets[usr].has(coin), NotJoined(coin));

            uint256 s = shares[coin][usr];
            uint256 r = (z[coin] - zs[coin][usr]) * s;
            rewards[coin][usr] += r;
            zs[coin][usr] = z[coin];

            pie[coin] -= s;
            shares[coin][usr] = stakes[usr];
            pie[coin] += s;
        }
    }

    function _sync(address usr) private {
        AddressSet.Set storage set = sets[usr];
        uint256 len = set.length();
        for (uint256 i; i < len; ++i) {
            _sync(set.at(i), usr);
        }
    }

    function sync(address coin, address usr) external lock {
        _sync(coin, usr);
    }

    function sync(address usr) external lock {
        _sync(usr);
    }

    function stake(uint256 amt) external lock {
        _sync(msg.sender);
        tot += amt;
        stakes[msg.sender] += amt;
        gem.safeTransferFrom(msg.sender, address(this), amt);
    }

    function unstake(uint256 amt) external lock {
        _sync(msg.sender);
        tot -= amt;
        stakes[msg.sender] -= amt;
        // TODO: fix? transfer before sync, otherwise (balance - tot) looks like income
        gem.safeTransfer(msg.sender, amt);
    }

    function coins(address usr) external view returns (address[] memory) {
        return sets[usr].values();
    }

    function join(address coin) external lock {
        require(sets[msg.sender].add(coin), AlreadyJoined(coin));
        _sync(coin, msg.sender);
    }

    function exit(address coin) external lock {
        require(sets[msg.sender].remove(coin), NotJoined(coin));
        // Forfiets unclaimed rewards if sync is not called before exit
        pie[coin] -= shares[coin][msg.sender];
        shares[coin][msg.sender] = 0;
    }

    function claim(address coin) external lock returns (uint256 amt) {
        amt = rewards[coin][msg.sender] / W;
        jars[coin].bal -= amt;
        rewards[coin][msg.sender] = 0;
        IERC20(coin).safeTransfer(msg.sender, amt);
    }
}
