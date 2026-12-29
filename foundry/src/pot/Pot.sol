// SPDX-License-Identifier: MIT
pragma solidity 0.8.33;

import {IERC20} from "../lib/IERC20.sol";
import {SafeTransfer} from "../lib/SafeTransfer.sol";
import {AddressSet} from "./AddressSet.sol";
import {u32, W} from "./Math.sol";

// TODO: test
// TODO: use uint128?
// TODO: multi-delegatecall
// TODO: assume no fee on transfer, no rebase
// TODO: events

contract Pot {
    using SafeTransfer for IERC20;
    using AddressSet for AddressSet.Set;

    error Locked();
    error BalanceQueryFailed(address coin);
    error AlreadyJoined(address coin);
    error NotJoined(address coin);
    error DelegateCallFailed(uint256 idx);

    // TODO: check invariant token bal >= jar.bal >= jar.locked
    // Locked profit
    struct Jar {
        // Locked profit
        uint256 locked;
        // Total = token balance = locked + released profits
        uint256 bal;
        uint32 updated_at;
        uint32 expires_at;
    }

    uint256 private constant LOCK_DURATION = 7 days;

    // No fee on transfer
    // Non-rebase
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

    function multicall(bytes[] calldata reqs)
        external
        returns (bytes[] memory res)
    {
        res = new bytes[](reqs.length);
        for (uint256 i; i < reqs.length; ++i) {
            (bool ok, bytes memory r) = address(this).delegatecall(reqs[i]);
            require(ok, DelegateCallFailed(i));
            res[i] = r;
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
        assert(b >= jar.bal);
        if (b > jar.bal) {
            jar.locked += b - jar.bal;
            jar.bal = b;
            jar.expires_at = u32(block.timestamp + LOCK_DURATION);
        }
        jar.updated_at = u32(block.timestamp);

        // Sync user
        if (usr != address(0)) {
            require(sets[usr].has(coin), NotJoined(coin));

            // Current shares
            uint256 s0 = shares[coin][usr];
            uint256 r = (z[coin] - zs[coin][usr]) * s0;
            rewards[coin][usr] += r;
            zs[coin][usr] = z[coin];

            // New shares
            uint256 s1 = stakes[usr];
            pie[coin] -= s0;
            shares[coin][usr] = s1;
            pie[coin] += s1;
        }
    }

    function _sync(address usr) private {
        AddressSet.Set storage set = sets[usr];
        uint256 len = set.length();
        for (uint256 i; i < len; ++i) {
            _sync(set.at(i), usr);
        }
        // Always sync gem
        if (!set.has(address(gem))) {
            _sync(address(gem), address(0));
        }
    }

    function sync(address coin, address usr) external lock {
        _sync(coin, usr);
    }

    function sync(address usr) external lock {
        _sync(usr);
    }

    function stake(uint256 amt) external lock {
        tot += amt;
        stakes[msg.sender] += amt;
        gem.safeTransferFrom(msg.sender, address(this), amt);
        // TODO: check order (sync before or after)?
        _sync(msg.sender);
    }

    function unstake(uint256 amt) external lock {
        // jars[gem].bal = bal - tot
        tot -= amt;
        stakes[msg.sender] -= amt;
        gem.safeTransfer(msg.sender, amt);
        // TODO: check order (sync before or after)?
        _sync(msg.sender);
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
        // Skip call to sync (prevent DoS by coin)
        // Forfiets unclaimed rewards if sync is not called before exit
        pie[coin] -= shares[coin][msg.sender];
        shares[coin][msg.sender] = 0;
    }

    function claim(address coin) external lock returns (uint256 amt) {
        // Skip call to sync (prevent DoS by coin)
        amt = rewards[coin][msg.sender] / W;
        if (amt > 0) {
            rewards[coin][msg.sender] -= amt * W;
            jars[coin].bal -= amt;
            // TODO: assert jar.bal >= jar.locked?
            IERC20(coin).safeTransfer(msg.sender, amt);
        }
    }
}
