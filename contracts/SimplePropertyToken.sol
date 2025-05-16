// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC20Pausable} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Pausable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";

// Custom errors
error CallerNotSeller();
error CallerNotPlatformAdmin();
error CallerNotAdmin();

// @title Simple Property Token contract 
// @notice Simplified contract to represent ownership of a property
contract SimplePropertyToken is ERC20, ERC20Pausable, ReentrancyGuard {
    using SafeERC20 for IERC20;
    using ECDSA for bytes32;

    /// @notice Token to be used for payments
    IERC20 public immutable paymentToken;

    /// @notice Toggle to require signature for transfers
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
    uint8 public constant SELLER_ALLOCATION_PERCENT = PERCENT_BASE - WHIMSY_PLATFORM_ALLOCATION_PERCENT;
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
    event SaleParametersUpdated(uint256 tokensForSale, uint256 tokenPrice, uint256 targetSellerOwnership);
    event TokensPurchased(address indexed buyer, uint256 amount);
    event SupplyIncreased(uint256 additionalTokens);
    event SellerAddressUpdated(address oldSeller, address newSeller);
    event Withdrawn(uint256 amount, address to);
    event DisclaimerAgreed(address indexed buyer);
    event RefundIssued(address indexed buyer, uint256 amount);
    event SaleEnded();
    event SignatureTransfer(address indexed from, address indexed to, uint256 amount, bytes32 buffer);
    event ETHWithdrawn(uint256 amount, address to);

    // --- Modifiers ---
    modifier onlySeller() {
        if (msg.sender != seller) {
            revert CallerNotSeller();
        }
        _;
    }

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
    ) ERC20(name_, symbol_) {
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
    
    /// @notice Returns the number of decimals of the payment token
    function decimals() public view override returns (uint8) {
        return paymentTokenDecimals;
    }

    /// @notice this pauses all functions that use whenNotPaused like mint and transfer
    function pause() public onlyAdmin {
        _pause();
    }

    /// @notice this unpauses all functions that use whenNotPaused like mint and transfer
    function unpause() public onlyAdmin {
        _unpause();
    }

    /// @notice Lets admin set the requireSignatureOnTransfer flag
    function setRequireSignatureOnTransfer(bool isOn) external onlyAdmin {
        requireSignatureOnTransfer = isOn;
    }

    /// @notice Lets admin toggle transfers
    function toggleTransfers(bool enabled) external onlyAdmin {
        transfersEnabled = enabled;
        emit TransfersToggled(enabled);
    }

    /// @notice Lets admin update the seller address
    function updateSellerAddress(address newSeller) external onlyAdmin {
        require(newSeller != address(0), "Invalid seller");
        address oldSeller = seller;
        seller = newSeller;
        emit SellerAddressUpdated(oldSeller, newSeller);
    }

    /// @notice Lets admin increase the supply of the tokens when tokens for sale sellout
    function increaseSupply(uint256 amount) external onlyAdmin {
        require(tokensForSale == 0, "Can't mint during sale");
        _mint(seller, amount);
        emit SupplyIncreased(amount);
    }

    /// @notice Lets admin withdraw the payment token to the seller address
    function withdrawPayment() external onlyAdmin nonReentrant whenNotPaused {
        require(saleEnded, "Cannot withdraw during sale");
        uint256 bal = paymentToken.balanceOf(address(this));
        require(bal > 0, "No funds to withdraw");
        paymentToken.safeTransfer(seller, bal);
        emit Withdrawn(bal, seller);
    }

    /// @notice Sets the sale parameters for the initial sale
    function setSaleParameters(
        uint256 _tokensForSale,
        uint256 _tokenPrice,
        uint256 _targetSellerOwnership
    ) external onlyAdmin whenNotPaused {
        require(_tokenPrice > 0, "Token price > 0");

        uint256 currentTotal = totalSupply();
        saleSupplySnapshot = currentTotal;

        require(
            _targetSellerOwnership >= (currentTotal * MIN_SELLER_PERCENT) / PERCENT_BASE,
            "Target >= 10%"
        );
        require(
            _targetSellerOwnership <= (currentTotal * MAX_SELLER_PERCENT) / PERCENT_BASE,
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

        emit SaleParametersUpdated(_tokensForSale, _tokenPrice, _targetSellerOwnership);
    }

    /// @notice Lets admin agree to the disclaimer for a buyer
    function agreeDisclaimerFor(address buyer) external onlyAdmin {
        require(buyer != address(0), "agreeDisclaimerFor: buyer is zero address");
        hasAgreedDisclaimer[buyer] = true;
        emit DisclaimerAgreed(buyer);
    }

    /// @notice Lets admin reserves tokens for a buyer during the initial sale process
    function reserveTokensFor(address buyer, uint256 amount) external onlyAdmin {
        require(amount > 0, "reserveTokensFor: Amount > 0");
        require(pendingReservations[buyer].amount == 0, "reserveTokensFor: Already reserved");
        require(amount <= tokensForSale - totalReserved, "reserveTokensFor: Exceeds sale");
        require(buyer != address(0), "reserveTokensFor: buyer is zero address");
        
        uint256 cost = (amount * tokenPrice) / (10 ** decimals());
        paymentToken.safeTransferFrom(buyer, address(this), cost);

        pendingReservations[buyer] = Reservation(amount, block.timestamp);
        totalReserved += amount;
    }

    /// @notice Cancel a user's reservation and returns their payment tokens
    function cancelReservation(address user) external onlyAdmin whenNotPaused nonReentrant {
        Reservation memory reservation = pendingReservations[user];
        require(block.timestamp >= reservation.timestamp + AGREEMENT_TIMEOUT, "Too early");
        require(reservation.amount > 0, "No reservation");
        require(!hasAgreedDisclaimer[user], "Already agreed");

        totalReserved -= reservation.amount;
        delete pendingReservations[user];

        uint256 cost = (reservation.amount * tokenPrice) / (10 ** decimals());
        paymentToken.safeTransfer(user, cost);
        emit RefundIssued(user, reservation.amount);
    }

    /// @notice This function is used to end the sale
    function endSale() external onlyAdmin whenNotPaused {
        require(!saleEnded, "Sale already ended");
        saleEnded = true;
        emit SaleEnded();
    }

    /// @notice This function is used to buy tokens for a buyer
    function buyTokensFor(address buyer, uint256 amountInWei) external nonReentrant whenNotPaused onlyAdmin {
        require(!saleEnded, "buyTokensFor: Sale has ended.");
        require(hasAgreedDisclaimer[buyer], "buyTokensFor: Has not agreed to disclaimer.");
        require(amountInWei > 0, "buyTokensFor: Amount should be > 0.");
        require(buyer != address(0), "buyTokensFor: buyer is zero address");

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

        _transfer(seller, buyer, amountInWei);
        emit TokensPurchased(buyer, amountInWei);
    }

    /// @notice This returns the preMoneyValuation + totalRaised
    function getPostMoneyValuation(uint256 preMoneyValuation) external view returns (uint256) {
        return preMoneyValuation + totalRaised;
    }

    /// @notice Admin transfer to override most checks
    function adminTransfer(address from, address to, uint256 amount) external onlyAdmin whenNotPaused {
        require(from != address(0), "adminTransfer: from zero address");
        require(to != address(0), "adminTransfer: to zero address");
        _transfer(from, to, amount);
    }

    /// @notice Override for update token balances function
    function _update(address from, address to, uint256 value) internal override(ERC20, ERC20Pausable) {
        _beforeTokenTransfer(from, to, value);
        super._update(from, to, value);
    }

    /// @notice Checks for balance requirements
    function _beforeTokenTransfer(address from, address to, uint256 amount) internal view {
        require(transfersEnabled || from == address(0) || to == address(0), "Transfers are disabled");

        if (from != address(0) && to != address(0)) {
            if (from == seller) {
                uint256 afterBalance = balanceOf(seller) - amount;
                require(afterBalance >= targetSellerOwnership, "Seller must retain minimum ownership");
            }

            if (to != seller) {
                uint256 snapshot = saleSupplySnapshot == 0 ? totalSupply() : saleSupplySnapshot;
                require(
                    balanceOf(to) + amount <= (snapshot * MAX_BUYER_PERCENT) / PERCENT_BASE,
                    "Buyer exceeds 15% cap"
                );
            } 
        } 
    }

    function transfer(address to, uint256 amount) public override returns (bool) {
        if (requireSignatureOnTransfer) revert("Direct transfers disabled");
        return super.transfer(to, amount);
    }

    function transferFrom(address from, address to, uint256 amount) public override returns (bool) {
        if (requireSignatureOnTransfer) revert("Direct transfers disabled");
        return super.transferFrom(from, to, amount);
    }

    receive() external payable {
        revert("ETH not accepted");
    }

    fallback() external payable {
        revert("ETH not accepted");
    }
} 