// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.0.0
pragma solidity ^0.8.27;

interface IWhimsyPropertyToken {
    function propertySeller() external returns (address);
    function toggleRequireSignatureOnTransfer() external;
    function toggleTransfers() external;
    function updateSellerAddress(address newSeller) external;
    function mintTokens(uint256 amount) external;
    function reserveTokensFor(address buyer, uint256 amount) external;
    function buyTokensFor(address buyer, uint256 amount) external;
    function cancelReservationFor(address buyer) external;
    function endSale() external;
    function adminTransfer(address from, address to, uint256 amount) external;
    function balanceOf(address account) external returns (uint256);
}
