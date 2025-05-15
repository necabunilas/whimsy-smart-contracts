// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.0.0
pragma solidity ^0.8.27;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC20Pausable} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Pausable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {ERC20Votes} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Votes.sol";

// Custom errors
error CallerNotSeller();
error CallerNotPlatformAdmin();
error CallerNotAdmin();

// Interface for PropertyTokenAdmin to get admin addresses
interface IPropertyTokenFactory {
    function getPlatformAdmin() external view returns (address);
    function getSigner() external view returns (address);
}

// @title Whimsy: Property Token contract 
// @notice Contract to represent ownership of a property and control transfers
contract PropertyToken is ERC20, ERC20Pausable, ERC20Votes, ReentrancyGuard {
    using SafeERC20 for IERC20;
    using ECDSA for bytes32;

    // @notice Token to be used for payments
    IERC20 public immutable paymentToken;

    // @notice Toggle to require signature from SIGNER_ROLE for transfers
    bool public requireSignatureOnTransfer = true;

    // @notice Toggle to enable/disable transfers
    bool public transfersEnabled = true;

    mapping(bytes32 => bool) public bufferUsed;

    // Role addresses
    address public seller;
    address public admin;
    address public immutable factory;
    
    bool public saleEnded = false;
    uint256 public tokenPrice;
    uint256 public tokensForSale;
    uint256 public targetSellerOwnership;
    uint256 public totalRaised;
    uint256 public totalReserved;
    uint256 public saleSupplySnapshot;
    uint8 public paymentTokenDecimals;

    uint8 public constant PERCENT_BASE = 100;
    uint8 public constant WHIMSY_ALLOCATION_PERCENT = 3;
    uint8 public constant SELLER_ALLOCATION_PERCENT =
        PERCENT_BASE - WHIMSY_ALLOCATION_PERCENT;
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

    event OperatorUpdated(
        address indexed oldOperator,
        address indexed newOperator
    );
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
    event SaleEndedEarly();
    event SignatureTransfer(
        address indexed from,
        address indexed to,
        uint256 amount,
        bytes32 buffer
    );
    event ETHWithdrawn(uint256 amount, address to);

    // @notice modifier to restrict access to seller only
    modifier onlySeller() {
        if (msg.sender != seller) {
            revert CallerNotSeller();
        }
        _;
    }

    // @notice modifier to restrict access to platform admin only
    modifier onlyPlatformAdmin() {
        if (msg.sender != getPlatformAdmin()) {
            revert CallerNotPlatformAdmin();
        }
        _;
    }

    // @notice modifier to restrict access to admin only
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
        address platformAdminAddress,
        address defaultAdmin,
        address paymentTokenAddress,
        address assignedSigner
    ) ERC20(name_, symbol_) {
        require(seller_ != address(0), "Invalid seller");
        require(platformAdminAddress != address(0), "Invalid platformAdmin");
        require(paymentTokenAddress != address(0), "Invalid paymentToken");

        seller = seller_;
        factory = defaultAdmin;
        admin = defaultAdmin;
        paymentToken = IERC20(paymentTokenAddress);
        paymentTokenDecimals = IERC20Metadata(paymentTokenAddress).decimals();
        
        // mint the initial split
        uint256 whimsyAlloc = (initialSupply_ * WHIMSY_ALLOCATION_PERCENT) /
            PERCENT_BASE;
        uint256 sellerAlloc = initialSupply_ - whimsyAlloc;
        _mint(seller_, sellerAlloc);
        _mint(platformAdminAddress, whimsyAlloc);
    }

    // Get the platform admin address from the factory
    function getPlatformAdmin() public view returns (address) {
        return IPropertyTokenFactory(factory).getPlatformAdmin();
    }
    
    // Get the signer address from the factory
    function getSigner() public view returns (address) {
        return IPropertyTokenFactory(factory).getSigner();
    }

    // Helper functions to check if the caller has the required role
    function isPlatformAdmin(address account) public view returns (bool) {
        return account == getPlatformAdmin();
    }

    function isSigner(address account) public view returns (bool) {
        return account == getSigner();
    }

    function decimals() public view override returns (uint8) {
        return paymentTokenDecimals;
    }

    /// @notice this pauses all functions that use whenNotPaused like mint and transfer
    function pause() public onlyPlatformAdmin {
        _pause();
    }

    /// @notice this unpauses all functions that use whenNotPaused like mint and transfer
    function unpause() public onlyPlatformAdmin {
        _unpause();
    }

    function setRequireSignatureOnTransfer(bool on) external onlyPlatformAdmin {
        requireSignatureOnTransfer = on;
    }

    function setFactory(address _factory) external onlyAdmin {
        require(_factory != address(0), "Factory cannot be zero address");
        factory = _factory;
    }

    function setAdmin(address _admin) external onlyAdmin {
        require(_admin != address(0), "Admin cannot be zero address");
        admin = _admin;
    }

    function toggleTransfers(bool enabled) external onlyPlatformAdmin {
        transfersEnabled = enabled;
        emit TransfersToggled(enabled);
    }

    function updateSellerAddress(address newSeller) external onlyAdmin {
        require(newSeller != address(0), "Invalid seller");
        address oldSeller = seller;
        seller = newSeller;
        emit SellerAddressUpdated(oldSeller, newSeller);
    }

    function increaseSupply(uint256 amount) external onlyAdmin {
        require(tokensForSale == 0, "Can't mint during sale");
        _mint(seller, amount);
        emit SupplyIncreased(amount);
    }

    function withdrawPayment() external nonReentrant whenNotPaused {
        require(
            msg.sender == admin || isPlatformAdmin(msg.sender),
            "Not authorized"
        );
        require(saleEnded, "Cannot withdraw during sale");
        uint256 bal = paymentToken.balanceOf(address(this));
        require(bal > 0, "No funds to withdraw");
        paymentToken.safeTransfer(seller, bal);
        emit Withdrawn(bal, seller);
    }

    function setSaleParameters(
        uint256 _tokensForSale,
        uint256 _tokenPrice,
        uint256 _targetSellerOwnership
    ) external onlyAdmin whenNotPaused {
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
        require(balanceOf(seller) >= _tokensForSale, "Seller bal low");
        require(
            balanceOf(seller) - _tokensForSale == _targetSellerOwnership,
            "Bad sale/tgt split"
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

    function agreeDisclaimerFor(address buyer) external onlyAdmin {
        hasAgreedDisclaimer[buyer] = true;
        emit DisclaimerAgreed(buyer);
    }

    function reserveTokensFor(
        address buyer,
        uint256 amount
    ) external onlyAdmin {
        require(amount > 0, "Amount>0");
        require(pendingReservations[buyer].amount == 0, "Already reserved");
        require(amount <= tokensForSale - totalReserved, "Exceeds sale");

        // pull paymentToken in advance
        uint256 cost = (amount * tokenPrice) / (10 ** decimals());
        paymentToken.safeTransferFrom(buyer, address(this), cost);

        pendingReservations[buyer] = Reservation(amount, block.timestamp);
        totalReserved += amount;
    }

    function refundUnagreedBuyer(
        address buyer
    ) external onlyPlatformAdmin whenNotPaused nonReentrant {
        Reservation memory r = pendingReservations[buyer];
        require(
            block.timestamp >= r.timestamp + AGREEMENT_TIMEOUT,
            "Too early"
        );
        require(r.amount > 0, "No reservation");
        require(!hasAgreedDisclaimer[buyer], "Already agreed");

        totalReserved -= r.amount;
        delete pendingReservations[buyer];

        uint256 cost = (r.amount * tokenPrice) / (10 ** decimals());
        paymentToken.safeTransfer(buyer, cost);
        emit RefundIssued(buyer, r.amount);
    }

    function endSaleEarly() external onlyPlatformAdmin whenNotPaused {
        require(!saleEnded, "Sale already ended");
        saleEnded = true;
        emit SaleEndedEarly();
    }

    function buyTokensFor(
        address buyer,
        uint256 amount
    ) external nonReentrant whenNotPaused onlyAdmin {
        require(!saleEnded, "Sale has ended");
        require(hasAgreedDisclaimer[buyer], "Disclaim first");
        require(amount > 0, "Amount>0");

        uint256 cost = (amount * tokenPrice) / (10 ** decimals());

        Reservation memory r = pendingReservations[buyer];
        if (r.amount > 0) {
            require(amount == r.amount, "Must buy reserved");

            totalReserved -= amount;
            delete pendingReservations[buyer];
            // cost already paid in reserveTokensFor
        } else {
            require(amount <= tokensForSale - totalReserved, "Exceeds sale");
            paymentToken.safeTransferFrom(buyer, address(this), cost);
        }

        tokensForSale -= amount;
        totalRaised += cost;

        _transfer(seller, buyer, amount);
        emit TokensPurchased(buyer, amount);
    }

    function getPostMoneyValuation(
        uint256 preMoneyValuation
    ) external view returns (uint256) {
        return preMoneyValuation + totalRaised;
    }

    function operatorTransfer(
        address from,
        address to,
        uint256 amount
    ) external onlyAdmin whenNotPaused {
        require(from != address(0), "operatorTransfer: from zero address");
        require(to != address(0), "operatorTransfer: to zero address");
        _transfer(from, to, amount);
    }

    /// @dev this is the new recommended way to override the transfer function 
    function _update(
        address from,
        address to,
        uint256 value
    ) internal override(ERC20, ERC20Pausable, ERC20Votes) {
        _beforeTokenTransfer(from, to, value);
        super._update(from, to, value);
    }

    function _beforeTokenTransfer(
        address from,
        address to,
        uint256 amount
    ) internal view {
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
    function withdrawETH() external onlyPlatformAdmin {
        uint256 bal = address(this).balance;
        require(bal > 0, "No ETH to withdraw");
        (bool success, ) = payable(seller).call{value: bal}("");
        require(success, "ETH transfer failed");
        emit ETHWithdrawn(bal, seller);
    }

    function signatureTransfer(
        bytes32 buffer,
        bytes calldata signature,
        address to,
        uint256 amount
    ) external whenNotPaused returns (bool) {
        // @dev prevent replay attacks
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
    function transfer(
        address to,
        uint256 amount
    ) public override returns (bool) {
        if (requireSignatureOnTransfer) revert("Direct transfers disabled");
        return super.transfer(to, amount);
    }

    /// @notice transferFrom is overwritten to add checks exclusive to transfers
    function transferFrom(
        address from,
        address to,
        uint256 amount
    ) public override returns (bool) {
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
