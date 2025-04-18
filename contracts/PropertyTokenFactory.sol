// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "./interfaces/IPropertyToken.sol";
import "./PropertyToken.sol";

error Unauthorized();

contract PropertyTokenFactory is Ownable, Pausable {
    struct Property {
        address token;
        address seller;
    }

    mapping(uint256 => Property) public properties;
    uint256 public propertyCount;
    address public immutable whimsy;

    event NewProperty(uint256 indexed propertyId, address tokenAddress);
    event SaleParametersSet(
        uint256 indexed propertyId,
        uint256 tokensForSale,
        uint256 price,
        uint256 sellerOwnership
    );
    event TokensPurchased(
        uint256 indexed propertyId,
        address buyer,
        uint256 amount
    );
    event SellerUpdated(uint256 indexed propertyId, address newSeller);
    event SupplyIncreased(uint256 indexed propertyId, uint256 newAmount);
    event ProposalCreated(
        uint256 indexed propertyId,
        uint256 proposalId,
        string description
    );
    event Voted(
        uint256 indexed propertyId,
        uint256 proposalId,
        address voter,
        bool support,
        uint256 weight
    );
    event ProposalFinalized(
        uint256 indexed propertyId,
        uint256 proposalId,
        bool passed
    );
    event Clawback(
        uint256 indexed propertyId,
        address indexed tokenOwner,
        uint256 amount
    );

    event TokenOwnershipTransferred(
        uint256 indexed propertyId,
        address indexed previousOwner,
        address indexed newOwner
    );

    constructor(address whimsyAddress) Ownable(msg.sender) {
        require(whimsyAddress != address(0), "Factory: zero whimsy");
        whimsy = whimsyAddress;
    }

    modifier validProperty(uint256 propertyId) {
        require(
            propertyId > 0 && propertyId <= propertyCount,
            "Factory: bad id"
        );
        require(
            properties[propertyId].token != address(0),
            "Factory: no token"
        );
        _;
    }

    /// @notice Pause all sale‐related actions
    function pause() external onlyOwner {
        _pause();
    }

    /// @notice Resume all sale‐related actions
    function unpause() external onlyOwner {
        _unpause();
    }

    // ========= Token Creation ==========
    function createIPropertyToken(
        string memory name,
        string memory symbol,
        uint256 initialSupply,
        address seller
    ) external onlyOwner returns (address) {
        require(seller != address(0), "Factory: zero seller");
        PropertyToken tok = new PropertyToken(
            name,
            symbol,
            initialSupply,
            seller,
            whimsy,
            address(this)
        );
        tok.setOperator(address(this));

        uint256 id = ++propertyCount;
        properties[id] = Property({token: address(tok), seller: seller});
        emit NewProperty(id, address(tok));
        return address(tok);
    }

    // ========= Sale Management ==========
    function setSaleParameters(
        uint256 propertyId,
        uint256 tokensForSale,
        uint256 tokenPrice,
        uint256 sellerTargetOwnership
    ) external onlyOwner whenNotPaused validProperty(propertyId) {
        IPropertyToken(properties[propertyId].token).setSaleParameters(
            tokensForSale,
            tokenPrice,
            sellerTargetOwnership
        );
        emit SaleParametersSet(
            propertyId,
            tokensForSale,
            tokenPrice,
            sellerTargetOwnership
        );
    }

    function buyTokens(
        uint256 propertyId,
        uint256 amount
    ) external payable whenNotPaused validProperty(propertyId) {
        IPropertyToken(properties[propertyId].token).buyTokensFor{
            value: msg.value
        }(msg.sender, amount);
        emit TokensPurchased(propertyId, msg.sender, amount);
    }

    function agreeDisclaimer(
        uint256 propertyId
    ) external whenNotPaused validProperty(propertyId) {
        IPropertyToken(properties[propertyId].token).agreeDisclaimerFor(
            msg.sender
        );
    }

    function reserveTokens(
        uint256 propertyId,
        uint256 amount
    ) external payable whenNotPaused validProperty(propertyId) {
        IPropertyToken(properties[propertyId].token).reserveTokensFor{
            value: msg.value
        }(msg.sender, amount);
    }

    function refundUnagreedBuyer(
        uint256 propertyId,
        address buyer
    ) external onlyOwner whenNotPaused validProperty(propertyId) {
        require(buyer != address(0), "Factory: zero buyer");
        IPropertyToken(properties[propertyId].token).refundUnagreedBuyer(buyer);
    }

    function increaseSupply(
        uint256 propertyId,
        uint256 amount
    ) external onlyOwner validProperty(propertyId) {
        IPropertyToken(properties[propertyId].token).increaseSupply(amount);
        emit SupplyIncreased(propertyId, amount);
    }

    function updateSellerAddress(
        uint256 propertyId,
        address newSeller
    ) external validProperty(propertyId) {
        require(newSeller != address(0), "Factory: zero newSeller");
        Property storage prop = properties[propertyId];
        if (msg.sender != prop.seller && msg.sender != whimsy)
            revert Unauthorized();

        prop.seller = newSeller;
        IPropertyToken(prop.token).updateSellerAddress(newSeller);
        emit SellerUpdated(propertyId, newSeller);
    }

    function clawback(
        uint256 propertyId,
        address tokenOwner
    ) external onlyOwner validProperty(propertyId) {
        require(tokenOwner != address(0), "Factory: zero owner");
        IPropertyToken tok = IPropertyToken(properties[propertyId].token);
        uint256 bal = tok.balanceOf(tokenOwner);
        require(bal > 0, "Factory: no tokens");

        tok.operatorTransfer(tokenOwner, owner(), bal);
        emit Clawback(propertyId, tokenOwner, bal);
    }

    function pauseToken(
        uint256 propertyId
    ) external onlyOwner whenNotPaused validProperty(propertyId) {
        IPropertyToken(properties[propertyId].token).pause();
    }

    function unpauseToken(
        uint256 propertyId
    ) external onlyOwner validProperty(propertyId) {
        IPropertyToken(properties[propertyId].token).unpause();
    }

    function toggleTokenTransfers(
        uint256 propertyId,
        bool enabled
    ) external onlyOwner validProperty(propertyId) {
        IPropertyToken(properties[propertyId].token).toggleTransfers(enabled);
    }

    function setTokenOperator(
        uint256 propertyId,
        address newOperator
    ) external onlyOwner validProperty(propertyId) {
        IPropertyToken(properties[propertyId].token).setOperator(newOperator);
    }

    function mintMoreSupply(
        uint256 propertyId,
        uint256 amount
    ) external onlyOwner validProperty(propertyId) {
        IPropertyToken(properties[propertyId].token).increaseSupply(amount);
    }

    function withdrawETHFromToken(
        uint256 propertyId
    ) external onlyOwner validProperty(propertyId) {
        // unwrap whatever ETH the token has back to the seller
        IPropertyToken(properties[propertyId].token).withdraw();
    }

    function transferTokenOwnership(
        uint256 propertyId,
        address newOwner
    ) external onlyOwner validProperty(propertyId) {
        require(newOwner != address(0), "Factory: zero newOwner");

        // Grab the token
        IPropertyToken tok = IPropertyToken(properties[propertyId].token);

        // Read its current owner
        address prev = tok.owner();

        // Perform the Ownership transfer
        tok.transferOwnership(newOwner);

        emit TokenOwnershipTransferred(propertyId, prev, newOwner);
    }

    // ========= Governance ==========
    function createProposal(
        uint256 propertyId,
        string memory description
    ) external onlyOwner validProperty(propertyId) {
        IPropertyToken(properties[propertyId].token).createProposal(
            description
        );
        uint256 pid = IPropertyToken(properties[propertyId].token)
            .proposalsLength() - 1;
        emit ProposalCreated(propertyId, pid, description);
    }

    function vote(
        uint256 propertyId,
        uint256 proposalId,
        bool support
    ) external validProperty(propertyId) {
        IPropertyToken(properties[propertyId].token).voteFor(
            msg.sender,
            proposalId,
            support
        );
        uint256 w = IPropertyToken(properties[propertyId].token).balanceOf(
            msg.sender
        );
        emit Voted(propertyId, proposalId, msg.sender, support, w);
    }

    function finalizeProposal(
        uint256 propertyId,
        uint256 proposalId
    ) external onlyOwner validProperty(propertyId) {
        IPropertyToken(properties[propertyId].token).finalizeProposal(
            proposalId
        );
        (, uint256 yes, uint256 no, bool fin) = IPropertyToken(
            properties[propertyId].token
        ).getProposal(proposalId);
        emit ProposalFinalized(propertyId, proposalId, (yes > no) && fin);
    }

    // ========= Getters ==========
    function getPostMoneyValuation(
        uint256 propertyId,
        uint256 pre
    ) external view validProperty(propertyId) returns (uint256) {
        return
            IPropertyToken(properties[propertyId].token).getPostMoneyValuation(
                pre
            );
    }

    function getIPropertyToken(
        uint256 propertyId
    ) external view validProperty(propertyId) returns (address) {
        return properties[propertyId].token;
    }

    function getSeller(
        uint256 propertyId
    ) external view validProperty(propertyId) returns (address) {
        return properties[propertyId].seller;
    }

    function proposalsLength(
        uint256 propertyId
    ) external view validProperty(propertyId) returns (uint256) {
        return IPropertyToken(properties[propertyId].token).proposalsLength();
    }

    function getProposal(
        uint256 propertyId,
        uint256 proposalId
    )
        external
        view
        validProperty(propertyId)
        returns (string memory desc, uint256 yes, uint256 no, bool finalized)
    {
        return
            IPropertyToken(properties[propertyId].token).getProposal(
                proposalId
            );
    }
}
