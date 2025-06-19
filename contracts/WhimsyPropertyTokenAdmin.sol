// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.0.0
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/access/Ownable.sol";
import "./WhimsyPropertyToken.sol";

error OnlyOperators();

contract WhimsyPropertyTokenAdmin is Ownable {
    address public WHIMSY_RECIPIENT_ADDRESS;
    uint256 public WHIMSY_TOKEN_ALLOCATION = 3;
    uint256 public MIN_SELLER_PERCENT = 10;
    uint256 public MAX_SELLER_PERCENT = 30;
    uint256 public MAX_BUYER_PERCENT = 15;
    uint256 public RESERVATION_TIMEOUT = 5 days;

    address public signer;
    bool public supportsPropertyCalls = true;
    address public PROPERTY_MANAGER_ADDRESS;

    uint256 public propertyCounter = 0;
    mapping(address => bool) public operators;
    mapping(uint256 => address) public properties;

    modifier onlyOperators() {
        if (!operators[msg.sender]) {
            revert OnlyOperators();
        }
        _;
    }

    modifier validId(uint256 id) {
        require(id <= propertyCounter, "Invalid Property ID");
        _;
    }

    event PropertyDeployed(
        uint256 id,
        address propertyAddress,
        string name,
        string symbol,
        address seller,
        uint256 saleAmount,
        uint256 pricePerOne
    );

    event NewExternalProperty(uint256 id, address propertyAddress);
    event Clawback(uint256 propertyId, address tokenOwner, uint256 amount);

    constructor(
        address whimsyRecipient,
        address newSigner
    ) Ownable(msg.sender) {
        WHIMSY_RECIPIENT_ADDRESS = whimsyRecipient;
        signer = newSigner;

        operators[msg.sender] = true;
    }

    function setPropertyManagerAddress(address manager) public onlyOwner {
        PROPERTY_MANAGER_ADDRESS = manager;
    }

    function setOperator(address operator, bool enabled) public onlyOwner {
        operators[operator] = enabled;
    }

    function setRecipientAddress(address recipientAddress) public onlyOwner {
        WHIMSY_RECIPIENT_ADDRESS = recipientAddress;
    }

    function setWhimsyTokenAllocation(uint256 amount) public onlyOwner {
        WHIMSY_TOKEN_ALLOCATION = amount;
    }

    function setSellerPct(uint256 min, uint256 max) public onlyOwner {
        MIN_SELLER_PERCENT = min;
        MAX_SELLER_PERCENT = max;
    }

    function setBuyerPct(uint256 max) public onlyOwner {
        MAX_BUYER_PERCENT = max;
    }

    function setReservationTimeout(uint256 timeout) public onlyOwner {
        RESERVATION_TIMEOUT = timeout;
    }

    function setSigner(address newSigner) public onlyOwner {
        signer = newSigner;
    }

    function deployProperty(
        string memory name,
        string memory symbol,
        address paymentToken,
        address seller,
        uint256 initialSupply,
        uint256 saleAmount,
        uint256 pricePerOne
    ) public onlyOperators {
        WhimsyPropertyToken newPropertyToken = new WhimsyPropertyToken(
            name,
            symbol,
            paymentToken,
            PROPERTY_MANAGER_ADDRESS,
            seller,
            initialSupply,
            saleAmount,
            pricePerOne
        );

        properties[propertyCounter] = address(newPropertyToken);
        propertyCounter += 1;

        emit PropertyDeployed(
            propertyCounter - 1,
            address(newPropertyToken),
            name,
            symbol,
            seller,
            saleAmount,
            pricePerOne
        );
    }

    function registerExternalProperty(
        address tokenAddress
    ) external onlyOperators {
        require(tokenAddress != address(0), "Zero Address");

        properties[propertyCounter] = tokenAddress;
        propertyCounter += 1;

        emit NewExternalProperty(propertyCounter - 1, tokenAddress);
    }

    function toggleRequireSignatureOnTransfer(
        uint256 propertyId
    ) public validId(propertyId) onlyOperators {
        WhimsyPropertyToken(properties[propertyId])
            .toggleRequireSignatureOnTransfer();
    }

    function toggleTransfers(
        uint256 propertyId
    ) public validId(propertyId) onlyOperators {
        WhimsyPropertyToken(properties[propertyId]).toggleTransfers();
    }

    function updateSellerAddress(
        uint256 propertyId,
        address newSeller
    ) public validId(propertyId) onlyOwner {
        WhimsyPropertyToken(properties[propertyId]).updateSellerAddress(
            newSeller
        );
    }

    function mintTokens(
        uint256 propertyId,
        uint256 amount
    ) public validId(propertyId) onlyOperators {
        WhimsyPropertyToken(properties[propertyId]).mintTokens(amount);
    }

    function reserveTokens(
        uint256 propertyId,
        address buyer,
        uint256 amount
    ) public validId(propertyId) onlyOperators {
        WhimsyPropertyToken(properties[propertyId]).reserveTokensFor(
            buyer,
            amount
        );
    }

    function buyTokens(
        uint256 propertyId,
        address buyer,
        uint256 amount
    ) public validId(propertyId) onlyOperators {
        WhimsyPropertyToken(properties[propertyId]).buyTokensFor(buyer, amount);
    }

    function cancelReservation(
        uint256 propertyId,
        address buyer
    ) public validId(propertyId) onlyOperators {
        WhimsyPropertyToken(properties[propertyId]).cancelReservationFor(buyer);
    }

    function endSale(
        uint256 propertyId
    ) public validId(propertyId) onlyOperators {
        WhimsyPropertyToken(properties[propertyId]).endSale();
    }

    function clawback(
        uint256 propertyId,
        address tokenOwner
    ) public validId(propertyId) onlyOwner {
        WhimsyPropertyToken property = WhimsyPropertyToken(
            properties[propertyId]
        );
        uint256 balance = property.balanceOf(tokenOwner);

        if (balance > 0) {
            property.adminTransfer(
                tokenOwner,
                WHIMSY_RECIPIENT_ADDRESS,
                balance
            );
            emit Clawback(propertyId, tokenOwner, balance);
        }
    }
}
