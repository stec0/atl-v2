// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'forge-std/Test.sol';
import 'openzeppelin-contracts/contracts/token/ERC20/ERC20.sol';
import 'openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol';
import 'src/common/custodian/PoolCustodian.sol';

abstract contract External_State_Assertions is Test {
    using SafeERC20 for ERC20;

    function assertErc20Balance(uint256 expectedBalance, address account, ERC20 token) internal {
        uint256 actualBalance = token.balanceOf(account);
        assertApproxEqAbs(actualBalance, expectedBalance, 60, 'ERC20 Balance is not as expected');
    }

    function assertErc20Balance(uint256 expectedBalance, address account, ERC20 token, uint256 errorMargin) internal {
        uint256 actualBalance = token.balanceOf(account);
        assertApproxEqAbs(actualBalance, expectedBalance, errorMargin, 'ERC20 Balance is not as expected');
    }

    function assertAtLeastErc20Balance(uint256 minBalance, address account, ERC20 token) internal {
        uint256 actualBalance = token.balanceOf(account);
        assertTrue(actualBalance > minBalance, 'ERC20 Balance is lower than or equal to the expected amount');
    }

    function assertErc20BalanceBetween(uint256 minBalance, uint256 maxBalance, address account, ERC20 token) internal {
        uint256 actualBalance = token.balanceOf(account);
        assertTrue(
            actualBalance >= minBalance && actualBalance <= maxBalance,
            'ERC20 Balance is not in the expected limits'
        );
    }

    function assertEmptyCustodian(address custodian, uint256 errorMargin) internal {
        uint256 depositedBalance = PoolCustodian(custodian).depositedBalance();
        assertApproxEqAbs(depositedBalance, 0, errorMargin, 'ERC20 Balance is not as expected');
    }
}
