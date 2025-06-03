// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @title Interface for PropertyToken
interface IPropertyToken {
    // Structs
    struct Reservation {
        uint256 amount;
        uint256 timestamp;
    }

    // Events
    event TransfersToggled(bool enabled);
    event SaleParametersUpdated(uint256 tokensForSale, uint256 tokenPrice, uint256 targetSellerOwnership);
    event TokensPurchased(address indexed buyer, uint256 amount);
    event SupplyIncreased(uint256 additionalTokens);
    event SellerAddressUpdated(address indexed oldSeller, address indexed newSeller);
    event Withdrawn(uint256 amount, address to);
    event DisclaimerAgreed(address indexed buyer);
    event RefundIssued(address indexed buyer, uint256 amount);
    event SaleEnded();
    event SignatureTransfer(address indexed from, address indexed to, uint256 amount, bytes32 buffer);
    event ETHWithdrawn(uint256 amount, address to);

    // View functions
    function getSigner() external view returns (address);
    function isSigner(address account) external view returns (bool);
    function paymentToken() external view returns (IERC20);
    function requireSignatureOnTransfer() external view returns (bool);
    function transfersEnabled() external view returns (bool);
    function seller() external view returns (address);
    function admin() external view returns (address);
    function saleEnded() external view returns (bool);
    function tokenPrice() external view returns (uint256);
    function tokensForSale() external view returns (uint256);
    function targetSellerOwnership() external view returns (uint256);
    function totalRaised() external view returns (uint256);
    function totalReserved() external view returns (uint256);
    function paymentTokenDecimals() external view returns (uint8);
    function hasAgreedDisclaimer(address user) external view returns (bool);
    function pendingReservations(address user) external view returns (Reservation memory);
    function getPostMoneyValuation(uint256 preMoneyValuation) external view returns (uint256);
    
    // Admin functions
    function setRequireSignatureOnTransfer(bool isOn) external;
    function setAdmin(address _admin) external;
    function toggleTransfers(bool enabled) external;
    function updateSellerAddress(address newSeller) external;
    function increaseSupply(uint256 amount) external;
    function setSaleParameters(uint256 _tokensForSale, uint256 _tokenPrice, uint256 _targetSellerOwnership) external;
    function agreeDisclaimerFor(address buyer) external;
    function reserveTokensFor(address buyer, uint256 amount) external;
    function cancelReservation(address user) external;
    function endSale() external;
    function buyTokensFor(address buyer, uint256 amountInWei) external;
    function adminTransfer(address from, address to, uint256 amount) external;
    
    // Seller functions
    function withdrawPayment() external;
    function withdrawETH() external;
    
    // Transfer functions
    function signatureTransfer(bytes32 buffer, bytes calldata signature, address to, uint256 amount) external returns (bool);
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}
