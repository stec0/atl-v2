// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'forge-std/Test.sol';

contract EnvGetter is Test {
    function getWithdrawalFeeRate(uint256 one) internal view returns (uint256 withdrawalFeesRate) {
        return (getUintEnvWithFallback('WITHDRAWAL_FEES_RATE', 10) * one) / 100;
    }

    function getExitFeesInflectionThreshold(uint256 one) internal view returns (uint256 exitFeesInflectionThreshold) {
        return (getUintEnvWithFallback('EXIT_FEES_INFLECTION_THRESHOLD', 80) * one) / 100;
    }

    function getExitFeesMaxRate(uint256 one) internal view returns (uint256 exitFeesMaxRate) {
        return (getUintEnvWithFallback('EXIT_FEES_MAX_RATE', 40) * one) / 100;
    }

    function getExitFeesInflectionRate(uint256 one) internal view returns (uint256 exitFeesInflectionRate) {
        return (getUintEnvWithFallback('EXIT_FEES_INFLEXION_RATE', 20) * one) / 100;
    }

    function getExitFeesMinRate(uint256 one) internal view returns (uint256 exitFeesMinRate) {
        return (getUintEnvWithFallback('EXIT_FEES_MIN_RATE', 5) * one) / 100;
    }

    function getBorrowingFeesRate(uint256 one) internal view returns (uint256 borrowingFeesRate) {
        return (getUintEnvWithFallback('BORROWING_FEES_RATE', 2) * one) / 100;
    }

    function getInterestFeesRate(uint256 one) internal view returns (uint256 interestFeesRate) {
        return (getUintEnvWithFallback('INTEREST_FEES_RATE', 10) * one) / 100;
    }

    function getMaxBorrowableAmount(uint256 one) internal view returns (uint256 maxBorrowableAmount) {
        return getUintEnvWithFallback('MAX_BORROWABLE_AMOUNT', 1000000) * one;
    }

    function getRepaymentPeriod() internal view returns (uint256 repaymentPeriod) {
        return getUintEnvWithFallback('REPAYMENT_PERIOD', 2 weeks);
    }

    function getLoanDuration() internal view returns (uint256 loanDuration) {
        return getUintEnvWithFallback('LOAN_DURATION', 365 days);
    }

    function getLateRepaymentFeeRate(uint256 one) internal view returns (uint256 lateRepaymentFeeRate) {
        return (getUintEnvWithFallback('LATE_REPAYMENT_FEE_RATE', 10) * one) / 100;
    }

    function getMinDepositAmount(uint256 one) internal view returns (uint256 minDepositAmount) {
        return getUintEnvWithFallback('MIN_DEPOSIT_AMOUNT', 1000) * one;
    }

    function getTokenDecimals() internal view returns (uint8 decimals) {
        return uint8(getUintEnvWithFallback('TOKEN_DECIMALS', 18));
    }

    function getRewardsTokenDecimals() internal view returns (uint8 decimals) {
        return uint8(getUintEnvWithFallback('REWARDS_TOKEN_DECIMALS', 6));
    }

    function getUintEnvWithFallback(string memory key, uint256 defaultValue) internal view returns (uint256 value) {
        try vm.envUint(key) {
            uint256 envValue = vm.envUint(key);
            if (envValue == 0) return defaultValue;
            return envValue;
        } catch {
            return defaultValue;
        }
    }
}
