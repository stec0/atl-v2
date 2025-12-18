// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'openzeppelin-contracts/contracts/token/ERC20/ERC20.sol';
import 'openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol';
import 'openzeppelin-contracts/contracts/token/ERC721/ERC721.sol';

import '../../interfaces/IPool.sol';
import '../../libraries/FixedPointMathLib.sol';
import '../custodian/IPoolCustodian.sol';
import '../roles-manager/Managed.sol';
import './INonStandardRepaymentModule.sol';

/**
 * @title BaseNonStandardRepaymentModule
 * @author Atlendis Labs
 * Contract handling the repayment cases not supported by the pool
 * Such cases can be early repays, partial repays or defaults for example
 * Instances of this contract, when integrated with the pools, will typically
 * interrupt all actions possible on the pool, and accept position NFTs in
 * exchange for partial repayment as well as a debt NFT.
 * Follow up interactions with the debt NFT are not part of this contract scope.
 *
 * Leaves the {withdraw} function not implemented, as its implementation will heavily rely on the
 * business choices made during the compensation process
 */
abstract contract BaseNonStandardRepaymentModule is INonStandardRepaymentModule, Managed, ERC721 {
    using FixedPointMathLib for uint256;
    using SafeERC20 for ERC20;

    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    IPool public POOL;
    ERC20 public TOKEN;

    bool public moduleActive;
    uint256 repaidAmount;
    bytes32 public root;

    mapping(uint256 => uint256) public debts;
    mapping(address => bool) public debtTokenRecipients;

    constructor(
        string memory name,
        string memory symbol,
        address _pool
    ) ERC721(name, symbol) Managed(IPool(_pool).getRolesManager()) {
        POOL = IPool(_pool);
        IPoolCustodian custodian = IPoolCustodian(POOL.CUSTODIAN());
        (address token, ) = custodian.getTokenConfiguration();
        TOKEN = ERC20(token);
    }

    /*//////////////////////////////////////////////////////////////
                                FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc INonStandardRepaymentModule
     */
    function toggleActivateModule() public override onlyGovernance {
        moduleActive = !moduleActive;
        emit ModuleActivated(moduleActive);
    }

    /**
     * @inheritdoc INonStandardRepaymentModule
     */
    function repay(uint256 amount) public {
        if (!rolesManager.isBorrower(msg.sender)) revert NSR_ONLY_BORROWER();
        repaidAmount += amount;

        TOKEN.transferFrom(msg.sender, address(this), amount);
        emit Repaid(amount);
    }

    /**
     * @inheritdoc INonStandardRepaymentModule
     */
    function rescue() public onlyGovernance {
        TOKEN.safeTransfer(msg.sender, TOKEN.balanceOf(address(this)));
    }

    /*//////////////////////////////////////////////////////////////
                          TRANSFER RESTRICTION
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc INonStandardRepaymentModule
     */
    function allowDebtRecipient(address recipient) public onlyGovernance {
        debtTokenRecipients[recipient] = true;
        emit Allowed(recipient);
    }

    /**
     * @inheritdoc INonStandardRepaymentModule
     */
    function disallowDebtRecipient(address recipient) public onlyGovernance {
        debtTokenRecipients[recipient] = false;
        emit Disallowed(recipient);
    }

    /*//////////////////////////////////////////////////////////////
                              MODIFIERS
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Restrict the sender to governance only
     */
    modifier onlyToDebtRecipient(address to) {
        if (!debtTokenRecipients[to]) revert NSR_UNAUTHORIZED_TRANSFER();
        _;
    }

    /**
     * @dev Restrict the sender to governance only
     */
    modifier _onlyActive() {
        if (!moduleActive) revert NSR_WRONG_PHASE();
        _;
    }

    /*//////////////////////////////////////////////////////////////
                              OVERRIDES
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev See {IERC721-transferFrom}.
     */
    function transferFrom(address from, address to, uint256 tokenId) public override onlyToDebtRecipient(to) {
        super.transferFrom(from, to, tokenId);
    }

    /**
     * @dev See {IERC721-safeTransferFrom}.
     */
    function safeTransferFrom(address from, address to, uint256 tokenId) public override onlyToDebtRecipient(to) {
        super.safeTransferFrom(from, to, tokenId, '');
    }

    /**
     * @dev See {IERC721-safeTransferFrom}.
     */
    function safeTransferFrom(
        address from,
        address to,
        uint256 tokenId,
        bytes memory _data
    ) public override onlyToDebtRecipient(to) {
        super.safeTransferFrom(from, to, tokenId, _data);
    }
}
