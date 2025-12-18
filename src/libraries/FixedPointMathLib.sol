// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import {FixedPointMathLib as SolmateFixedPointMathLib} from 'solmate/utils/FixedPointMathLib.sol';

/**
 * @title FixedPointMathLib library
 * @author Atlendis Labs
 * @dev Overlay over Solmate FixedPointMathLib
 *      Results of multiplications and divisions are always rounded down
 */
library FixedPointMathLib {
    using SolmateFixedPointMathLib for uint256;

    struct LibStorage {
        uint256 denominator;
    }

    /**
     * @notice Access the library internal storage
     */
    function libStorage() internal pure returns (LibStorage storage ls) {
        bytes32 position = keccak256('diamond.standard.library.storage');
        assembly {
            ls.slot := position
        }
    }

    /**
     * @notice Set the denominator in storage
     */
    function setDenominator(uint256 denominator) internal {
        LibStorage storage ls = libStorage();
        ls.denominator = denominator;
    }

    /**
     * @notice Multiply with the desired denominator
     * @dev Rounds the result down by default
     */
    function mul(uint256 x, uint256 y, uint256 denominator) internal pure returns (uint256) {
        return mulDown(x, y, denominator);
    }

    /**
     * @notice Multiply with the library denominator
     * @dev Rounds the result down by default
     */
    function mul(uint256 x, uint256 y) internal view returns (uint256) {
        return mulDown(x, y);
    }

    /**
     * @notice Multiply with the desired denominator and round the result down
     */
    function mulDown(uint256 x, uint256 y, uint256 denominator) internal pure returns (uint256) {
        return x.mulDivDown(y, denominator);
    }

    /**
     * @notice Multiply with the default denominator and round the result down
     */
    function mulDown(uint256 x, uint256 y) internal view returns (uint256) {
        return x.mulDivDown(y, libStorage().denominator);
    }

    /**
     * @notice Multiply with the desired denominator and round the result up
     */
    function mulUp(uint256 x, uint256 y, uint256 denominator) internal pure returns (uint256) {
        return x.mulDivUp(y, denominator);
    }

    /**
     * @notice Multiply with the default denominator and round the result up
     */
    function mulUp(uint256 x, uint256 y) internal view returns (uint256) {
        return x.mulDivUp(y, libStorage().denominator);
    }

    /**
     * @notice Divide with the desired denominator
     * @dev Rounds the result down by default
     */
    function div(uint256 x, uint256 y, uint256 denominator) internal pure returns (uint256) {
        return divDown(x, y, denominator);
    }

    /**
     * @notice Divide with the default denominator
     * @dev Rounds the result down by default
     */
    function div(uint256 x, uint256 y) internal view returns (uint256) {
        return divDown(x, y);
    }

    /**
     * @notice Divide with the desired denominator and round the result down
     */
    function divDown(uint256 x, uint256 y, uint256 denominator) internal pure returns (uint256) {
        return x.mulDivDown(denominator, y);
    }

    /**
     * @notice Divide with the default denominator and round the result down
     */
    function divDown(uint256 x, uint256 y) internal view returns (uint256) {
        return x.mulDivDown(libStorage().denominator, y);
    }

    /**
     * @notice Divide with the desired denominator and round the result up
     */
    function divUp(uint256 x, uint256 y, uint256 denominator) internal pure returns (uint256) {
        return x.mulDivUp(denominator, y);
    }

    /**
     * @notice Divide with the default denominator and round the result up
     */
    function divUp(uint256 x, uint256 y) internal view returns (uint256) {
        return x.mulDivUp(libStorage().denominator, y);
    }
}
