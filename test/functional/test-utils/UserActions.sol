// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'forge-std/Test.sol';
import '../../../src/common/fees/interfaces/ICentralFeesController.sol';
import '../../../src/common/fees/interfaces/IFeesController.sol';
import '../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';
import '../../../src/common/custodian/IPoolCustodian.sol';
import '../../../src/common/custodian/PoolCustodian.sol';
import '../../../src/common/roles-manager/CentralRolesManager.sol';
import '../../../src/products/RevolvingCreditLines/RevolvingCreditLine.sol';
import '../../../src/products/Loans/CouponBulletLoan/CouponBullet.sol';
import '../../../src/products/Loans/InstallmentLoan/InstallmentLoan.sol';
import '../../../src/products/RevolvingCreditLines/interfaces/IRCLRewardsManager.sol';
import 'src/libraries/FixedPointMathLib.sol';
import './Helpers.sol';

/**
 * @dev Methods represening user actions lenders/borrowers
 */
abstract contract UserActions is Test, Helpers {
    using stdStorage for StdStorage;
    using FixedPointMathLib for uint256;

    function depositInTick(ERC20 token, uint256 amount, uint256 rate, address lender, address rcl) internal {
        vm.startPrank(lender);
        token.approve(address(RevolvingCreditLine(rcl).CUSTODIAN()), amount);
        RevolvingCreditLine(rcl).deposit(rate, amount, lender);
        vm.stopPrank();
    }

    function depositInTick(
        ERC20 token,
        uint256 amount,
        uint256 rate,
        address lender,
        CouponBullet couponBullet
    ) internal {
        vm.startPrank(lender);
        token.approve(address(couponBullet.CUSTODIAN()), amount);
        couponBullet.deposit(rate, amount, lender);
        vm.stopPrank();
    }

    function depositInTick(
        ERC20 token,
        uint256 amount,
        uint256 rate,
        address lender,
        InstallmentLoan installmentLoan
    ) internal {
        vm.startPrank(lender);
        token.approve(address(installmentLoan.CUSTODIAN()), amount);
        installmentLoan.deposit(rate, amount, lender);
        vm.stopPrank();
    }

    function withdraw(address lender, CouponBullet couponBullet, uint256 positionId) internal {
        vm.startPrank(lender);
        couponBullet.withdraw(positionId);
        vm.stopPrank();
    }

    function withdraw(address lender, address rcl, uint256 positionId) internal {
        vm.startPrank(lender);
        RevolvingCreditLine(rcl).withdraw(positionId, type(uint256).max);
        vm.stopPrank();
    }

    function partialWithdraw(address lender, address rcl, uint256 positionId, uint256 amount) internal {
        vm.startPrank(lender);
        RevolvingCreditLine(rcl).withdraw(positionId, amount);
        vm.stopPrank();
    }

    function withdraw(address lender, InstallmentLoan installmentLoan, uint256 positionId) internal {
        vm.startPrank(lender);
        installmentLoan.withdraw(positionId);
        vm.stopPrank();
    }

    function allowBorrowerAndRepayerForPool(
        address governance,
        address borrower,
        address rcl,
        string memory poolId
    ) internal {
        vm.startPrank(governance);
        CentralRolesManager rolesManager = CentralRolesManager(address(RevolvingCreditLine(rcl).getRolesManager()));
        bytes32 role = keccak256(abi.encodePacked(rolesManager.BORROWER_ROLE(), poolId));
        rolesManager.grantRole(role, borrower);
        role = keccak256(abi.encodePacked(rolesManager.REPAYER_ROLE(), poolId));
        rolesManager.grantRole(role, borrower);
        vm.stopPrank();
    }

    function exceptionalDeposit(ERC20 token, address governance, uint256 amount, address rcl) internal {
        vm.startPrank(governance);
        IPoolCustodian custodian = RevolvingCreditLine(rcl).CUSTODIAN();
        token.approve(address(custodian), amount);
        custodian.exceptionalDeposit(amount);
        vm.stopPrank();
    }

    function allowBorrower(
        address governance,
        address borrower,
        CouponBullet couponBullet,
        string memory poolId
    ) internal {
        vm.startPrank(governance);
        CentralRolesManager rolesManager = CentralRolesManager(address(couponBullet.getRolesManager()));
        bytes32 role = keccak256(abi.encodePacked(rolesManager.BORROWER_ROLE(), poolId));
        rolesManager.grantRole(role, borrower);
        vm.stopPrank();
    }

    function allowBorrower(
        address governance,
        address borrower,
        InstallmentLoan installmentLoan,
        string memory poolId
    ) internal {
        vm.startPrank(governance);
        CentralRolesManager rolesManager = CentralRolesManager(address(installmentLoan.getRolesManager()));
        bytes32 role = keccak256(abi.encodePacked(rolesManager.BORROWER_ROLE(), poolId));
        rolesManager.grantRole(role, borrower);
        vm.stopPrank();
    }

    function borrowFromRcl(uint256 amount, address borrower, address rcl) internal {
        vm.startPrank(borrower);
        RevolvingCreditLine(rcl).borrow(borrower, amount);
        vm.stopPrank();
    }

    function borrowFromCb(address borrower, uint256 amount, CouponBullet couponBullet) internal {
        vm.startPrank(borrower);
        couponBullet.borrow(amount, borrower);
        vm.stopPrank();
    }

    function borrowFromIl(address borrower, uint256 amount, InstallmentLoan installmentLoan) internal {
        vm.startPrank(borrower);
        installmentLoan.borrow(amount, borrower);
        vm.stopPrank();
    }

    function exit(address lender, address rcl, uint256 positionId) internal {
        vm.startPrank(lender);
        RevolvingCreditLine(rcl).exit(positionId, type(uint256).max);
        vm.stopPrank();
    }

    function detach(address lender, address rcl, uint256 positionId) internal {
        vm.prank(lender);
        RevolvingCreditLine(rcl).detach(positionId);
    }

    function optOut(address lender, address rcl, uint256 positionId) internal {
        vm.startPrank(lender);
        RevolvingCreditLine(rcl).optOut(positionId);
        vm.stopPrank();
    }

    function repay(address borrower, address rcl, ERC20 token, uint256 amount) internal {
        vm.startPrank(borrower);
        token.approve(address(RevolvingCreditLine(rcl)), amount + 5);
        RevolvingCreditLine(rcl).repay();
        vm.stopPrank();
    }

    function repay(address borrower, CouponBullet couponBullet, ERC20 token, uint256 amount) internal {
        vm.startPrank(borrower);
        token.approve(address(couponBullet), amount + 5);
        couponBullet.repay();
        vm.stopPrank();
    }

    function enableOriginationPhase(address governance, CouponBullet couponBullet) internal {
        vm.prank(governance, governance);
        couponBullet.enableOriginationPhase();
    }

    function enableOriginationPhase(address governance, InstallmentLoan installmentLoan) internal {
        vm.prank(governance, governance);
        installmentLoan.enableOriginationPhase();
    }

    function payCoupon(address borrower, CouponBullet couponBullet, uint256 amount, ERC20 token) internal {
        vm.startPrank(borrower, borrower);
        token.approve(address(couponBullet), amount);
        couponBullet.makePaymentsDue();
        vm.stopPrank();
    }

    function payInstallment(address borrower, InstallmentLoan installmentLoan, uint256 amount, ERC20 token) internal {
        vm.startPrank(borrower, borrower);
        token.approve(address(installmentLoan), amount);
        installmentLoan.makePaymentsDue();
        vm.stopPrank();
    }

    function withdrawFees(address governance, address rcl) internal {
        vm.startPrank(governance);
        RevolvingCreditLine(rcl).withdrawFees();
        IFeesController feesController = IFeesController(RevolvingCreditLine(rcl).FEES_CONTROLLER());
        ICentralFeesController(address(feesController)).withdrawGovernanceFees(governance);
        vm.stopPrank();
    }

    function stake(
        uint256 positionId,
        address lender,
        address rewardsManager,
        address rcl,
        uint256 lockingDuration
    ) internal {
        vm.startPrank(lender);
        RevolvingCreditLine(rcl).approve(rewardsManager, positionId);
        IRCLRewardsManager(rewardsManager).stake(positionId, lockingDuration);
        vm.stopPrank();
    }

    function unstake(uint256 positionId, address lender, address rewardsManager) internal {
        vm.prank(lender);
        IRewardsManager(rewardsManager).unstake(positionId);
    }

    function disableRewardsManager(address governance, address recipient, address rewardsManager) internal {
        vm.prank(governance);
        IRewardsManager(rewardsManager).disable(recipient);
    }

    function startNonStandardProcedure(address governance, address recipient, address rcl, uint256 delay) internal {
        vm.prank(governance);
        RevolvingCreditLine(rcl).startNonStandardProcedure(recipient, delay);
    }

    function executeTimelock(address governance, address rcl) internal {
        vm.prank(governance);
        RevolvingCreditLine(rcl).executeTimelock();
    }

    function nonStandardWithdraw(
        uint256 positionId,
        address lender,
        address nonStandardRepayment,
        uint256 compensationAmount,
        bytes32[] storage proof,
        address rcl
    ) internal {
        vm.startPrank(lender, lender);
        RevolvingCreditLine(rcl).approve(address(nonStandardRepayment), positionId);
        ManagedNonStandardRepaymentModule(nonStandardRepayment).withdraw(positionId, compensationAmount, proof);
        vm.stopPrank();
    }

    function nonStandardWithdraw(
        uint256 positionId,
        address lender,
        address nonStandardRepayment,
        uint256 compensationAmount,
        bytes32[] storage proof,
        CouponBullet couponBullet
    ) internal {
        vm.startPrank(lender, lender);
        couponBullet.approve(address(nonStandardRepayment), positionId);
        ManagedNonStandardRepaymentModule(nonStandardRepayment).withdraw(positionId, compensationAmount, proof);
        vm.stopPrank();
    }

    function nonStandardWithdraw(
        uint256 positionId,
        address lender,
        address nonStandardRepayment,
        uint256 compensationAmount,
        bytes32[] storage proof,
        InstallmentLoan installmentLoan
    ) internal {
        vm.startPrank(lender, lender);
        installmentLoan.approve(address(nonStandardRepayment), positionId);
        ManagedNonStandardRepaymentModule(nonStandardRepayment).withdraw(positionId, compensationAmount, proof);
        vm.stopPrank();
    }

    function rollover(
        address borrower,
        address rcl,
        ERC20 token,
        uint256 newBorrowAmount,
        uint256 toBePaidByBorrower
    ) internal {
        vm.startPrank(borrower);
        if (toBePaidByBorrower > 0) {
            token.approve(address(RevolvingCreditLine(rcl)), toBePaidByBorrower + 5);
        }
        RevolvingCreditLine(rcl).rollover(borrower, newBorrowAmount);
        vm.stopPrank();
    }
}
