// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.0.0
pragma solidity ^0.8.27;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {ERC20Votes} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Votes.sol";
import {Nonces} from "@openzeppelin/contracts/utils/Nonces.sol";
// Custom errors
error CallerNotSeller();
error CallerNotPlatformAdmin();
error CallerNotAdmin();


// @title Whimsy: Property Token contract 
// @notice Contract to represent ownership of a property and control transfers
contract PropertyToken is ERC20, ERC20Permit, ERC20Votes, ReentrancyGuard {
    using SafeERC20 for IERC20;
    using ECDSA for bytes32;

    /// @notice Token to be used for payments
    IERC20 public immutable paymentToken;

    /// @notice Toggle to require signature from SIGNER_ROLE for transfers
    bool public requireSignatureOnTransfer = true;

    /// @notice Toggle to enable/disable transfers
    bool public transfersEnabled = true;

    /// @notice Prevents replay attacks
    mapping(bytes32 => bool) public bufferUsed;

    // Role addresses
    address public seller;
    address public admin;
    
    bool public saleEnded = false;
    uint256 public tokenPrice;
    uint256 public tokensForSale;
    uint256 public targetSellerOwnership;
    uint256 public totalRaised;
    uint256 public totalReserved;
    uint256 public saleSupplySnapshot;
    uint8 public paymentTokenDecimals;

    uint8 public constant PERCENT_BASE = 100;
    uint8 public constant WHIMSY_PLATFORM_ALLOCATION_PERCENT = 3;
    uint8 public constant SELLER_ALLOCATION_PERCENT =
        PERCENT_BASE - WHIMSY_PLATFORM_ALLOCATION_PERCENT;
    uint8 public constant MIN_SELLER_PERCENT = 10;
    uint8 public constant MAX_SELLER_PERCENT = 30;
    uint8 public constant MAX_BUYER_PERCENT = 15;
    uint256 public constant AGREEMENT_TIMEOUT = 5 days;

    struct Reservation {
        uint256 amount;
        uint256 timestamp;
    }

    mapping(address => bool) public hasAgreedDisclaimer;
    mapping(address => Reservation) public pendingReservations;


    event TransfersToggled(bool enabled);
    event SaleParametersUpdated(
        uint256 tokensForSale,
        uint256 tokenPrice,
        uint256 targetSellerOwnership
    );
    event TokensPurchased(address indexed buyer, uint256 amount);
    event SupplyIncreased(uint256 additionalTokens);
    event SellerAddressUpdated(address oldSeller, address newSeller);
    event Withdrawn(uint256 amount, address to);
    event DisclaimerAgreed(address indexed buyer);
    event RefundIssued(address indexed buyer, uint256 amount);
    event SaleEnded();
    event SignatureTransfer(
        address indexed from,
        address indexed to,
        uint256 amount,
        bytes32 buffer
    );
    event ETHWithdrawn(uint256 amount, address to);

    // --- Modifiers ---
    // @notice Restricts access to seller only
    modifier onlySeller() {
        if (msg.sender != seller) {
            revert CallerNotSeller();
        }
        _;
    }

    // @notice Restricts access to admin only
    modifier onlyAdmin() {
        if (msg.sender != admin) {
            revert CallerNotAdmin();
        }
        _;
    }

    constructor(
        string memory name_,
        string memory symbol_,
        uint256 initialSupply_,
        address seller_,
        address admin_,
        address paymentTokenAddress
    ) ERC20(name_, symbol_) ERC20Permit(name_) {
        require(seller_ != address(0), "Invalid seller");
        require(admin_ != address(0), "Invalid admin");

        /// @dev this checks if the payment token is valid
        try IERC20(paymentTokenAddress).totalSupply() returns (uint256) {
            try IERC20(paymentTokenAddress).balanceOf(address(this)) returns (uint256) {} 
            catch {
                revert("Invalid payment token");
            }
        } catch {
            revert("Invalid payment token");
        }

        seller = seller_;
        admin = admin_;
        paymentToken = IERC20(paymentTokenAddress);
        paymentTokenDecimals = IERC20Metadata(paymentTokenAddress).decimals();
        
        // mint the initial split
        uint256 platformAlloc = (initialSupply_ * WHIMSY_PLATFORM_ALLOCATION_PERCENT) / PERCENT_BASE;
        uint256 sellerAlloc = initialSupply_ - platformAlloc;
        _mint(seller_, sellerAlloc);
        _mint(admin, platformAlloc);
    }

    /// @notice Util function that returns the signer address from the factory
    /// @dev the signer address is the same for all property tokens under the same factory
    function getSigner() public view returns (address) {
        return IPropertyTokenAdminPartial(admin).getSigner();
    }

    /// @notice Returns true if the address is the signer
    function isSigner(address account) public view returns (bool) {
        return account == getSigner();
    }

    /// @notice Returns the number of decimals of the payment token
    function decimals() public view override returns (uint8) {
        return paymentTokenDecimals;
    }


    /// @notice Lets admin set the requireSignatureOnTransfer flag
    /// @param isOn Whether requireSignatureOnTransfer is enabled   
    function setRequireSignatureOnTransfer(bool isOn) external onlyAdmin {
        requireSignatureOnTransfer = isOn;
    }

    /// @notice Lets admin set the admin address while ensuring that the change doesn't break the contract
    /// @param _admin The new admin address
    function setAdmin(address _admin) external onlyAdmin {
        require(_admin != address(0), "Admin cannot be zero address");

        /// @dev this check is to ensure that the transfers dont break by accident
        if(requireSignatureOnTransfer) {
            try IPropertyTokenAdminPartial(_admin).getSigner() {
                // Success case - do nothing
            } catch {
                revert("Admin requires getSigner method. Set requireSignatureOnTransfer to false to disable requirement.");
            }
        } 

        if(!saleEnded) {
            try IPropertyTokenAdminPartial(_admin).callContractsBuyTokensFor(0, address(0), 0) {
                // Success case - do nothing
            } catch {
                revert("Admin requires callContractsBuyTokensFor method. Set saleEnded to true to disable requirement.");
            }
        }
        admin = _admin;
    }

    /// @notice Lets admin toggle transfers
    /// @param enabled Whether transfers are enabled
    function toggleTransfers(bool enabled) external onlyAdmin {
        transfersEnabled = enabled;
        emit TransfersToggled(enabled);
    }

    /// @notice Lets admin update the seller address
    /// @param newSeller The new seller address
    function updateSellerAddress(address newSeller) external onlyAdmin {
        require(newSeller != address(0), "Invalid seller");
        address oldSeller = seller;
        seller = newSeller;
        emit SellerAddressUpdated(oldSeller, newSeller);
    }

    /// @notice Lets admin increase the supply of the tokens when tokens for sale sellout
    /// @param amount The amount of tokens to increase the supply by
    function increaseSupply(uint256 amount) external onlyAdmin {
        require(tokensForSale == 0, "Can't mint during sale");
        _mint(seller, amount);
        emit SupplyIncreased(amount);
    }

    /// @notice Lets admin withdraw the payment token to the seller address
    function withdrawPayment() external onlySeller nonReentrant {
        require(saleEnded, "Cannot withdraw during sale");
        uint256 bal = paymentToken.balanceOf(address(this));
        require(bal > 0, "No funds to withdraw");
        paymentToken.safeTransfer(seller, bal);
        emit Withdrawn(bal, seller);
    }

    /// @notice Sets the sale parameters for the initial sale
    /// @param _tokensForSale The number of tokens for sale
    /// @param _tokenPrice The price of the token in wei
    /// @param _targetSellerOwnership The target seller ownership in percent
    function setSaleParameters(
        uint256 _tokensForSale,
        uint256 _tokenPrice,
        uint256 _targetSellerOwnership
    ) external onlyAdmin  {
        require(_tokenPrice > 0, "Token price > 0");

        uint256 currentTotal = totalSupply();
        saleSupplySnapshot = currentTotal;

        require(
            _targetSellerOwnership >=
                (currentTotal * MIN_SELLER_PERCENT) / PERCENT_BASE,
            "Target >= 10%"
        );
        require(
            _targetSellerOwnership <=
                (currentTotal * MAX_SELLER_PERCENT) / PERCENT_BASE,
            "Target <= 30%"
        );
        require(balanceOf(seller) >= _tokensForSale, "Seller balance must be >= tokens for sale.");
        require(
            balanceOf(seller) - _tokensForSale == _targetSellerOwnership,
            "Invalid sale/target split."
        );

        tokensForSale = _tokensForSale;
        tokenPrice = _tokenPrice;
        targetSellerOwnership = _targetSellerOwnership;

        emit SaleParametersUpdated(
            _tokensForSale,
            _tokenPrice,
            _targetSellerOwnership
        );
    }


    /// @notice Lets admin agree to the disclaimer for a buyer. This is part of the initial sale process
    /// @param buyer address to agree to the disclaimer for
    function agreeDisclaimerFor(address buyer) external onlyAdmin {
        require(buyer != address(0), "agreeDisclaimerFor: buyer is zero address");
        hasAgreedDisclaimer[buyer] = true;

        emit DisclaimerAgreed(buyer);
    }

    /// @notice Lets admin reserves tokens for a buyer during the initial sale process
    /// @dev this function is only callable by the admin because we take payment from a third party
    /// @param buyer address to reserve tokens for
    /// @param amount amount of tokens to reserve
    function reserveTokensFor(
        address buyer,
        uint256 amount
    ) external onlyAdmin {
        require(amount > 0, "reserveTokensFor: Amount > 0");
        require(pendingReservations[buyer].amount == 0, "reserveTokensFor: Already reserved");
        require(amount <= tokensForSale - totalReserved, "reserveTokensFor: Exceeds sale");
        require(buyer != address(0), "reserveTokensFor: buyer is zero address");
        /// @dev pull paymentToken in advance
        uint256 cost = (amount * tokenPrice) / (10 ** decimals());
        paymentToken.safeTransferFrom(buyer, address(this), cost);

        pendingReservations[buyer] = Reservation(amount, block.timestamp);
        totalReserved += amount;
    }

    /// @notice Cancel a user's reservation and returns their payment tokens
    /// @notice Cannot be canceled if the user has already agreed to the disclaimer
    /// @param user address to be refunded
    function cancelReservation(
        address user
    ) external onlyAdmin  nonReentrant {
        Reservation memory reservation = pendingReservations[user];
        require(
            block.timestamp >= reservation.timestamp + AGREEMENT_TIMEOUT,
            "Too early"
        );
        require(reservation.amount > 0, "No reservation");
        require(!hasAgreedDisclaimer[user], "Already agreed");

        totalReserved -= reservation.amount;
        delete pendingReservations[user];

        uint256 cost = (reservation.amount * tokenPrice) / (10 ** decimals());
        paymentToken.safeTransfer(user, cost);
        emit RefundIssued(user, reservation.amount);
    }

    /// @notice this function is used to end the sale early
    function endSale() external onlyAdmin  {
        require(!saleEnded, "Sale already ended");
        saleEnded = true;
        emit SaleEnded();
    }

    /// @notice this function is used by the admin contract to buy tokens for a buyer 
    /// @dev this function is only callable by the admin because we take payment from a third party
    /// @dev the amount should be in wei
    /// @param buyer The address of the buyer
    /// @param amountInWei The amount of tokens in wei
    function buyTokensFor(
        address buyer,
        uint256 amountInWei
    ) external nonReentrant  onlyAdmin {
        require(!saleEnded, "buyTokensFor: Sale has ended.");
        require(hasAgreedDisclaimer[buyer], "buyTokensFor: Has not agreed to disclaimer.");
        require(amountInWei > 0, "buyTokensFor: Amount should be > 0.");
        require(buyer != address(0), "buyTokensFor: agreeDisclaimerFor: buyer is zero address");

        uint256 cost = (amountInWei * tokenPrice) / (10 ** decimals());

        Reservation memory reservation = pendingReservations[buyer];
        if (reservation.amount > 0) {
            require(amountInWei == reservation.amount, "Must buy reserved");

            totalReserved -= amountInWei;
            delete pendingReservations[buyer];
            // cost already paid in reserveTokensFor
        } else {
            require(amountInWei <= tokensForSale - totalReserved, "Exceeds sale");
            paymentToken.safeTransferFrom(buyer, address(this), cost);
        }

        tokensForSale -= amountInWei;
        totalRaised += cost;

        if(tokensForSale == 0) {
            saleEnded = true;
            emit SaleEnded();
        }

        _transfer(seller, buyer, amountInWei);
        emit TokensPurchased(buyer, amountInWei);
    }

    /// @notice this returns the preMoneyValuation + totalRaised
    /// @param preMoneyValuation The preMoneyValuation of the property
    /// @return The postMoneyValuation of the property
    function getPostMoneyValuation(
        uint256 preMoneyValuation
    ) external view returns (uint256) {
        return preMoneyValuation + totalRaised;
    }

    /// @notice this function is an override of most checks for the admin to transfer tokens
    /// @dev this function is only callable by the admin
    /// @param from The address to transfer from
    /// @param to The address to transfer to
    /// @param amount The amount to transfer
    function adminTransfer(
        address from,
        address to,
        uint256 amount
    ) external onlyAdmin  {
        require(from != address(0), "operatorTransfer: from zero address");
        require(to != address(0), "operatorTransfer: to zero address");
        _transfer(from, to, amount);
    }

    /// @notice Override for update token balances function
    /// @dev this is the new recommended way to override the transfer function 
    /// @param from address of the sender
    /// @param to address of the receiver
    /// @param value amount of tokens to transfer in wei
    function _update(
        address from,
        address to,
        uint256 value
    ) internal override(ERC20, ERC20Votes) {
        _beforeTokenTransfer(from, to, value);
        super._update(from, to, value);
    }

    /// @notice Checks for balance requirements
    /// @param from address of the sender
    /// @param to address of the receiver
    /// @param amount amount of tokens to transfer in wei
    function _beforeTokenTransfer(
        address from,
        address to,
        uint256 amount
    ) internal view {
        /// @dev this makes sure transfersEnabled doesnt affect mint or burn
        require(
            transfersEnabled || from == address(0) || to == address(0),
            "Transfers are disabled"
        );

        if (from != address(0) && to != address(0)) {
            if (from == seller) {
                uint256 afterBalance = balanceOf(seller) - amount;
                require(
                    afterBalance >= targetSellerOwnership,
                    "Seller must retain minimum ownership"
                );
            }

            if (to != seller) {
                uint256 snapshot = saleSupplySnapshot == 0
                    ? totalSupply()
                    : saleSupplySnapshot;
                require(
                    balanceOf(to) + amount <=
                        (snapshot * MAX_BUYER_PERCENT) / PERCENT_BASE,
                    "Buyer exceeds 15% cap"
                );
            } 
        } 
    }

    /// @notice This function can only ever deposit to the seller address
    function withdrawETH() external onlySeller {
        uint256 bal = address(this).balance;
        require(bal > 0, "No ETH to withdraw");
        (bool success, ) = payable(seller).call{value: bal}("");
        require(success, "ETH transfer failed");
        emit ETHWithdrawn(bal, seller);
    }

    /// @notice Makes sure transfers are made through the platform only
    /// @dev This function is redundant if requireSignatureOnTransfer is false
    /// @param buffer The buffer from the platform that prevents replay attacks
    /// @param signature The signature of the signer
    /// @param to The address to transfer to
    /// @param amount The amount to transfer
    /// @return true if the transfer is successful
    function signatureTransfer(
        bytes32 buffer,
        bytes calldata signature,
        address to,
        uint256 amount
    ) external  returns (bool) {
        /// @dev prevent replay attacks
        require(!bufferUsed[buffer], "Buffer replay");
        bufferUsed[buffer] = true;
    
        bytes32 h = keccak256(abi.encodePacked(buffer, msg.sender, to, amount));
        bytes32 ethSignedMessageHash = MessageHashUtils.toEthSignedMessageHash(h);
        address recoveredAddress = ethSignedMessageHash.recover(signature);
        require(recoveredAddress == getSigner(), "Invalid signature");
        
        _transfer(msg.sender, to, amount);
        emit SignatureTransfer(msg.sender, to, amount, buffer);
        return true;
    }

    /// @notice transfer is overwritten to add checks exclusive to transfers
    /// @param to address of the receiver
    /// @param amount amount of tokens to transfer in wei
    function transfer(
        address to,
        uint256 amount
    ) public override returns (bool) {
        if (requireSignatureOnTransfer) revert("Direct transfers disabled");
        return super.transfer(to, amount);
    }

    /// @notice transferFrom is overwritten to add checks exclusive to transfers
    /// @param from address of the sender
    /// @param to address of the receiver
    /// @param amount amount of tokens to transfer in wei
    function transferFrom(
        address from,
        address to,
        uint256 amount
    ) public override returns (bool) {
        if (requireSignatureOnTransfer) revert("Direct transfers disabled");
        return super.transferFrom(from, to, amount);
    }

    function nonces(address owner) public view virtual override(ERC20Permit, Nonces) returns (uint256) {
        return super.nonces(owner);
    }

    receive() external payable {
        revert("ETH not accepted");
    }

    fallback() external payable {
        revert("ETH not accepted");
    }
}

