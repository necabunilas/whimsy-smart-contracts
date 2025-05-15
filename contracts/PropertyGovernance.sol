// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Votes.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

// Custom errors
error CallerNotOwner();
error InvalidProposal();
error ProposalAlreadyFinalized();
error VotingStillActive();

contract PropertyGovernance is ReentrancyGuard {
    // Token used for voting
    ERC20Votes public immutable token;
    
    // Governance parameters
    string public name;
    uint256 public quorumPercentage;
    uint256 public constant votingDelay = 1 days;
    uint256 public constant votingPeriod = 1 weeks;
    
    // Owner of the governance contract
    address public owner;
    
    struct Proposal {
        string description;
        uint256 yesVotes;
        uint256 noVotes;
        bool finalized;
        uint256 startBlock;
        uint256 endBlock;
        mapping(address => bool) hasVoted;
    }
    
    Proposal[] public proposals;
    
    event ProposalCreated(uint256 indexed proposalId, string description, uint256 startBlock, uint256 endBlock);
    event VoteCast(uint256 indexed proposalId, address indexed voter, bool support, uint256 weight);
    event ProposalFinalized(uint256 indexed proposalId, bool passed);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    
    // @notice modifier to restrict access to owner only
    modifier onlyOwner() {
        if (msg.sender != owner) {
            revert CallerNotOwner();
        }
        _;
    }

    constructor(
        string memory _name,
        ERC20Votes _token,
        uint256 _quorumPercentage
    ) {
        name = _name;
        token = _token;
        quorumPercentage = _quorumPercentage;
        owner = msg.sender;
    }
    
    function createProposal(string calldata description) external {
        require(token.balanceOf(msg.sender) > 0, "Must own tokens to propose");
        
        uint256 proposalId = proposals.length;
        
        Proposal storage newProposal = proposals.push();
        newProposal.description = description;
        newProposal.startBlock = block.timestamp + votingDelay;
        newProposal.endBlock = newProposal.startBlock + votingPeriod;
        
        emit ProposalCreated(proposalId, description, newProposal.startBlock, newProposal.endBlock);
    }
    
    function voteFor(address voter, uint256 proposalId, bool support) external nonReentrant {
        if (proposalId >= proposals.length) revert InvalidProposal();
        
        Proposal storage proposal = proposals[proposalId];
        
        require(block.timestamp >= proposal.startBlock, "Voting not started");
        require(block.timestamp <= proposal.endBlock, "Voting ended");
        require(!proposal.hasVoted[voter], "Already voted");
        require(token.balanceOf(voter) > 0, "No voting power");
        
        proposal.hasVoted[voter] = true;
        uint256 weight = token.balanceOf(voter);
        
        if (support) {
            proposal.yesVotes += weight;
        } else {
            proposal.noVotes += weight;
        }
        
        emit VoteCast(proposalId, voter, support, weight);
    }
    
    function finalizeProposal(uint256 proposalId) external nonReentrant {
        if (proposalId >= proposals.length) revert InvalidProposal();
        
        Proposal storage proposal = proposals[proposalId];
        
        if (proposal.finalized) revert ProposalAlreadyFinalized();
        if (block.timestamp <= proposal.endBlock) revert VotingStillActive();
        
        uint256 totalVotes = proposal.yesVotes + proposal.noVotes;
        uint256 totalSupply = token.totalSupply();
        bool quorumReached = (totalVotes * 100) >= (totalSupply * quorumPercentage);
        bool passed = quorumReached && proposal.yesVotes > proposal.noVotes;
        
        proposal.finalized = true;
        
        emit ProposalFinalized(proposalId, passed);
    }
    
    function getProposal(uint256 proposalId) external view returns (
        string memory description,
        uint256 yesVotes,
        uint256 noVotes,
        bool finalized
    ) {
        if (proposalId >= proposals.length) revert InvalidProposal();
        
        Proposal storage proposal = proposals[proposalId];
        
        return (
            proposal.description,
            proposal.yesVotes,
            proposal.noVotes,
            proposal.finalized
        );
    }
    
    function proposalsLength() external view returns (uint256) {
        return proposals.length;
    }
    
    function transferOwnership(address newOwner) external onlyOwner {
        require(newOwner != address(0), "New owner is the zero address");
        address oldOwner = owner;
        owner = newOwner;
        emit OwnershipTransferred(oldOwner, newOwner);
    }
    
    function quorum() public view returns (uint256) {
        return (token.totalSupply() * quorumPercentage) / 100;
    }
}
