// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @title Whimsy: Property Token Interface
interface IPropertyToken {
    /*//////////////////////////////////////////////////////////////
                               VIEWS
    //////////////////////////////////////////////////////////////*/
    
    /// @notice The ERC20 token to be used for buying property tokens
    /// @return this returns the interface to be able to call the ERC20 methods
    function paymentToken() external view returns (IERC20);
    
    /// @notice Toggle to require signature from SIGNER_ROLE for transfers
    /// @dev this is added to give the contract an option to be separated from whimsy
    /// @return true if signature is required, false otherwise
    function requireSignatureOnTransfer() external view returns (bool);

    /// @notice Toggle to enable/disable transfers
    /// @return true if transfers are enabled, false otherwise
    function transfersEnabled() external view returns (bool);

    /// @notice Get the seller address
    /// @return address of the seller
    function seller() external view returns (address);
    
    /// @notice Get the factory contract address
    /// @return address of the factory
    function factory() external view returns (address);
    
    /// @notice Get the admin address
    /// @return address of the admin
    function admin() external view returns (address);

    function saleEnded() external view returns (bool);
    function tokenPrice() external view returns (uint256);
    function tokensForSale() external view returns (uint256);
    function targetSellerOwnership() external view returns (uint256);
    function totalRaised() external view returns (uint256);
    function totalReserved() external view returns (uint256);
    function saleSupplySnapshot() external view returns (uint256);
    function paymentTokenDecimals() external view returns (uint8);

    // --- Sale ---
    function setSaleParameters(
        uint256 tokensForSale,
        uint256 tokenPrice,
        uint256 targetSellerOwnership
    ) external;
    function setSigner(address assignedSigner) external; 
    function buyTokensFor(address buyer, uint256 amount) external payable;
    function increaseSupply(uint256 additionalTokens) external;
    function updateSellerAddress(address newSeller) external;
    function getPostMoneyValuation(uint256 preMoneyValuation) external view returns (uint256);
    function pause() external;
    function unpause() external;
    function toggleTransfers(bool enabled) external;
    function setOperator(address newOperator) external;
    function withdrawPayment() external;
    function setWhimsy(address newWhimsy) external;
    function endSaleEarly() external;

    // --- Disclaimer / Reservation ---
    function agreeDisclaimer() external;
    function agreeDisclaimerFor(address buyer) external;
    function reserveTokensFor(address buyer, uint256 amount) external payable;
    function refundUnagreedBuyer(address buyer) external;

    // --- Governance ---
    function createProposal(string calldata description) external;
    function voteFor(address voter, uint256 proposalId, bool support) external;
    function finalizeProposal(uint256 proposalId) external;
    function getProposal(uint256 proposalId) external view returns (
        string memory description,
        uint256 yesVotes,
        uint256 noVotes,
        bool finalized
    );
    function proposalsLength() external view returns (uint256);

    // --- Voting Power ---
    function balanceOf(address account) external view returns (uint256);

    function owner() external view returns (address);
    function transferOwnership(address newOwner) external;

    function name() external view returns (string memory);
    function symbol() external view returns (string memory);
    function decimals() external view returns (uint8);
    function totalSupply() external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
    function allowance(address owner, address spender) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function paused() external view returns (bool);
    function adminTransfer(address from, address to, uint256 amount) external;
    function cancelReservation(address user) external;
    function endSale() external;
}
