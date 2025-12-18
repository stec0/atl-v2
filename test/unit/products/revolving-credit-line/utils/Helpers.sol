// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'forge-std/Test.sol';
import 'src/products/RevolvingCreditLines/libraries/DataTypes.sol';
import 'src/libraries/FixedPointMathLib.sol';

abstract contract Helpers is Test {
    using FixedPointMathLib for uint256;

    function accrualsForUp(uint256 amount, uint256 timeDelta, uint256 rate) public view returns (uint256 accruals) {
        accruals = ((amount * timeDelta * rate) / 365 days).mulUp(1);
    }

    function accrualsForDown(uint256 amount, uint256 timeDelta, uint256 rate) public view returns (uint256 accruals) {
        accruals = ((amount * timeDelta * rate) / 365 days).mulDown(1);
    }
}
