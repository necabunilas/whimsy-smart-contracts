// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

contract MockPropertyTokenAdmin {
    address public signer;
    
    constructor(address _signer) {
        signer = _signer;
    }
    
    function getSigner() external view returns (address) {
        return signer;
    }

    function callContractsBuyTokensFor(uint256, address, uint256) external {
        // dummy implementation
    }
} 