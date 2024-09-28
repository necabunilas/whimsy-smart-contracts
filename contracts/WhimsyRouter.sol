// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/access/Ownable.sol";
import "./WhimsyOffering.sol";
import "./interfaces/IWhimsyOffering.sol";

contract WhimsyRouter is Ownable {
    mapping(uint256 => address) public offeringList;
    uint256 offeringCounter;

    event NewOffering (uint256 indexed offeringId, address offeringAddress);
    event Clawback (uint256 indexed offeringId, address tokenOwner, uint256 amount);

    constructor() Ownable(msg.sender) {}

    function createOffering(
        string memory name,
        string memory symbol,
        uint256 deadline
    ) public onlyOwner {
        offeringCounter += 1;
        WhimsyOffering offering = new WhimsyOffering(name, symbol, deadline);

        offeringList[offeringCounter] = address(offering);

        emit NewOffering(offeringCounter, address(offering));
    }

    function assignClaimList(
        uint256 offeringId,
        address[] calldata claimers,
        uint256[] calldata claimAmounts
    ) public onlyOwner {
        IWhimsyOffering offering = IWhimsyOffering(offeringList[offeringId]);

        offering.assignClaimList(claimers, claimAmounts);
    }

    function clawback(
        uint256 offeringId,
        address tokenOwner
    ) public onlyOwner {
        IWhimsyOffering offering = IWhimsyOffering(offeringList[offeringId]);

        uint256 balance = offering.balanceOf(tokenOwner);

        if (balance > 0) {
            emit Clawback(offeringId, tokenOwner, balance);

            offering.transferFrom(tokenOwner, owner(), balance);
        }
    }
}
