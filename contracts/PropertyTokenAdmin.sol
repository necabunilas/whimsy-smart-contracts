// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/utils/Pausable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "./interfaces/IPropertyToken.sol";
import "./PropertyToken.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";

// Custom errors
error Unauthorized();
error CallerNotContractAdmin();
// error CallerNotPlatformAdmin() is defined in PropertyToken.sol

contract PropertyTokenAdmin is Pausable {
    address[] public propertyTokens;
    uint8 private constant PCT_BASE = 100;
    uint8 private constant WHIMSY_PCT = 3;
    
    // Payment token
    address public paymentToken;
    
    // Role addresses
    /// @notice the admin of the contract
    address public contractAdmin;
    /// @notice account used in the backend to call property contract functions
    address public platformAdmin;
    /// @notice account's signatures used to keep transfers done only through the platform
    address public signer;

    event NewProperty(uint256 indexed propertyId, address tokenAddress);
    event PlatformAdminUpdated(address indexed oldAdmin, address indexed newAdmin);
    event SignerUpdated(address indexed oldSigner, address indexed newSigner);
    event ContractAdminUpdated(address indexed oldAdmin, address indexed newAdmin);
    event Clawback(
        uint256 indexed propertyId,
        address indexed tokenOwner,
        uint256 amount
    );
    
    // @notice modifier to restrict access to admin only
    modifier onlyContractAdmin() {
        if (msg.sender != contractAdmin) {
            revert CallerNotContractAdmin();
        }
        _;
    }
    
    // @notice modifier to restrict access to platform admin only
    modifier onlyPlatformAdmin() {
        if (msg.sender != platformAdmin) {
            revert CallerNotPlatformAdmin();
        }
        _;
    }

    constructor(
        address _platformAdmin,
        address paymentTokenAddress
    ) {
        require(_platformAdmin != address(0), "Factory: zero admin");
        require(
            paymentTokenAddress != address(0),
            "Factory: zero paymentToken"
        );
        
        contractAdmin = msg.sender;
        platformAdmin = _platformAdmin;
        signer = msg.sender; // Default signer is the contract deployer
        paymentToken = paymentTokenAddress;
        propertyTokens.push(address(0));
    }

    modifier validProperty(uint256 propertyId) {
        require(
            propertyId > 0 && propertyId < propertyTokens.length,
            "Factory: bad id"
        );
        require(
            propertyTokens[propertyId] != address(0),
            "Factory: no token"
        );
        _;
    }

    /// @notice Deploy a new property token contract
    /// @param name the name of the property token
    /// @param symbol the symbol of the property token
    /// @param initialSupply the initial supply of the property token
    /// @param seller the address of the seller
    /// @param targetSellerOwnership the target seller ownership
    /// @param tokenPrice the price of the property token in wei
    /// @return the address of the new property token contract
    function deployPropertyToken(
        string memory name,
        string memory symbol,
        uint256 initialSupply,
        address seller,
        uint256 targetSellerOwnership,
        uint256 tokenPrice // in wei
    ) external onlyPlatformAdmin returns (address) {
        require(seller != address(0), "Factory: zero seller");
        require(tokenPrice > 0, "Factory: price zero");
        require(
            targetSellerOwnership >= (initialSupply * 10) / PCT_BASE &&
                targetSellerOwnership <= (initialSupply * 30) / PCT_BASE,
            "Factory: target 10 to 30%"
        );

        // 1) deploy
        PropertyToken newPropertyToken = new PropertyToken(
            name,
            symbol,
            initialSupply,
            seller,
            address(this), // Admin is this contract
            paymentToken  // Use payment token address from constructor
        );

        // 2) compute sale allocation
        uint256 whimsyAlloc = (initialSupply * WHIMSY_PCT) / PCT_BASE;
        uint256 tokensForSale = initialSupply -
            whimsyAlloc -
            targetSellerOwnership;

        // 3) configure sale
        newPropertyToken.setSaleParameters(tokensForSale, tokenPrice, targetSellerOwnership);

        // 4) register & emit
        propertyTokens.push(address(newPropertyToken));
        uint256 id = propertyTokens.length - 1;
        emit NewProperty(id, address(newPropertyToken));

        return address(newPropertyToken);
    }

    function setPlatformAdmin(
        address newAdmin
    ) external onlyContractAdmin {
        require(newAdmin != address(0), "Factory: zero address");
        address oldAdmin = platformAdmin;
        platformAdmin = newAdmin;
        emit PlatformAdminUpdated(oldAdmin, newAdmin);
    }

    function setSigner(address assignedSigner) public onlyContractAdmin {
        require(assignedSigner != address(0), "Factory: zero signer");
        address oldSigner = signer;
        signer = assignedSigner;
        emit SignerUpdated(oldSigner, assignedSigner);
    }
    
    function setAdmin(uint256 propertyId, address newAdmin) external onlyContractAdmin validProperty(propertyId) {
        require(newAdmin != address(0), "Factory: zero admin");
        IPropertyToken token = IPropertyToken(propertyTokens[propertyId]);
        token.adminTransfer(address(0), newAdmin, 0);
    }
    
    // Essential functions for testing
    function getSigner() external view returns (address) {
        return signer;
    }
    
    function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
        return
            interfaceId == type(IPropertyToken).interfaceId ||
            interfaceId == this.supportsInterface.selector;
    }
}

