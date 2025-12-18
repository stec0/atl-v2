// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'ds-test/test.sol';
import 'forge-std/Vm.sol';
import 'forge-std/Test.sol';

import 'openzeppelin-contracts/contracts/token/ERC20/ERC20.sol';

import 'src/libraries/FixedPointMathLib.sol';
import 'src/products/RevolvingCreditLines/RevolvingCreditLine.sol';
import 'src/products/RevolvingCreditLines/libraries/DataTypes.sol';

/**
 * @dev Various helper methods for functional tests
 */
abstract contract Helpers is Test {
    using stdStorage for StdStorage;
    using FixedPointMathLib for uint256;
    address constant deployer = address(uint160(uint256(keccak256('DEPLOYER'))));

    uint256 constant SECONDS_PER_YEAR = 365 days;
    uint256 constant RAY = 1e27;
    uint256 constant WAD = 1e18;

    /**
     * @dev Return token address based on the chain ID
     * Only USDC addresses are returned for now
     */
    function getTokenAddress() internal view returns (address) {
        bytes32 tokenSymbol = keccak256(abi.encodePacked(vm.envString('TOKEN')));
        uint256 chainId = block.chainid;
        if (chainId == 1) {
            if (tokenSymbol == keccak256('DAI')) return 0x6B175474E89094C44Da98b954EedeAC495271d0F;
            if (tokenSymbol == keccak256('USDC')) return 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
        }
        if (chainId == 137) {
            if (tokenSymbol == keccak256('DAI')) return 0x8f3Cf7ad23Cd3CaDbD9735AFf958023239c6A063;
            if (tokenSymbol == keccak256('USDC')) return 0x2791Bca1f2de4661ED88A30C99A7a9449Aa84174;
        }
        revert('Network or token not configured');
    }

    function getWETHAddress() internal view returns (address) {
        uint256 chainId = block.chainid;
        if (chainId == 1) return 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
        if (chainId == 137) return 0x7ceB23fD6bC0adD59E62ac25578270cFf1b9f619;
        revert('Network not configured for WETH');
    }

    function getWMaticAddress() internal view returns (address) {
        uint256 chainId = block.chainid;
        if (chainId == 1) return 0x7c9f4C87d911613Fe9ca58b579f737911AAD2D43;
        if (chainId == 137) return 0x0d500B1d8E8eF31E21C99d1Db9A6444d3ADf1270;
        revert('Network not configured for MATIC');
    }

    function getV1PositionManager() internal view returns (address) {
        uint256 chainId = block.chainid;
        if (chainId == 137) return 0x55E4e70a725C1439dac6B9412B71fC8372Bd73e9;
        revert('Network or token not configured');
    }

    function getV1BorrowerPools() internal view returns (address) {
        uint256 chainId = block.chainid;
        if (chainId == 137) return 0xbc13e1B5DA083b10622Ff5B52c9cFa1912F10B1F;
        revert('Network or token not configured');
    }

    function fundAccount(ERC20 erc20, address account, uint256 amount) internal {
        uint256 slot = stdstore.target(address(erc20)).sig(erc20.balanceOf.selector).with_key(account).find();
        vm.store(address(erc20), bytes32(slot), bytes32(abi.encode(amount)));
    }

    function getTickEpochAvailable(
        uint256 rate,
        uint256 epochId,
        address rcl
    ) internal view returns (uint256 available) {
        RevolvingCreditLine rclContract = RevolvingCreditLine(rcl);
        uint256 maturity = rclContract.getMaturity();

        (, , uint256 latestLoanId, , DataTypes.BaseEpochsAmounts memory baseEpochAmounts, , , ) = rclContract.ticks(
            rate
        );
        (, uint256 loanStartEpochId) = rclContract.getTickLoanData(rate, latestLoanId);
        if (maturity == 0 || epochId <= loanStartEpochId) {
            available = baseEpochAmounts.available;
        } else {
            (uint256 deposited, uint256 borrowed, , , , , ) = rclContract.getEpoch(rate, epochId);
            available = deposited - borrowed;
        }
    }

    ////////////////////////////////////////
    ///// Accruals calculation helpers /////
    ////////////////////////////////////////

    function accrualsFor(uint256 amount, uint256 duration, uint256 rate) internal view returns (uint256 accruals) {
        accruals = ((amount * duration * rate) / 365 days).mul(1);
    }

    function accrualsForUp(uint256 amount, uint256 duration, uint256 rate) internal view returns (uint256 accruals) {
        accruals = ((amount * duration * rate) / 365 days).mulUp(1);
    }
}
