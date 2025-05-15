// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/utils/Pausable.sol";
import "./interfaces/IPropertyToken.sol";
import "./PropertyToken.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

// Custom errors
error Unauthorized();
error CallerNotAdmin();
error CallerNotPlatformAdmin();

contract PropertyTokenAdmin is Pausable {
    IERC20 public immutable paymentToken;
    address[] public propertyTokens;
    uint8 private constant PCT_BASE = 100;
    uint8 private constant WHIMSY_PCT = 3;
    
    // Role addresses
    address public admin;
    address public platformAdmin;
    address public signer;

    event NewProperty(uint256 indexed propertyId, address tokenAddress);
    event PlatformAdminUpdated(address indexed oldAdmin, address indexed newAdmin);
    event SignerUpdated(address indexed oldSigner, address indexed newSigner);
    event Clawback(
        uint256 indexed propertyId,
        address indexed tokenOwner,
        uint256 amount
    );
    
    // @notice modifier to restrict access to admin only
    modifier onlyAdmin() {
        if (msg.sender != admin) {
            revert CallerNotAdmin();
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
        
        admin = msg.sender;
        platformAdmin = _platformAdmin;
        
        paymentToken = IERC20(paymentTokenAddress);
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

    function deployPropertyToken(
        string memory name,
        string memory symbol,
        uint256 initialSupply,
        address seller,
        uint256 targetSellerOwnership,
        uint256 tokenPrice // in USDC decimals
    ) external onlyAdmin returns (address) {
        require(seller != address(0), "Factory: zero seller");
        require(tokenPrice > 0, "Factory: price zero");
        require(
            targetSellerOwnership >= (initialSupply * 10) / PCT_BASE &&
                targetSellerOwnership <= (initialSupply * 30) / PCT_BASE,
            "Factory: target 10 to 30%"
        );

        // 1) deploy
        PropertyToken tok = new PropertyToken(
            name,
            symbol,
            initialSupply,
            seller,
            platformAdmin, // Use platform admin role
            address(this),
            address(paymentToken),
            signer // Use signer role
        );

        // 2) compute sale allocation
        uint256 whimsyAlloc = (initialSupply * WHIMSY_PCT) / PCT_BASE;
        uint256 tokensForSale = initialSupply -
            whimsyAlloc -
            targetSellerOwnership;

        // 3) configure sale
        tok.setSaleParameters(tokensForSale, tokenPrice, targetSellerOwnership);

        // 4) register & emit
        propertyTokens.push(address(tok));
        uint256 id = propertyTokens.length - 1;
        emit NewProperty(id, address(tok));

        return address(tok);
    }

    function registerExternalProperty(
        address tokenAddress
    ) external onlyAdmin {
        require(tokenAddress != address(0), "Factory: zero token");
        
        propertyTokens.push(tokenAddress);
        uint256 id = propertyTokens.length - 1;
        
        emit NewProperty(id, tokenAddress);
    }

    function setPlatformAdmin(
        address newAdmin
    ) external onlyAdmin {
        require(newAdmin != address(0), "Factory: zero address");
        address oldAdmin = platformAdmin;
        platformAdmin = newAdmin;
        emit PlatformAdminUpdated(oldAdmin, newAdmin);
    }

    function setSigner(address assignedSigner) public onlyAdmin {
        require(assignedSigner != address(0), "Factory: zero signer");
        address oldSigner = signer;
        signer = assignedSigner;
        emit SignerUpdated(oldSigner, assignedSigner);
    }
    
    function setAdmin(address newAdmin) external onlyAdmin {
        require(newAdmin != address(0), "Factory: zero admin");
        admin = newAdmin;
    }

    function clawback(
        uint256 propertyId,
        address tokenOwner
    ) external onlyAdmin validProperty(propertyId) {
        require(tokenOwner != address(0), "Factory: zero owner");
        IPropertyToken token = IPropertyToken(propertyTokens[propertyId]);
        uint256 bal = token.balanceOf(tokenOwner);
        require(bal > 0, "Factory: no tokens");

        token.operatorTransfer(tokenOwner, admin, bal);
        emit Clawback(propertyId, tokenOwner, bal);
    }
    
    // Getter functions
    function getPropertyToken(
        uint256 pid
    ) external view validProperty(pid) returns (address) {
        return propertyTokens[pid];
    }
    
    function getTokenCount() external view returns (uint256) {
        // Subtract 1 to account for the dummy address at index 0
        return propertyTokens.length - 1;
    }

    function getPlatformAdmin() external view returns (address) {
        return platformAdmin;
    }

    function getSigner() external view returns (address) {
        return signer;
    }

    function getAdmin() external view returns (address) {
        return admin;
    }
    
    function pause() external onlyPlatformAdmin {
        _pause();
    }
    
    function unpause() external onlyPlatformAdmin {
        _unpause();
    }
}
