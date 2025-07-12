// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./WhimsyPropertyGovernance.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "./interfaces/IWhimsyPropertyManager.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Votes.sol";

contract WhimsyPropertyGovernanceAdmin is Ownable {
    constructor() Ownable(msg.sender) {}

    function deployGovernance(
        string memory _name,
        address _token
    ) public returns (address) {
        WhimsyPropertyGovernance governance = new WhimsyPropertyGovernance(
            _name,
            _token
        );

        return address(governance);
    }
}
