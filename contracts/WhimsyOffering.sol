// SPDX-License-Identifier: Unlicensed
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

error TransferDisabled();
error BufferUsed();
error SignatureInvalid();

contract WhimsyOffering is ERC20, Ownable {
    mapping(address => uint256) public claimList;
    mapping(bytes32 => bool) private bufferList;
    bool public requireSignatureOnTransfer = true;
    address private signer;

    modifier validBuffer(bytes32 buffer) {
        if (bufferList[buffer]) revert BufferUsed();
        _;
    }

    constructor(
        string memory name,
        string memory symbol,
        address assignedSigner
    ) ERC20(name, symbol) Ownable(msg.sender) {
        signer = assignedSigner;
    }

    function setSigner(address assignedSigner) public onlyOwner {
        signer = assignedSigner;
    }

    function setRequireSignatureOnTransfer(bool isRequire) public onlyOwner {
        requireSignatureOnTransfer = isRequire;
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

    function _claimAssignedToken(address claimer) internal {
        uint256 amount = claimList[claimer];

        if (amount > 0) {
            claimList[claimer] = 0;

            _mint(claimer, amount);
        }
    }

    function claim() public {
        _claimAssignedToken(msg.sender);
    }

    function operatorClaim(address claimer) public onlyOwner {
        _claimAssignedToken(claimer);
    }

    function operatorTransfer(
        address from,
        address to,
        uint256 value
    ) public onlyOwner {
        _transfer(from, to, value);
    }

    function signatureTransfer(
        bytes32 buffer,
        bytes calldata signature,
        address to,
        uint256 value
    ) public {
        bytes32 hash = keccak256(
            abi.encodePacked(buffer, msg.sender, to, value)
        );
        _ecdsaSignature(signature, hash);
        super.transfer(to, value);
    }

    function _ecdsaSignature(
        bytes calldata signature,
        bytes32 hash
    ) private view {
        bytes32 message = MessageHashUtils.toEthSignedMessageHash(hash);
        address receivedAddress = ECDSA.recover(message, signature);

        if (receivedAddress == address(0) || receivedAddress != signer)
            revert SignatureInvalid();
    }

    function transferFrom(
        address from,
        address to,
        uint256 value
    ) public override returns (bool) {
        if (requireSignatureOnTransfer) revert TransferDisabled();

        return super.transferFrom(from, to, value);
    }

    function transfer(
        address to,
        uint256 value
    ) public override returns (bool) {
        if (requireSignatureOnTransfer) revert TransferDisabled();

        return super.transfer(to, value);
    }
}
