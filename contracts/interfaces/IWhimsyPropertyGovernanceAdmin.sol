// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.0.0
pragma solidity ^0.8.27;

interface IWhimsyPropertyGovernanceAdmin {
    function deployGovernance(
        string memory _name,
        address _token
    ) external returns (address);
}
