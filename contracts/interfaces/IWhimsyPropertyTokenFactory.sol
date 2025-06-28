// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.0.0
pragma solidity ^0.8.27;

interface IWhimsyPropertyTokenFactory {
    function deployToken(
        string memory name,
        string memory symbol,
        address newPaymentToken,
        address newPropertyManager,
        address seller,
        uint256 initialSupply,
        uint256 saleAmount,
        uint256 pricePerOne
    ) external returns (address);
}
