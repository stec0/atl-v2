// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'openzeppelin-contracts/contracts/token/ERC20/ERC20.sol';

contract FreeERC20 is ERC20 {
    uint8 private tokenDecimals;

    constructor() ERC20('mockERC20', 'MERC20') {
        tokenDecimals = 18;
    }

    function mint(address to, uint256 amount) public {
        _mint(to, amount);
    }

    function burn(address account, uint256 amount) public {
        _burn(account, amount);
    }

    function decimals() public view override returns (uint8) {
        return tokenDecimals;
    }

    function setDecimals(uint8 _decimals) public {
        tokenDecimals = _decimals;
    }
}
