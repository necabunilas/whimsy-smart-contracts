// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/access/Ownable.sol";
import "./WhimsyOffering.sol";
import "./interfaces/IWhimsyOffering.sol";

error NotOperator();

contract WhimsyRouter is Ownable {
    mapping(uint256 => address) public offeringList;
    mapping(address => bool) public operatorList;
    mapping(bytes32 => bool) private bufferList;

    address private signer;
    uint256 offeringCounter;

    event NewOffering(uint256 indexed offeringId, address offeringAddress);
    event Clawback(
        uint256 indexed offeringId,
        address tokenOwner,
        uint256 amount
    );
    event OperatorUpdate(address indexed operator, bool isAssigned);

    modifier onlyOperator() {
        if (!operatorList[msg.sender]) revert NotOperator();
        _;
    }

    constructor() Ownable(msg.sender) {}

    function setSigner(address assignedSigner) public onlyOwner {
        signer = assignedSigner;
    }

    function setOfferingSigner(
        uint256 offeringId,
        address assignedSigner
    ) public onlyOwner {
        IWhimsyOffering offering = IWhimsyOffering(offeringList[offeringId]);

        offering.setSigner(assignedSigner);
    }

    function assignOperator(
        address operator,
        bool isAssigned
    ) public onlyOwner {
        operatorList[operator] = isAssigned;

        emit OperatorUpdate(operator, isAssigned);
    }

    function createOffering(
        string memory name,
        string memory symbol
    ) public onlyOperator {
        offeringCounter += 1;
        WhimsyOffering offering = new WhimsyOffering(name, symbol, signer);

        offeringList[offeringCounter] = address(offering);

        emit NewOffering(offeringCounter, address(offering));
    }

    function assignClaimList(
        uint256 offeringId,
        address[] calldata claimers,
        uint256[] calldata claimAmounts
    ) public onlyOperator {
        IWhimsyOffering offering = IWhimsyOffering(offeringList[offeringId]);

        offering.assignClaimList(claimers, claimAmounts);
    }

    function claimable(
        uint256 offeringId
    ) public view returns (uint256) {
        IWhimsyOffering offering = IWhimsyOffering(offeringList[offeringId]);

        return offering.claimList(msg.sender);
    }

    function clawback(
        uint256 offeringId,
        address tokenOwner
    ) public onlyOperator {
        IWhimsyOffering offering = IWhimsyOffering(offeringList[offeringId]);

        uint256 balance = offering.balanceOf(tokenOwner);

        if (balance > 0) {
            emit Clawback(offeringId, tokenOwner, balance);

            offering.operatorTransfer(tokenOwner, owner(), balance);
        }
    }

    function transfer(
        uint256 offeringId,
        address from,
        address to,
        uint256 value
    ) public onlyOperator {
        IWhimsyOffering offering = IWhimsyOffering(offeringList[offeringId]);

        offering.operatorTransfer(from, to, value);
    }

    function claim(uint256 offeringId, address claimer) public onlyOperator {
        IWhimsyOffering offering = IWhimsyOffering(offeringList[offeringId]);

        offering.operatorClaim(claimer);
    }
}
