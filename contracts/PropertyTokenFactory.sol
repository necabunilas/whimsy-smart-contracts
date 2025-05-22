// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;
import "hardhat/console.sol";
import "./PropertyToken.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
// Custom errors
error Unauthorized();

contract PropertyTokenFactory is Ownable {
    event NewProperty(uint256 indexed propertyId, address tokenAddress);

    address public propertyTokenAdminAddress;

    modifier onlyPropertyTokenAdmin() {
        if (msg.sender != propertyTokenAdminAddress) {
            revert Unauthorized();
        }
        _;
    }

    constructor(
        address _owner
    ) Ownable(_owner) {

    }


    function deployPropertyToken(
        string memory name,
        string memory symbol,
        uint256 initialSupply,
        address seller,
        address admin,
        address paymentToken
    ) external onlyPropertyTokenAdmin returns (address) {
        require(seller != address(0), "Factory: zero seller");

        PropertyToken newPropertyToken = new PropertyToken(
            name,
            symbol,
            initialSupply,
            seller,
            admin, // Admin is this contract
            paymentToken  // Use payment token address from constructor
        );
    
        return address(newPropertyToken);
    }

    function setOwner(
        address newOwner
    ) external onlyOwner {
        require(newOwner != address(0), "Factory: zero address");
        _transferOwnership(newOwner);
    }
    
    function setPropertyTokenAdminAddress(
        address newPropertyTokenAdminAddress
    ) external onlyOwner {
        require(newPropertyTokenAdminAddress != address(0), "Factory: zero address");
        propertyTokenAdminAddress = newPropertyTokenAdminAddress;
    }


}