contract PropertyTokenAdminExtended is PropertyTokenAdmin {
    constructor(
        address _platformAdmin,
        address paymentTokenAddress
    ) PropertyTokenAdmin(_platformAdmin, paymentTokenAddress) {
    }
    
    function registerExternalProperty(
        address tokenAddress
    ) external onlyContractAdmin {
        require(tokenAddress != address(0), "Factory: zero token");
        
        propertyTokens.push(tokenAddress);
        uint256 id = propertyTokens.length - 1;
        
        emit NewProperty(id, tokenAddress);
    }
    
    function clawback(
        uint256 propertyId,
        address tokenOwner
    ) external onlyContractAdmin validProperty(propertyId) {
        require(tokenOwner != address(0), "Factory: zero owner");
        IPropertyToken token = IPropertyToken(propertyTokens[propertyId]);
        uint256 bal = token.balanceOf(tokenOwner);
        require(bal > 0, "Factory: no tokens");

        token.adminTransfer(tokenOwner, contractAdmin, bal);
        emit Clawback(propertyId, tokenOwner, bal);
    }
    
    // Implementation of accessor functions needed for tests
    
    function agreeDisclaimer(uint256 propertyId) external validProperty(propertyId) {
        IPropertyToken token = IPropertyToken(propertyTokens[propertyId]);
        token.agreeDisclaimerFor(msg.sender);
    }

    function setSaleParameters(
        uint256 propertyId, 
        uint256 tokensForSale, 
        uint256 tokenPrice, 
        uint256 targetSellerOwnership
    ) external onlyPlatformAdmin validProperty(propertyId) {
        IPropertyToken token = IPropertyToken(propertyTokens[propertyId]);
        token.setSaleParameters(tokensForSale, tokenPrice, targetSellerOwnership);
    }

    function mintMoreSupply(uint256 propertyId, uint256 amount) external onlyPlatformAdmin validProperty(propertyId) {
        IPropertyToken token = IPropertyToken(propertyTokens[propertyId]);
        token.increaseSupply(amount);
    }

    function updateSellerAddress(uint256 propertyId, address newSeller) external validProperty(propertyId) {
        IPropertyToken token = IPropertyToken(propertyTokens[propertyId]);
        
        // Only seller, platform admin or contract admin can update the seller address
        if (
            msg.sender != token.seller() && 
            msg.sender != platformAdmin && 
            msg.sender != contractAdmin
        ) {
            revert Unauthorized();
        }
        
        token.updateSellerAddress(newSeller);
    }

    function toggleTokenTransfers(uint256 propertyId, bool enabled) external onlyPlatformAdmin validProperty(propertyId) {
        IPropertyToken token = IPropertyToken(propertyTokens[propertyId]);
        token.toggleTransfers(enabled);
    }

    function pauseToken(uint256 propertyId) external onlyPlatformAdmin validProperty(propertyId) {
        IPropertyToken token = IPropertyToken(propertyTokens[propertyId]);
        token.pause();
    }

    function unpauseToken(uint256 propertyId) external onlyPlatformAdmin validProperty(propertyId) {
        IPropertyToken token = IPropertyToken(propertyTokens[propertyId]);
        token.unpause();
    }

    function withdrawPayment(uint256 propertyId) external onlyPlatformAdmin validProperty(propertyId) {
        IPropertyToken token = IPropertyToken(propertyTokens[propertyId]);
        token.withdrawPayment();
    }

    function reserveTokens(uint256 propertyId, uint256 amount) external validProperty(propertyId) {
        IPropertyToken token = IPropertyToken(propertyTokens[propertyId]);
        token.reserveTokensFor(msg.sender, amount);
    }

    function buyTokens(uint256 propertyId, uint256 amount) external validProperty(propertyId) {
        IPropertyToken token = IPropertyToken(propertyTokens[propertyId]);
        token.buyTokensFor(msg.sender, amount);
    }

    function refundUnagreedBuyer(uint256 propertyId, address buyer) external onlyPlatformAdmin validProperty(propertyId) {
        IPropertyToken token = IPropertyToken(propertyTokens[propertyId]);
        token.cancelReservation(buyer);
    }

    function getPostMoneyValuation(uint256 propertyId, uint256 preMoneyValuation) external view validProperty(propertyId) returns (uint256) {
        IPropertyToken token = IPropertyToken(propertyTokens[propertyId]);
        return token.getPostMoneyValuation(preMoneyValuation);
    }

    function endSale(uint256 propertyId) external onlyPlatformAdmin validProperty(propertyId) {
        IPropertyToken token = IPropertyToken(propertyTokens[propertyId]);
        token.endSale();
    }

    function endSaleEarly(uint256 propertyId) external onlyPlatformAdmin validProperty(propertyId) {
        IPropertyToken token = IPropertyToken(propertyTokens[propertyId]);
        token.endSale();
    }
    
    function getSeller(uint256 propertyId) external view validProperty(propertyId) returns (address) {
        IPropertyToken token = IPropertyToken(propertyTokens[propertyId]);
        return token.seller();
    }
    
    // Getter functions
    function getPropertyToken(uint256 pid) external view validProperty(pid) returns (address) {
        return propertyTokens[pid];
    }
    
    function getTokenCount() external view returns (uint256) {
        // Subtract 1 to account for the dummy address at index 0
        return propertyTokens.length - 1;
    }

    function getPlatformAdmin() external view returns (address) {
        return platformAdmin;
    }

    function getAdmin() external view returns (address) {
        return contractAdmin;
    }
    
    function pause() external onlyPlatformAdmin {
        _pause();
    }
    
    function unpause() external onlyPlatformAdmin {
        _unpause();
    }
}
