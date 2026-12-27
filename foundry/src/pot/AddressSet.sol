// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.33;

// TODO: test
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
        if (s.idx[x] != 0) {
            return false;
        }
        s.list.push(x);
        s.idx[x] = s.list.length;
        return true;
    }

    function remove(Set storage s, address x) internal returns (bool) {
        uint256 i = s.idx[x];
        if (i == 0) {
            return false;
        }

        address last = s.list[s.list.length - 1];
        s.list[i - 1] = last;
        s.idx[last] = i;

        s.list.pop();
        delete s.idx[x];

        return true;
    }
}

