// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.0.0
pragma solidity ^0.8.27;

interface IWhimsyPropertyManager {
    function PROPERTY_ADMIN() external view returns (address);
    function properties(uint256) external view returns (address);
    function propertyGovernance(uint256) external view returns (address);
    function propertyCounter() external view returns (uint256);
    function addProperty(string memory, address) external returns (uint256);
}
