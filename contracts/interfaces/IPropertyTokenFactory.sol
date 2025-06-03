// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IPropertyTokenFactory {
    function deployPropertyToken(string memory name, string memory symbol, uint256 initialSupply, address seller, address admin, address paymentToken) external returns (address);
}
