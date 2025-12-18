// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'src/libraries/TimeValue.sol';
import 'src/libraries/FixedPointMathLib.sol';
import 'src/products/Loans/LoanBase/LoanBase.sol';

import 'forge-std/Test.sol';

abstract contract Helpers is Test {
    using FixedPointMathLib for uint256;

    function getInstallment(
        address instanceAddress,
        uint256 annualRate,
        uint256 paymentPeriod,
        uint256 borrowedAmount,
        uint256 denominator
    ) internal view returns (uint256 installment, uint256 interest, uint256 principal) {
        uint256 installmentRate = (annualRate * paymentPeriod) / 365 days;
        uint256 paymentsCount = LoanBase(instanceAddress).totalPaymentsCount();
        installment = borrowedAmount.mul((denominator + installmentRate * paymentsCount), denominator) / paymentsCount;
        interest = installment - borrowedAmount / paymentsCount;
        principal = installment - interest;
    }

    function accrualsFor(
        uint256 amount,
        uint256 duration,
        uint256 rate,
        uint256 denominator
    ) internal pure returns (uint256 accruals) {
        accruals =
            FixedPointMathLib.div(amount, TimeValue.getDiscountFactor(rate, duration, denominator), denominator) -
            amount;
    }

    function installmentPaymentFor(
        uint256 borrowAmount,
        uint256 paymentPeriod,
        uint256 rate,
        uint256 totalPaymentsCount,
        uint256 denominator
    ) internal pure returns (uint256 installmentPayment, uint256 earnings) {
        installmentPayment = borrowAmount
            .mul(
                denominator + ((rate * denominator * paymentPeriod) / 365 days / denominator) * totalPaymentsCount,
                denominator
            )
            .div(totalPaymentsCount * denominator, denominator);
        earnings = installmentPayment - borrowAmount.div(totalPaymentsCount * denominator, denominator);
    }

    function roundUp(uint256 x) internal pure returns (uint256) {
        uint256 roundedUp = x + 9;
        return roundedUp - (roundedUp % 10);
    }

    function roundDown(uint256 x) internal pure returns (uint256) {
        return x - (x % 10);
    }

    function getLoanDuration() internal view returns (uint256 loanDuration) {
        return getUintEnvWithFallback('LOAN_DURATION', 365 days);
    }

    function getRepaymentDuration() internal view returns (uint256 repaymentDuration) {
        return getUintEnvWithFallback('REPAYMENT_DURATION', 2 days);
    }

    function getBookBuildingDuration() internal view returns (uint256 bookBuildingDuration) {
        return getUintEnvWithFallback('BOOK_BUILDING_DURATION', 10 days);
    }

    function getLoanOriginationDuration() internal view returns (uint256 loanOriganationDuration) {
        return getUintEnvWithFallback('LOAN_ORIGINATION_DURATION', 2 days);
    }

    function getPaymentPeriod() internal view returns (uint256 loanOriganationDuration) {
        return getUintEnvWithFallback('LOAN_PAYMENT_PERIOD', 5 days);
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
