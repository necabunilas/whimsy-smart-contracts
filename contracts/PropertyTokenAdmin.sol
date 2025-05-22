// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;


import "./interfaces/IPropertyTokenFactory.sol";
import "./interfaces/IPropertyToken.sol";
import "hardhat/console.sol";
// Custom errors
error Unauthorized();
error CallerNotContractAdmin();
error CallFailed(bytes reason);
error CallerNotOperator();

contract PropertyTokenAdmin {
    address[] public propertyTokens;
    uint8 private constant PCT_BASE = 100;
    uint8 private constant WHIMSY_PCT = 3;
    
    // Payment token
    address public paymentToken;
    
    // Role addresses
    /// @notice the admin of the contract
    address public contractAdmin;
    /// @notice account used in the backend to call property contract functions
    address public operator;
    /// @notice account's signatures used to keep transfers done only through the platform
    address public signer;
    /// @notice the factory contract address
    address public propertyTokenFactory;

    event NewProperty(uint256 indexed propertyId, address tokenAddress);
    event OperatorUpdated(address indexed oldOperator, address indexed newOperator);
    event SignerUpdated(address indexed oldSigner, address indexed newSigner);
    event Clawback(
        uint256 indexed propertyId,
        address indexed tokenOwner,
        uint256 amount
    );

    event PropertyTokenCallExecuted(
        uint256 indexed propertyId,
        bytes4 indexed selector,
        bool success
    );
    
    // @notice modifier to restrict access to contract admin only
    modifier onlyContractAdmin() {
        if (msg.sender != contractAdmin) {
            revert CallerNotContractAdmin();
        }
        _;
    }
    
    // @notice modifier to restrict access to operator only
    modifier onlyOperator() {
        if (msg.sender != operator) {
            revert CallerNotOperator();
        }
        _;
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
    constructor(
        address _operator,
        address paymentTokenAddress,
        address _propertyTokenFactory
    ) {
        require(_operator != address(0), "Factory: zero operator");
        require(
            paymentTokenAddress != address(0),
            "Factory: zero paymentToken"
        );
        
        contractAdmin = msg.sender;
        operator = _operator;
        signer = msg.sender; // Default signer is the contract deployer
        paymentToken = paymentTokenAddress;
        propertyTokens.push(address(0));
        propertyTokenFactory = _propertyTokenFactory;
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
    ) external onlyOperator returns (address) {
        require(seller != address(0), "Factory: zero seller");
        require(tokenPrice > 0, "Factory: price zero");


        require(
            targetSellerOwnership >= (initialSupply * 10) / PCT_BASE &&
                targetSellerOwnership <= (initialSupply * 30) / PCT_BASE,
            "Factory: target 10 to 30%"
        );

        // 1) deploy
        address newPropertyTokenAddress = IPropertyTokenFactory(propertyTokenFactory).deployPropertyToken(
            name,
            symbol,
            initialSupply,
            seller,
            address(this),
            paymentToken  // Use payment token address from constructor
        );

        IPropertyToken newPropertyToken = IPropertyToken(newPropertyTokenAddress);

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

    function setOperator(
        address newOperator
    ) external onlyContractAdmin {
        require(newOperator != address(0), "Factory: zero address");
        address oldOperator = operator;
        operator = newOperator;
        emit OperatorUpdated(oldOperator, newOperator);
    }

    function setSigner(address assignedSigner) public onlyContractAdmin {
        require(assignedSigner != address(0), "Factory: zero signer");
        address oldSigner = signer;
        signer = assignedSigner;
        emit SignerUpdated(oldSigner, assignedSigner);
    }

    function getSigner() external view returns (address) {
        return signer;
    }
    

    function supportsPropertyTokenCalls() external pure returns (bool) {
        return true;
    }

    function getPropertyToken(uint256 pid) external view virtual validProperty(pid) returns (address) {
        return propertyTokens[pid];
    }
    
    function getTokenCount() external view virtual returns (uint256) {
        // Subtract 1 to account for the dummy address at index 0
        return propertyTokens.length - 1;
    }

    function getOperator() external view virtual returns (address) {
        return operator;
    }
    
    function registerExternalProperty(
        address tokenAddress
    ) external onlyOperator {
        require(tokenAddress != address(0), "Factory: zero token");
        
        propertyTokens.push(tokenAddress);
        uint256 id = propertyTokens.length - 1;
        
        emit NewProperty(id, tokenAddress);
    }
    
    function callPropertyToken(
        uint256 propertyId, 
        bytes calldata data
    ) 
        external 
        validProperty(propertyId) 
        returns (bool success, bytes memory result) 
    {
        // Only contract admin or operator can make calls
        require(
            msg.sender == contractAdmin || msg.sender == operator,
            "Not authorized"
        );

        address tokenAddress = propertyTokens[propertyId];
        bytes4 selector;
        
        // Extract function selector from data
        if (data.length >= 4) {
            selector = bytes4(data[:4]);
        }
        
        // Forward the call to the property token
        (success, result) = tokenAddress.call(data);
        
        // Emit event with the result
        emit PropertyTokenCallExecuted(propertyId, selector, success);
        
        // If call failed, revert with the reason
        if (!success) {
            if (result.length > 0) {
                // Extract revert reason if available
        
                revert CallFailed(result);
            } else {
                revert("Call to property token failed");
            }
        }
    }
}
