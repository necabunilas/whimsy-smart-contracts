// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.0.0
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/access/Ownable.sol";
import "./WhimsyPropertyToken.sol";

contract WhimsyPropertyManager is Ownable {
    address public PROPERTY_ADMIN;

    constructor(address propertyAdmin) Ownable(msg.sender) {
        PROPERTY_ADMIN = propertyAdmin;
    }

    function setPropertyAdmin(address newPropertyAdmin) public onlyOwner {
        PROPERTY_ADMIN = newPropertyAdmin;
    }
}