// Partial Interface for PropertyTokenAdmin
interface IPropertyTokenAdminPartial {
    function getSigner() external view returns (address);
    function callContractsBuyTokensFor(uint256 propertyId, address buyer, uint256 amount) external;
    function supportsInterface(bytes4 interfaceId) external view returns (bool);
    function callContractsPause(uint256 propertyId) external;
    function callContractsUnpause(uint256 propertyId) external;
    function callContractsSetRequireSignatureOnTransfer(uint256 propertyId, bool isOn) external;
    function callContractsSetAdmin(uint256 propertyId, address _admin) external;
    function callContractsToggleTransfers(uint256 propertyId, bool enabled) external;
    function callContractsUpdateSellerAddress(uint256 propertyId, address newSeller) external;
    function callContractsIncreaseSupply(uint256 propertyId, uint256 amount) external;
    function callContractsWithdrawPayment(uint256 propertyId) external;
    function callContractsSetSaleParameters(
        uint256 propertyId,
        uint256 _tokensForSale,
        uint256 _tokenPrice,
        uint256 _targetSellerOwnership
    ) external;
    function callContractsAgreeDisclaimerFor(uint256 propertyId, address buyer) external;
    function callContractsReserveTokensFor(
        uint256 propertyId,
        address buyer,
        uint256 amount
    ) external;
    function callContractsRefundUnagreedBuyer(uint256 propertyId, address buyer) external;
    function callContractsEndSaleEarly(uint256 propertyId) external;
    function callContractsAdminTransfer(
        uint256 propertyId,
        address from,
        address to,
        uint256 amount
    ) external;
    function callContractsWithdrawETH(uint256 propertyId) external;
}
