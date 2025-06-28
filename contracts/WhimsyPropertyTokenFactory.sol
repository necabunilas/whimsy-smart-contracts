// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.0.0
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/access/Ownable.sol";
import "./WhimsyPropertyToken.sol";

error OnlyOperators();

contract WhimsyPropertyTokenFactory is Ownable {
    mapping(address => bool) public operators;

    modifier onlyOperators() {
        if (!operators[msg.sender]) {
            revert OnlyOperators();
        }
        _;
    }

    constructor(address propertyAdmin) Ownable(msg.sender) {
        operators[propertyAdmin] = true;
    }

    function deployToken(
        string memory name,
        string memory symbol,
        address newPaymentToken,
        address newPropertyManager,
        address seller,
        uint256 initialSupply,
        uint256 saleAmount,
        uint256 pricePerOne
    ) public onlyOperators returns (address) {
        WhimsyPropertyToken newPropertyToken = new WhimsyPropertyToken(
            name,
            symbol,
            newPaymentToken,
            newPropertyManager,
            seller,
            initialSupply,
            saleAmount,
            pricePerOne
        );

        return address(newPropertyToken);
    }

    function setOperator(address operator, bool enabled) public onlyOwner {
        operators[operator] = enabled;
    }
}
