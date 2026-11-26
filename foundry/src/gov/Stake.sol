// SPDX-License-Identifier: MIT
pragma solidity 0.8.33;

import {IERC20} from "../lib/IERC20.sol";

// Stake + lock + snapshot
contract Stake {
    uint256 constant LOCK_DUR = 30 days;
    uint256 constant SNAPSHOT_INTERVAL = 1 days;

    struct Lock {
        address delegate;
        uint256 amt;
        uint256 unlock_time;
        bool unlocked;
    }

    struct GlobalSnapshot {
        // Interval
        uint256 i;
        // Total voting power
        uint256 tot_vp;
        // Total staked
        uint256 tot_staked;
    }

    struct AccountSnapshot {
        // Interval
        uint256 i;
        // Voting power
        uint256 vp;
    }

    uint256 immutable DEPLOYED_AT;
    IERC20 public immutable token;

    // Total staked
    uint256 public tot_staked;
    mapping(address => Lock[]) public locks;
    // Total voting power
    uint256 public tot_vp;
    // User => voting power
    mapping(address => uint256) public vp;
    GlobalSnapshot[] public glob_snaps;
    mapping(address => AccountSnapshot[]) public acc_snaps;

    constructor(address t) {
        DEPLOYED_AT = block.timestamp;
        token = IERC20(t);
    }

    // Current interval
    function curr() public view returns (uint256) {
        return (block.timestamp - DEPLOYED_AT) / SNAPSHOT_INTERVAL;
    }

    // Snapshots first state (before updates) in the current interval
    // First in the current interval before state updates = last in the previous interval after state updates
    function snapshot(address acc) internal {
        uint256 i = curr();

        // vp[t, s or e, 0 or 1] = voting power at
        //                         the start (s) or end (e) interval t
        //                         before (0) or after (1) state updates
        // End of interval t - 1 < start of interval t
        // (t - 1, e) < (t, s)
        // Voting power at start of interval t before updates = voting power at the end of interval t - 1 after updates
        // vp[t, s, 0] = vp[t - 1, e, 1]
        // 0               1               2               3
        // |---------------|---------------|---------------|
        // vp[0, s, 0]     vp[1, s, 0]     vp[2, s, 0]     vp[3, s, 0]

        // t < i
        // vp[t, e, 1] = vp[i, s, 0]
        if (glob_snaps.length == 0 || glob_snaps[glob_snaps.length - 1].i < i) {
            glob_snaps.push(
                GlobalSnapshot({i: i, tot_vp: tot_vp, tot_staked: tot_staked})
            );
        }

        if (acc != address(0)) {
            AccountSnapshot[] storage s = acc_snaps[acc];
            if (s.length == 0 || s[s.length - 1].i < i) {
                s.push(AccountSnapshot({i: i, vp: vp[acc]}));
            }
        }
    }

    // Snapshot at the start of t before state updates = snapshot before t after state updates
    function find_global_snap(uint256 t)
        public
        view
        returns (GlobalSnapshot memory)
    {
        require(t <= curr());

        uint256 lo;
        uint256 hi = glob_snaps.length;

        while (lo < hi) {
            uint256 mid = (lo + hi) / 2;
            if (t < glob_snaps[mid].i) {
                hi = mid;
            } else {
                lo = mid + 1;
            }
        }

        // Without this code, code may return vp at the end of t
        // lo = len -> snaps[i].i <= t for all i < len
        // lo < len -> t < snaps[lo].i
        if (lo > 0 && glob_snaps[lo - 1].i == t) {
            // t < snaps[lo].i
            // snaps[lo - 1].i = t -> vp at start of t
            // snaps[lo - 1].i < t -> vp at start of interval < t
            //                        |------|------|
            //                        lo-1   t      lo
            //                        From lo - 1 to lo, vp is constant
            return glob_snaps[lo - 1];
        }

        // lo = 0 -> lo = len -> (t, current vp)
        //        -> lo < len -> t < snaps[0].i
        //                       vp at end of t = snaps[0].vp
        //                       vp at start = end of t
        // lo > 0 -> lo = len -> (t, current vp)
        //        -> lo < len -> t < snaps[lo].i
        //                       vp at end of t = snaps[lo].vp
        //                       snaps[lo - 1].i < t
        //                       vp at start = end of t (snaps[lo - 1].i < t < snaps[lo].i)

        if (lo == glob_snaps.length) {
            return
                GlobalSnapshot({i: t, tot_vp: tot_vp, tot_staked: tot_staked});
        }
        return glob_snaps[lo];
    }

    function find_acc_snap(uint256 t, address usr)
        public
        view
        returns (AccountSnapshot memory)
    {
        require(t <= curr());

        uint256 lo;
        uint256 hi = acc_snaps[usr].length;

        while (lo < hi) {
            uint256 mid = (lo + hi) / 2;
            if (t < acc_snaps[usr][mid].i) {
                hi = mid;
            } else {
                lo = mid + 1;
            }
        }

        if (lo > 0 && acc_snaps[usr][lo - 1].i == t) {
            return acc_snaps[usr][lo - 1];
        }

        if (lo == acc_snaps[usr].length) {
            return AccountSnapshot({i: t, vp: vp[usr]});
        }
        return acc_snaps[usr][lo];
    }

    function lock(uint256 amt) external returns (uint256 id) {
        require(amt > 0);
        id = locks[msg.sender].length;

        snapshot(msg.sender);

        tot_staked += amt;
        locks[msg.sender].push(
            Lock({
                delegate: msg.sender, amt: amt, unlock_time: 0, unlocked: false
            })
        );

        tot_vp += amt;
        vp[msg.sender] += amt;

        token.transferFrom(msg.sender, address(this), amt);
    }

    function queue(uint256 id) external {
        Lock storage l = locks[msg.sender][id];

        require(l.unlock_time == 0);

        snapshot(l.delegate);

        l.unlock_time = block.timestamp + LOCK_DUR;
        tot_vp -= l.amt;
        vp[l.delegate] -= l.amt;
    }

    function unlock(uint256 id) external {
        Lock storage l = locks[msg.sender][id];

        require(0 < l.unlock_time && l.unlock_time < block.timestamp);
        require(!l.unlocked);

        snapshot(address(0));

        l.unlocked = true;

        tot_staked -= l.amt;
        token.transfer(msg.sender, l.amt);
    }

    function delegate(uint256 id, address to) public {
        Lock storage l = locks[msg.sender][id];

        require(l.unlock_time == 0);
        require(to != address(0));

        if (l.delegate != to) {
            snapshot(l.delegate);
            snapshot(to);

            vp[l.delegate] -= l.amt;
            vp[to] += l.amt;

            l.delegate = to;
        }
    }

    function undelegate(uint256 id) external {
        delegate(id, msg.sender);
    }
}
