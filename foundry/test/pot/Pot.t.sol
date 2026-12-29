// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.33;

import {Test} from "forge-std/Test.sol";
import {Token} from "../Token.sol";
import {Pot} from "@src/pot/Pot.sol";
import {IERC20} from "@src/lib/IERC20.sol";

contract Handler is Test {
    Pot internal immutable pot;
    Token internal immutable gem;
    Token[] internal coins;
    address[] internal users;

    // Current user
    address internal msg_sender;

    modifier use(uint256 m) {
        msg_sender = users[bound(m, 0, users.length - 1)];
        vm.startPrank(msg_sender);
        _;
        vm.stopPrank();
    }

    constructor(
        Pot _pot,
        Token _gem,
        Token _x,
        Token _y,
        Token _z,
        address[] memory _users
    ) {
        pot = _pot;
        gem = _gem;
        users = _users;

        coins.push(_gem);
        coins.push(_x);
        coins.push(_y);
        coins.push(_z);

        for (uint256 i = 0; i < users.length; i++) {
            gem.mint(users[i], type(uint128).max);
            vm.prank(users[i]);
            gem.approve(address(pot), type(uint256).max);
        }
    }

    function rand_user(uint256 seed) internal view returns (address) {
        return users[bound(seed, 0, users.length - 1)];
    }

    function rand_coin(uint256 seed) internal view returns (Token) {
        return coins[bound(seed, 0, coins.length - 1)];
    }

    function stake(uint256 m, uint256 amt) external use(m) {
        amt = bound(amt, 0, gem.balanceOf(msg_sender));
        pot.stake(amt);
    }

    function unstake(uint256 m, uint256 amt) external use(m) {
        amt = bound(amt, 0, pot.stakes(msg_sender));
        pot.unstake(amt);
    }

    function join(uint256 m, uint256 c) external use(m) {
        address coin = address(rand_coin(c));
        if (pot.joined(msg_sender, coin)) {
            return;
        }
        pot.join(coin);
    }

    function exit(uint256 m, uint256 c) external use(m) {
        address coin = address(rand_coin(c));
        if (!pot.joined(msg_sender, coin)) {
            return;
        }
        pot.exit(coin);
    }

    function claim(uint256 m, uint256 c) external use(m) {
        pot.claim(address(rand_coin(c)));
    }

    function sync_user(uint256 m) external use(m) {
        pot.sync(msg_sender);
    }

    function sync_jar(uint256 c) external {
        pot.sync(address(rand_coin(c)), address(0));
    }

    function sync_coin(uint256 m, uint256 c, uint256 u) external use(m) {
        address coin = address(rand_coin(c));
        address usr = rand_user(u);
        if (!pot.joined(usr, coin)) {
            return;
        }
        pot.sync(coin, usr);
    }

    function donate(uint256 c, uint256 amt) external {
        Token coin = rand_coin(c);
        amt = bound(amt, 0, type(uint96).max);
        if (amt == 0) {
            return;
        }
        coin.mint(address(pot), amt);
    }

    function warp(uint256 dt) external {
        dt = bound(dt, 0, 30 days);
        vm.warp(block.timestamp + dt);
    }

    // TODO: track and check rewards
}

contract PotInvariantTest is Test {
    Pot public pot;
    Token public gem;
    Token public x;
    Token public y;
    Token public z;
    Handler public handler;

    address[] internal users;

    function setUp() public {
        gem = new Token("Gem", "GEM", 18);
        x = new Token("Token X", "X", 6);
        y = new Token("Token Y", "Y", 12);
        z = new Token("Token Z", "Z", 18);

        pot = new Pot(address(gem));

        users.push(address(0xA11CE));
        users.push(address(0xB0B));
        users.push(address(0xCA11E));
        users.push(address(0xD00D));

        handler = new Handler(pot, gem, x, y, z, users);
        targetContract(address(handler));

        bytes4[] memory selectors = new bytes4[](10);
        selectors[0] = Handler.stake.selector;
        selectors[1] = Handler.unstake.selector;
        selectors[2] = Handler.join.selector;
        selectors[3] = Handler.exit.selector;
        selectors[4] = Handler.claim.selector;
        selectors[5] = Handler.sync_user.selector;
        selectors[6] = Handler.sync_jar.selector;
        selectors[7] = Handler.sync_coin.selector;
        selectors[8] = Handler.donate.selector;
        selectors[9] = Handler.warp.selector;

        targetSelector(
            FuzzSelector({addr: address(handler), selectors: selectors})
        );
    }

    function check_jar(address coin, bool is_gem) internal view {
        uint256 bal = IERC20(coin).balanceOf(address(pot));
        (uint256 locked, uint256 jar_bal,,) = pot.jars(coin);

        if (is_gem) {
            uint256 tot = pot.tot();
            assertGe(bal, tot, "gem bal < tot");
            bal -= tot;
        }

        assertGe(bal, jar_bal, "token bal < jar.bal");
        assertGe(jar_bal, locked, "jar.bal < jar.locked");
    }

    function invariant_token_bal_ge_jar_bal_ge_jar_locked() public view {
        check_jar(address(gem), true);
        check_jar(address(x), false);
        check_jar(address(y), false);
        check_jar(address(z), false);
    }

    // Staked gem backing total stakes.
    function invariant_gem_bal() public view {
        assertGe(gem.balanceOf(address(pot)), pot.tot(), "gem not solvent");
    }

    // Total staked equals sum of user stakes.
    function invariant_total_stakes() public view {
        uint256 sum = 0;
        for (uint256 i = 0; i < users.length; i++) {
            sum += pot.stakes(users[i]);
        }
        assertEq(pot.tot(), sum, "tot != sum(stakes)");
    }

    function check_pie(address coin) internal view {
        uint256 sum = 0;
        for (uint256 i = 0; i < users.length; i++) {
            sum += pot.shares(coin, users[i]);
        }
        assertEq(pot.pie(coin), sum, "pie != sum(shares)");
    }

    // For each coin, pie equals sum of user shares.
    function invariant_pie_equals_sum_shares() public view {
        check_pie(address(gem));
        check_pie(address(x));
        check_pie(address(y));
        check_pie(address(z));
    }
}
