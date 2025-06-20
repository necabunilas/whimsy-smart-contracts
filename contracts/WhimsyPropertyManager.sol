// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.0.0
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/access/Ownable.sol";
import "./WhimsyPropertyToken.sol";
import "hardhat/console.sol";

error OnlyOperators();

contract WhimsyPropertyManager is Ownable {
    address public PROPERTY_ADMIN;

    mapping(address => bool) public operators;
    mapping(uint256 => address) public properties;
    uint256 public propertyCounter = 0;

    modifier onlyOperators() {
        if (!operators[msg.sender]) {
            revert OnlyOperators();
        }
        _;
    }

    constructor(address propertyAdmin) Ownable(msg.sender) {
        PROPERTY_ADMIN = propertyAdmin;

        operators[msg.sender] = true;
        operators[propertyAdmin] = true;
    }

    function setPropertyAdmin(address newPropertyAdmin) public onlyOwner {
        operators[PROPERTY_ADMIN] = false;
        PROPERTY_ADMIN = newPropertyAdmin;
        operators[newPropertyAdmin] = true;
    }

    function setOperator(address operator, bool enabled) public onlyOwner {
        operators[operator] = enabled;
    }

    function addProperty(
        address propertyAddress
    ) public onlyOperators returns (uint256) {
        uint256 id = propertyCounter;

        properties[propertyCounter] = address(propertyAddress);
        propertyCounter += 1;

        return id;
    }
}
