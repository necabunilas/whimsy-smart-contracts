// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.0.0
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/access/Ownable.sol";
import "./interfaces/IWhimsyPropertyGovernanceAdmin.sol";

error OnlyOperators();

contract WhimsyPropertyManager is Ownable {
    address public PROPERTY_ADMIN;

    mapping(address => bool) public operators;
    mapping(uint256 => address) public properties;
    mapping(uint256 => address) public propertyGovernance;

    IWhimsyPropertyGovernanceAdmin public governanceAdmin;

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

    function setGovernanceAdmin(address newAdmin) public onlyOwner {
        governanceAdmin = IWhimsyPropertyGovernanceAdmin(newAdmin);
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
        string memory name,
        address propertyAddress
    ) public onlyOperators returns (uint256) {
        uint256 id = propertyCounter;
        address governanceAddress = governanceAdmin.deployGovernance(
            name,
            propertyAddress
        );
        properties[propertyCounter] = address(propertyAddress);
        propertyGovernance[propertyCounter] = address(governanceAddress);

        propertyCounter += 1;

        return id;
    }
}
