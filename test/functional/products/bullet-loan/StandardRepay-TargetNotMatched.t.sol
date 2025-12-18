// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './StandardRepay-TargetMatched.t.sol';

contract BulletStandardRepayWithTargetOriginationNotMatchedTest is BulletStandardRepayWithTargetOriginationMatchedTest {
    function setUp() public override {
        super.setUp();
    }

    function test() public override {
        super.test();
    }

    function defineTestParameters()
        internal
        view
        virtual
        override
        returns (bytes memory, bytes memory, bytes memory, TestLender[] memory, TestBorrower memory)
    {
        (
            bytes memory defaultRatesAmountsConfig,
            bytes memory defaultDurationsConfig,
            bytes memory defaultFeesControllerConfig,
            TestLender[] memory testLenders,
            TestBorrower memory testBorrower
        ) = super.defineTestParameters();

        bytes memory ratesAmountsConfig = updateParametersConfig(defaultRatesAmountsConfig);

        return (ratesAmountsConfig, defaultDurationsConfig, defaultFeesControllerConfig, testLenders, testBorrower);
    }

    function updateParametersConfig(bytes memory existingConfig) private pure returns (bytes memory) {
        (
            uint256 minRate,
            uint256 maxRate,
            uint256 rateSpacing,
            uint256 targetOriginationAmount,
            uint256 lateRepaymentFeeRate,
            uint256 cancellationFeePc,
            uint256 minDepositAmount,
            uint256 minOriginationAmount
        ) = abi.decode(existingConfig, (uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256));
        return
            abi.encode(
                minRate,
                maxRate,
                rateSpacing,
                targetOriginationAmount * 3,
                lateRepaymentFeeRate,
                cancellationFeePc,
                minDepositAmount,
                minOriginationAmount
            );
    }
}
