// SPDX-License-Identifier: Unlicensed
pragma solidity ^0.8.20;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

contract WhimsyOffering is ERC20, Ownable {
    mapping(address => uint256) public claimList;
    uint256 claimDeadline;
    uint256 MAX_ALLOWANCE = 10 ** 8;

    constructor(
        string memory name,
        string memory symbol,
        uint256 deadline
    ) ERC20(name, symbol) Ownable(msg.sender) {
        claimDeadline = deadline;
    }

    function decimals() public view virtual override returns (uint8) {
        return 0;
    }

    function assignClaimList(
        address[] calldata claimers,
        uint256[] calldata claimAmounts
    ) public onlyOwner {
        for (uint i; i < claimers.length; i++) {
            address claimer = claimers[i];
            uint256 amount = claimAmounts[i];

            claimList[claimer] = amount;
        }
    }

    function claim() public {
        address claimer = msg.sender;
        uint256 amount = claimList[claimer];

        if (amount > 0 && block.timestamp <= claimDeadline) {
            claimList[claimer] = 0;

            _approve(claimer, owner(), MAX_ALLOWANCE);
            _mint(claimer, amount);
        }
    }
}
