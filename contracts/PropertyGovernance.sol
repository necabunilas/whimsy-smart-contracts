// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Votes.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "hardhat/console.sol";
// Custom errors
error CallerNotOwner();
error InvalidProposal();
error ProposalAlreadyFinalized();
error VotingStillActive();

contract PropertyGovernance is ReentrancyGuard {
    // Token used for voting
    ERC20Votes public immutable token;
    
    string public name;
    address public owner;
    
    struct Proposal {
        string description;
        uint256 yesVotes;
        uint256 noVotes;
        bool finalized;
        uint256 startBlock;
        uint256 endBlock;
        uint256 quorumPercentage;
        
        mapping(address => bool) hasVoted;
    }
    
    Proposal[] public proposals;
    
    event ProposalCreated(uint256 indexed proposalId, string description, uint256 startBlock, uint256 endBlock, uint256 quorumPercentage);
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
        ERC20Votes _token
    ) {
        name = _name;
        token = _token;
        owner = msg.sender;
    }
    /// @dev One block is 12 seconds
    /// @param description Short description of the proposal
    /// @param startBlocksDelay Number of blocks to wait before voting starts
    /// @param votingPeriod Number of blocks for voting
    /// @param quorumPercentage Percentage of tokens required to pass a proposal
    function createProposal(string calldata description, uint256 startBlocksDelay, uint256 votingPeriod, uint256 quorumPercentage) external {
        require(token.balanceOf(msg.sender) > 0, "Must own tokens to propose");
        
        uint256 proposalId = proposals.length;
        Proposal storage newProposal = proposals.push();
        newProposal.description = description;
        newProposal.startBlock = block.number + startBlocksDelay;
        newProposal.endBlock = newProposal.startBlock + votingPeriod;
        newProposal.quorumPercentage = quorumPercentage;
        
        emit ProposalCreated(proposalId, description, newProposal.startBlock, newProposal.endBlock, quorumPercentage);
    }
    
    function voteFor(address voter, uint256 proposalId, bool isFor) external nonReentrant {
        if (proposalId >= proposals.length) revert InvalidProposal();
        
        Proposal storage proposal = proposals[proposalId];
        
        require(block.number >= proposal.startBlock, "Voting not started");
        require(block.number <= proposal.endBlock, "Voting ended");
        require(!proposal.hasVoted[voter], "Already voted");
        // Use voting power at the time the proposal was created
        uint256 weight = token.getPastVotes(voter, proposal.startBlock);
        require(weight > 0, "No voting power");
        
        proposal.hasVoted[voter] = true;
        
        if (isFor) {
            proposal.yesVotes += weight;
        } else {
            proposal.noVotes += weight;
        }
        
        emit VoteCast(proposalId, voter, isFor, weight);
    }
    
    function finalizeProposal(uint256 proposalId) external nonReentrant {
        if (proposalId >= proposals.length) revert InvalidProposal();
        
        Proposal storage proposal = proposals[proposalId];
        
        if (proposal.finalized) revert ProposalAlreadyFinalized();
        if (block.number <= proposal.endBlock) revert VotingStillActive();
        
        uint256 totalVotes = proposal.yesVotes + proposal.noVotes;
        uint256 totalSupplyAtSnapshot = token.getPastTotalSupply(proposal.startBlock);
        bool quorumReached = (totalVotes * 100) >= (totalSupplyAtSnapshot * proposal.quorumPercentage);
        bool passed = quorumReached && proposal.yesVotes > proposal.noVotes;
        
        proposal.finalized = true;
        
        emit ProposalFinalized(proposalId, passed);
    }
    
    function getProposal(uint256 proposalId) external view returns (
        string memory description,
        uint256 yesVotes,
        uint256 noVotes,
        bool finalized,
        uint256 startBlock,
        uint256 endBlock,
        uint256 quorumPercentage
    ) {
        if (proposalId >= proposals.length) revert InvalidProposal();
        
        Proposal storage proposal = proposals[proposalId];
        
        return (
            proposal.description,
            proposal.yesVotes,
            proposal.noVotes,
            proposal.finalized,
            proposal.startBlock,
            proposal.endBlock,
            proposal.quorumPercentage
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
    
    function quorum(uint256 proposalId) public view returns (uint256) {
        uint256 totalSupplyAtSnapshot = token.getPastTotalSupply(proposals[proposalId].startBlock);
        return (totalSupplyAtSnapshot * proposals[proposalId].quorumPercentage) / 100;
    }
}
