// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './CancelOrigination-TargetMatched.t.sol';

contract BulletCancelOriginationWithTargetOriginationNotMatchedTest is BulletCancelOriginationWithTargetMatchedTest {
    function setUp() public override {
        super.setUp();
    }

    function test() public override {
        _test();

        address remainingEscrowRecipient = address(89832949384239408239483290482309);
        vm.prank(borrower.account);
        bullet.withdrawRemainingEscrow(remainingEscrowRecipient);
        assertBalance(remainingEscrowRecipient, expectedRemainingEscrowedAmount());

        assertEmptyCustodian({errorMargin: 10});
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

        bytes memory ratesAmountsConfig = updateRatesAmountsConfig(defaultRatesAmountsConfig);

        return (ratesAmountsConfig, defaultDurationsConfig, defaultFeesControllerConfig, testLenders, testBorrower);
    }

    function updateRatesAmountsConfig(bytes memory existingConfig) private pure returns (bytes memory) {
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

    function expectedRemainingEscrowedAmount() internal view returns (uint256) {
        uint256 remainingEscrowedAmount = expectedTestInstanceMetadata.escrowedAmount;
        for (uint256 rate = bullet.MIN_RATE(); rate <= bullet.MAX_RATE(); rate += bullet.RATE_SPACING()) {
            remainingEscrowedAmount -= testTicks[rate].cancellationFee;
        }
        return remainingEscrowedAmount;
    }
}
