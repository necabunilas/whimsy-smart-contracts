// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.0.0
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "./interfaces/IWhimsyPropertyTokenAdmin.sol";
import "./interfaces/IWhimsyPropertyManager.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Votes.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Nonces.sol";
import "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "hardhat/console.sol";

error CallerNotSeller();
error CallerNotAdmin();

contract WhimsyPropertyToken is
    ERC20,
    ERC20Permit,
    ERC20Votes,
    ReentrancyGuard
{
    using ECDSA for bytes32;
    using SafeERC20 for IERC20;

    address public propertySeller;
    IERC20 public paymentToken;
    IWhimsyPropertyManager public propertyManager;

    bool public transfersEnabled = false;
    bool public requireSignatureOnTransfer = true;
    mapping(bytes32 => bool) public bufferUsed;

    struct Reservation {
        uint256 amount;
        uint256 reserveDate;
    }

    struct Sale {
        bool isOpen;
        uint256 pricePerOne;
        uint256 saleAmount;
        uint256 targetSellerOwnership;
        uint256 totalRaised;
        uint256 totalTokensSold;
        uint256 totalReserved;
        uint256 totalClaimedFromReservation;
        uint256 totalRemainingTokens;
        mapping(address => Reservation) reservations;
    }

    Sale public currentSale;

    event Deployed(
        string name,
        string symbol,
        address seller,
        uint256 saleAmount,
        uint256 pricePerOne
    );

    event SaleEnded(
        uint256 totalRaised,
        uint256 totalTokensSold,
        uint256 totalRemainingTokens
    );

    event TokensPurchased(address buyer, uint256 amount);
    event WithdrawnPayment(address seller, uint256 amount);
    event TransfersToggled(bool enabled);
    event SupplyIncreased(uint256 amount);

    modifier onlySeller() {
        if (msg.sender != propertySeller) {
            revert CallerNotSeller();
        }
        _;
    }

    modifier onlyAdmin() {
        IWhimsyPropertyTokenAdmin propertyAdmin = IWhimsyPropertyTokenAdmin(
            propertyAdminAddress()
        );

        if (msg.sender != address(propertyAdmin)) {
            revert CallerNotAdmin();
        }
        _;
    }

    constructor(
        string memory name,
        string memory symbol,
        address newPaymentToken,
        address newPropertyManager,
        address seller,
        uint256 initialSupply,
        uint256 saleAmount,
        uint256 pricePerOne
    ) ERC20(name, symbol) ERC20Permit(name) {
        propertySeller = seller;
        propertyManager = IWhimsyPropertyManager(newPropertyManager);
        paymentToken = IERC20(newPaymentToken);

        IWhimsyPropertyTokenAdmin propertyAdmin = IWhimsyPropertyTokenAdmin(
            propertyAdminAddress()
        );

        uint256 whimsyTokenAllocation = (initialSupply *
            propertyAdmin.WHIMSY_TOKEN_ALLOCATION()) / 100;
        uint256 sellerTokenAllocation = initialSupply - whimsyTokenAllocation;

        setSaleParameters(
            initialSupply,
            sellerTokenAllocation,
            saleAmount,
            pricePerOne
        );

        _mint(seller, sellerTokenAllocation);
        _mint(propertyAdmin.WHIMSY_RECIPIENT_ADDRESS(), whimsyTokenAllocation);

        emit Deployed(name, symbol, seller, saleAmount, pricePerOne);
    }

    function decimals() public view override returns (uint8) {
        return IERC20Metadata(address(paymentToken)).decimals();
    }

    function propertyAdminAddress() private view returns (address) {
        return propertyManager.PROPERTY_ADMIN();
    }

    function setSaleParameters(
        uint256 initialSupply,
        uint256 sellerAllocation,
        uint256 saleAmount,
        uint256 pricePerOne
    ) private {
        IWhimsyPropertyTokenAdmin propertyAdmin = IWhimsyPropertyTokenAdmin(
            propertyAdminAddress()
        );

        uint256 sellerOwnership = sellerAllocation - saleAmount;
        uint256 minimumSellerOwnership = (initialSupply *
            propertyAdmin.MIN_SELLER_PERCENT()) / 100;
        uint256 maximumSellerOwnership = (initialSupply *
            propertyAdmin.MAX_SELLER_PERCENT()) / 100;

        require(
            sellerOwnership >= minimumSellerOwnership,
            "Target >= MIN_PERCENT"
        );
        require(
            sellerOwnership <= maximumSellerOwnership,
            "Target <= MAX_PERCENT"
        );
        require(pricePerOne > 0, "Token Price needs to be greater than 0");

        currentSale.pricePerOne = pricePerOne;
        currentSale.isOpen = true;
        currentSale.saleAmount = saleAmount;
        currentSale.targetSellerOwnership = sellerOwnership;
        currentSale.totalRemainingTokens = saleAmount;
    }

    function signer() public view returns (address) {
        IWhimsyPropertyTokenAdmin propertyAdmin = IWhimsyPropertyTokenAdmin(
            propertyAdminAddress()
        );

        return propertyAdmin.signer();
    }

    function toggleRequireSignatureOnTransfer() public onlyAdmin {
        requireSignatureOnTransfer = !requireSignatureOnTransfer;
    }

    function toggleTransfers() public onlyAdmin {
        transfersEnabled = !transfersEnabled;

        emit TransfersToggled(transfersEnabled);
    }

    function updateSellerAddress(address newSeller) public onlyAdmin {
        require(newSeller != address(0), "Zero Address");

        propertySeller = newSeller;
    }

    function mintTokens(uint256 amount) public onlyAdmin {
        require(!currentSale.isOpen, "Sale is still open");

        _mint(propertySeller, amount);
        emit SupplyIncreased(amount);
    }

    function withdrawPayment() public onlySeller {
        require(!currentSale.isOpen, "Sale is still open");
        uint256 remainingPaymentAmount = paymentToken.balanceOf(address(this));

        require(remainingPaymentAmount > 0, "No Payment Amount to withdraw");

        paymentToken.safeTransfer(propertySeller, remainingPaymentAmount);

        emit WithdrawnPayment(propertySeller, remainingPaymentAmount);
    }

    function calculatePaymentCost(
        uint256 amount
    ) public view returns (uint256) {
        return (amount * currentSale.pricePerOne) / (10 ** decimals());
    }

    function reserveTokensFor(address buyer, uint256 amount) public onlyAdmin {
        require(currentSale.isOpen, "Sale has ended");
        require(amount > 0, "Amount should be greater than 0");
        require(buyer != address(0), "Zero Address");
        require(
            currentSale.reservations[buyer].amount == 0,
            "Already Reserved"
        );
        require(
            amount <=
                currentSale.totalRemainingTokens - currentSale.totalReserved,
            "Amount greater than available"
        );

        currentSale.reservations[buyer] = Reservation(amount, block.timestamp);
        currentSale.totalReserved += amount;
    }

    function cancelReservationFor(address buyer) public onlyAdmin {
        IWhimsyPropertyTokenAdmin propertyAdmin = IWhimsyPropertyTokenAdmin(
            propertyAdminAddress()
        );

        require(
            currentSale.reservations[buyer].amount > 0,
            "No Reserved Amount"
        );
        require(
            currentSale.reservations[buyer].reserveDate +
                propertyAdmin.RESERVATION_TIMEOUT() <=
                block.timestamp,
            "Too early for cancellation"
        );

        currentSale.totalReserved -= currentSale.reservations[buyer].amount;
        currentSale.reservations[buyer] = Reservation(0, 0);
    }

    function getReservation(
        address buyer
    ) public view returns (uint256, uint256) {
        return (
            currentSale.reservations[buyer].amount,
            currentSale.reservations[buyer].reserveDate
        );
    }

    function endSale() public onlyAdmin {
        require(currentSale.isOpen, "Sale already ended");

        currentSale.isOpen = false;
        transfersEnabled = true;

        emit SaleEnded(
            currentSale.totalRaised,
            currentSale.totalTokensSold,
            currentSale.totalRemainingTokens
        );
    }

    function buyTokensFor(address buyer, uint256 amount) public onlyAdmin {
        require(currentSale.isOpen, "Sale already ended");
        require(amount > 0, "Amount should be greater than 0");
        require(
            amount <=
                currentSale.totalRemainingTokens - currentSale.totalReserved,
            "Amount greater than available"
        );
        require(buyer != address(0), "Buyer is zero address");

        uint256 reservedAmount = currentSale.reservations[buyer].amount;
        uint256 paymentCost = (amount * currentSale.pricePerOne) /
            (10 ** decimals());

        if (reservedAmount > 0) {
            require(
                amount == reservedAmount,
                "There is a reserved amount. Amount should be the same as reserved amount"
            );

            currentSale.reservations[buyer] = Reservation(0, 0);
            currentSale.totalClaimedFromReservation += reservedAmount;
        } else {
            paymentToken.safeTransferFrom(buyer, address(this), paymentCost);
        }

        currentSale.totalRemainingTokens -= amount;
        currentSale.totalRaised += paymentCost;
        currentSale.totalTokensSold += amount;

        _transfer(propertySeller, buyer, amount);

        if (currentSale.totalRemainingTokens == 0) {
            currentSale.isOpen = false;

            transfersEnabled = true;
            emit SaleEnded(
                currentSale.totalRaised,
                currentSale.totalTokensSold,
                currentSale.totalRemainingTokens
            );
        }

        emit TokensPurchased(buyer, amount);
    }

    function postMoneyValuation(
        uint256 preMoneyValuation
    ) public view returns (uint256) {
        return preMoneyValuation + currentSale.totalRaised;
    }

    function adminTransfer(
        address from,
        address to,
        uint256 amount
    ) public onlyAdmin {
        require(from != address(0), "From Zero Address");
        require(to != address(0), "To Zero Address");

        _transfer(from, to, amount);
    }

    function signatureTransfer(
        bytes32 buffer,
        bytes calldata signature,
        address to,
        uint256 amount
    ) public {
        require(!bufferUsed[buffer], "Buffer Used");
        bufferUsed[buffer] = true;

        bytes32 h = keccak256(abi.encodePacked(buffer, msg.sender, to, amount));
        bytes32 ethSignedMessageHash = MessageHashUtils.toEthSignedMessageHash(
            h
        );
        address recoveredAddress = ethSignedMessageHash.recover(signature);
        require(recoveredAddress == signer(), "Invalid signature");

        _transfer(msg.sender, to, amount);
    }

    function _update(
        address from,
        address to,
        uint256 value
    ) internal override(ERC20, ERC20Votes) {
        _beforeTokenTransfer(from, to, value);

        if (delegates(to) != address(0)) {
            _delegate(to, to);
        }

        super._update(from, to, value);
    }

    function _beforeTokenTransfer(
        address from,
        address to,
        uint256 amount
    ) internal view {
        IWhimsyPropertyTokenAdmin propertyAdmin = IWhimsyPropertyTokenAdmin(
            propertyAdminAddress()
        );

        require(
            transfersEnabled ||
                (!transfersEnabled &&
                    currentSale.isOpen &&
                    from == propertySeller) ||
                from == address(0) ||
                to == address(0),
            "Transfers are disabled"
        );

        if (from != address(0) && to != address(0)) {
            if (from == propertySeller) {
                uint256 afterBalance = balanceOf(propertySeller) - amount;
                require(
                    afterBalance >= currentSale.targetSellerOwnership,
                    "Seller must retain minimum ownership."
                );
            }

            if (to != propertySeller) {
                require(
                    balanceOf(to) + amount <=
                        (totalSupply() * propertyAdmin.MAX_BUYER_PERCENT()) /
                            100,
                    "Buyer exceeds maximum buyer percentage."
                );
            }
        }
    }

    function nonces(
        address owner
    ) public view virtual override(ERC20Permit, Nonces) returns (uint256) {
        return super.nonces(owner);
    }
}
