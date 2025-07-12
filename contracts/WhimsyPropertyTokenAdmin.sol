// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.0.0
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/access/Ownable.sol";
import "./interfaces/IWhimsyPropertyManager.sol";
import "./interfaces/IWhimsyPropertyTokenFactory.sol";

import "./interfaces/IWhimsyPropertyToken.sol";
import "hardhat/console.sol";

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
    IWhimsyPropertyManager public propertyManager;
    IWhimsyPropertyTokenFactory public tokenFactory;
    mapping(address => bool) public operators;

    modifier onlyOperators() {
        if (!operators[msg.sender]) {
            revert OnlyOperators();
        }
        _;
    }

    modifier validId(uint256 id) {
        require(id <= propertyManager.propertyCounter(), "Invalid Property ID");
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

    function setTokenFactory(address factory) public onlyOwner {
        tokenFactory = IWhimsyPropertyTokenFactory(factory);
    }

    function setPropertyManagerAddress(address manager) public onlyOwner {
        propertyManager = IWhimsyPropertyManager(manager);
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
        address newPropertyToken = tokenFactory.deployToken(
            name,
            symbol,
            paymentToken,
            address(propertyManager),
            seller,
            initialSupply,
            saleAmount,
            pricePerOne
        );

        uint256 id = propertyManager.addProperty(name, newPropertyToken);

        emit PropertyDeployed(
            id,
            newPropertyToken,
            name,
            symbol,
            seller,
            saleAmount,
            pricePerOne
        );
    }

    function registerExternalProperty(
        string memory name,
        address tokenAddress
    ) external onlyOperators {
        require(tokenAddress != address(0), "Zero Address");

        uint256 id = propertyManager.addProperty(name, tokenAddress);

        emit NewExternalProperty(id, tokenAddress);
    }

    function toggleRequireSignatureOnTransfer(
        uint256 propertyId
    ) public validId(propertyId) onlyOperators {
        IWhimsyPropertyToken(propertyManager.properties(propertyId))
            .toggleRequireSignatureOnTransfer();
    }

    function toggleTransfers(
        uint256 propertyId
    ) public validId(propertyId) onlyOperators {
        IWhimsyPropertyToken(propertyManager.properties(propertyId))
            .toggleTransfers();
    }

    function updateSellerAddress(
        uint256 propertyId,
        address newSeller
    ) public validId(propertyId) onlyOwner {
        IWhimsyPropertyToken(propertyManager.properties(propertyId))
            .updateSellerAddress(newSeller);
    }

    function mintTokens(
        uint256 propertyId,
        uint256 amount
    ) public validId(propertyId) onlyOperators {
        IWhimsyPropertyToken(propertyManager.properties(propertyId)).mintTokens(
            amount
        );
    }

    function reserveTokens(
        uint256 propertyId,
        address buyer,
        uint256 amount
    ) public validId(propertyId) onlyOperators {
        IWhimsyPropertyToken(propertyManager.properties(propertyId))
            .reserveTokensFor(buyer, amount);
    }

    function buyTokens(
        uint256 propertyId,
        address buyer,
        uint256 amount
    ) public validId(propertyId) onlyOperators {
        IWhimsyPropertyToken(propertyManager.properties(propertyId))
            .buyTokensFor(buyer, amount);
    }

    function cancelReservation(
        uint256 propertyId,
        address buyer
    ) public validId(propertyId) onlyOperators {
        IWhimsyPropertyToken(propertyManager.properties(propertyId))
            .cancelReservationFor(buyer);
    }

    function endSale(
        uint256 propertyId
    ) public validId(propertyId) onlyOperators {
        IWhimsyPropertyToken(propertyManager.properties(propertyId)).endSale();
    }

    function clawback(
        uint256 propertyId,
        address tokenOwner
    ) public validId(propertyId) onlyOwner {
        IWhimsyPropertyToken property = IWhimsyPropertyToken(
            propertyManager.properties(propertyId)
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

    function properties(uint256 propertyId) public view returns (address) {
        return propertyManager.properties(propertyId);
    }
}
