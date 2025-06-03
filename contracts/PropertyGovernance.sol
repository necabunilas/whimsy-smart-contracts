// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Votes.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "hardhat/console.sol";
// Custom errors
error CallerNotOwner();
error InvalidProposal();
error ProposalAlreadyFinalized();
error VotingStillActive();
error NoVotingPower();
error AlreadyVoted();
error InvalidOption();

contract PropertyGovernance is ReentrancyGuard {
    // Token used for voting
    ERC20Votes public immutable token;
    
    string public name;
    address public owner;
    
    // Governance parameters
    uint256 public constant SUPERMAJORITY_THRESHOLD = 60; // 60% supermajority required
    uint256 public constant LARGE_HOLDER_THRESHOLD = 15; // 15% threshold for scaled voting
    uint256 public constant MIN_PARTICIPATION_THRESHOLD = 10; // 10% minimum participation for soft quorum
    uint256 public constant MIN_VOTING_POWER = 1; // 0.001% minimum voting power (in basis points)
    
    struct Proposal {
        string description;            // e.g. “Question 1: How to distribute net income?”
        string[] options;              // e.g. ["Accumulate", "Distribute", "Accelerate paydown"]
        uint256[] optionVotes;         // same length as `options`, tracks weighted votes for each option
        bool finalized;
        uint256 startBlock;
        uint256 endBlock;
        uint256 quorumPercentage;
        bool useScaledVoting; // Whether this proposal uses scaled voting
        uint256 totalAdjustedVotingPower; // Total adjusted voting power at snapshot
        
        mapping(address => bool) hasVoted;
    }
    
    Proposal[] public proposals;
    
    event ProposalCreated(
        uint256 indexed proposalId,
        string description,
        string[] options,
        uint256 startBlock,
        uint256 endBlock,
        uint256 quorumPercentage,
        bool useScaledVoting
    );
    event VoteCast(
        uint256 indexed proposalId,
        address indexed voter,
        uint256 optionIndex,
        uint256 rawWeight,
        uint256 adjustedWeight
    );
    /// Emitted when a proposal is finalized. We include the final tallies for every option.
    event ProposalFinalized(
        uint256 indexed proposalId,
        uint256[] finalOptionVotes, 
        bool quorumMet,
        bool supermajorityMet
    );
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event GovernanceModeChanged(bool indexed scaledVoting);
    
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

    /// @notice Calculate voting power based on ownership percentage using the scaled governance mechanism
    /// @param ownershipBasisPoints Ownership percentage in basis points (10000 = 100%)
    /// @return votingPowerBasisPoints Voting power in basis points
    function calculateVotingPower(uint256 ownershipBasisPoints) public pure returns (uint256 votingPowerBasisPoints) {
        if (ownershipBasisPoints >= 1500) { // >= 15%
            // Apply logarithmic scaling: 0.15 + (0.45 * ln(ownership/0.15))
            // Convert to basis points and use fixed-point math
            uint256 ratio = (ownershipBasisPoints * 1e18) / 1500; // ownership/0.15 in 18 decimals
            int256 lnRatio = ln(ratio); // Natural log with 18 decimals
            int256 scaledPower = 1500 + (4500 * lnRatio) / 1e18; // 0.15 + 0.45 * ln(ratio) in basis points
            
            // Cap at maximum reasonable value and ensure non-negative
            if (scaledPower > 6000) scaledPower = 6000; // Cap at 60%
            if (scaledPower < 1500) scaledPower = 1500; // Minimum 15%
            
            return uint256(scaledPower);
        } else if (ownershipBasisPoints >= 10) { // >= 0.1%
            return ownershipBasisPoints; // 1:1 voting power
        } else {
            return MIN_VOTING_POWER; // Minimum 0.001%
        }
    }
    
    /// @notice Approximate natural logarithm using Taylor series (for values around 1)
    /// @param x Input value in 18 decimals
    /// @return result Natural log in 18 decimals
    function ln(uint256 x) internal pure returns (int256 result) {
        require(x > 0, "ln: input must be positive");
        
        // For x close to 1, use ln(1+y) ≈ y - y²/2 + y³/3 - y⁴/4 + ...
        // Convert to ln(x) = ln(1 + (x-1))
        int256 y = int256(x) - 1e18; // x - 1 in 18 decimals
        
        if (y == 0) return 0;
        
        // Use Taylor series approximation
        int256 term = y;
        result = term;
        
        for (uint256 i = 2; i <= 10; i++) {
            term = (term * y) / 1e18;
            if (i % 2 == 0) {
                result -= term / int256(i);
            } else {
                result += term / int256(i);
            }
        }
    }
    
    /// @notice Check if any holder has more than 15% of tokens
    /// @param snapshotBlock Block number for the snapshot
    /// @return hasLargeHolder True if any holder has >15% of tokens
    function hasLargeHolders(uint256 snapshotBlock) public view returns (bool hasLargeHolder) {
        // This is a simplified check - in practice, you might want to maintain
        // a registry of large holders or implement a more efficient method
        uint256 totalSupply = token.getPastTotalSupply(snapshotBlock);
        uint256 threshold = (totalSupply * LARGE_HOLDER_THRESHOLD) / 100;
        
        // Check owner's balance (assuming owner is likely to be a large holder)
        if (token.getPastVotes(owner, snapshotBlock) > threshold) {
            return true;
        }
        
        // Note: In a full implementation, you might want to check other known large holders
        // or implement an event-based tracking system
        return false;
    }
    
    /// @notice Calculate total adjusted voting power for scaled voting
    /// @param snapshotBlock Block number for the snapshot
    /// @return totalAdjusted Total adjusted voting power in basis points
    function calculateTotalAdjustedVotingPower(uint256 snapshotBlock) public view returns (uint256 totalAdjusted) {
        uint256 totalSupply = token.getPastTotalSupply(snapshotBlock);
        
        // This is a simplified calculation - in practice, you'd need to iterate through all holders
        // For now, we'll approximate based on the assumption that the adjustment
        // reduces total voting power proportionally
        return totalSupply; // Placeholder - would need holder enumeration in full implementation
    }

    // ----------------------------
    // Create a new multi‐option proposal
    // ----------------------------
    /// @param description        Short description of the question/policy
    /// @param optionList         Array of strings, one for each choice
    /// @param startBlocksDelay   How many blocks from now until voting opens
    /// @param votingPeriod       How many blocks voting remains open
    /// @param quorumPercentage   What % of total supply must vote (hard quorum)
    function createProposal(string calldata description, string[] calldata optionList, uint256 startBlocksDelay, uint256 votingPeriod, uint256 quorumPercentage) external {
         // Must hold tokens to propose
        require(token.balanceOf(msg.sender) > 0, "Must own tokens to propose");
        // Must supply at least two options
        require(optionList.length >= 2, "Need at least two options");

        uint256 proposalId = proposals.length;
        Proposal storage p = proposals.push();

        p.description = description;
        p.startBlock = block.number + startBlocksDelay;
        p.endBlock = p.startBlock + votingPeriod;
        p.quorumPercentage = quorumPercentage;

        // Copy each option string into storage and initialize vote tally to zero
        for (uint256 i = 0; i < optionList.length; i++) {
            p.options.push(optionList[i]);
            p.optionVotes.push(0);
        }

        // Decide if scaled voting applies at snapshot
        p.useScaledVoting = hasLargeHolders(p.startBlock);
        if (p.useScaledVoting) {
            p.totalAdjustedVotingPower = calculateTotalAdjustedVotingPower(p.startBlock);
        }

        emit ProposalCreated(
            proposalId,
            description,
            optionList,
            p.startBlock,
            p.endBlock,
            quorumPercentage,
            p.useScaledVoting
        );
    }
    
     // ----------------------------
    // Cast a vote for a given optionIndex
    // ----------------------------
    /// @param proposalId    Which proposal to vote on
    /// @param optionIndex   Index into p.options (0 ≤ optionIndex < p.options.length)
    function voteOption(uint256 proposalId, uint256 optionIndex) external nonReentrant {
        if (proposalId >= proposals.length) revert InvalidProposal();
        Proposal storage p = proposals[proposalId];

        // Only during the voting window
        require(block.number >= p.startBlock, "Voting not started");
        require(block.number <= p.endBlock, "Voting ended");

        // Only one vote per address, per proposal
        if (p.hasVoted[msg.sender]) revert AlreadyVoted();

        // Must have had nonzero balance at snapshot
        uint256 rawBalance = token.getPastVotes(msg.sender, p.startBlock);
        if (rawBalance == 0) revert NoVotingPower();

        // Must pick a valid option index
        if (optionIndex >= p.options.length) revert InvalidOption();

        // Compute adjusted voting weight
        uint256 adjustedWeight = rawBalance;
        if (p.useScaledVoting) {
            uint256 totalSupply = token.getPastTotalSupply(p.startBlock);
            uint256 ownershipBP = (rawBalance * 10000) / totalSupply;
            uint256 votingBP = calculateVotingPower(ownershipBP);
            adjustedWeight = (totalSupply * votingBP) / 10000;
        }

        // Record the vote
        p.hasVoted[msg.sender] = true;
        p.optionVotes[optionIndex] += adjustedWeight;

        emit VoteCast(proposalId, msg.sender, optionIndex, rawBalance, adjustedWeight);
    }
    
    // ----------------------------
    // Finalize a multi‐option proposal
    // ----------------------------
    /// Marks it finalized and emits all vote tallies.
    function finalizeProposal(uint256 proposalId) external nonReentrant {
        if (proposalId >= proposals.length) revert InvalidProposal();
        Proposal storage p = proposals[proposalId];

        if (p.finalized) revert ProposalAlreadyFinalized();
        if (block.number <= p.endBlock) revert VotingStillActive();

        // Tally total votes cast
        uint256 totalCast = 0;
        for (uint256 i = 0; i < p.optionVotes.length; i++) {
            totalCast += p.optionVotes[i];
        }

        // Determine total supply‐at‐snapshot (adjusted or raw)
        uint256 supplyAtSnapshot = p.useScaledVoting
            ? p.totalAdjustedVotingPower
            : token.getPastTotalSupply(p.startBlock);

        // Hard quorum check: totalCast ≥ quorumPercentage% of supplyAtSnapshot
        bool quorumReached = (totalCast * 100) >= (supplyAtSnapshot * p.quorumPercentage);

        // Soft quorum fallback if hard quorum fails
        bool softReached = false;
        if (!quorumReached) {
            uint256 participationPct = (totalCast * 100) / supplyAtSnapshot;
            softReached = participationPct >= MIN_PARTICIPATION_THRESHOLD;
        }

        // Supermajority check: does the top‐voted option have ≥ 60% of all votes cast?
        // (Find the largest `optionVotes[i]` first.)
        uint256 maxVotes = 0;
        for (uint256 i = 0; i < p.optionVotes.length; i++) {
            if (p.optionVotes[i] > maxVotes) {
                maxVotes = p.optionVotes[i];
            }
        }
        // Was 60% supermajority of all votes cast?
        bool supermajority = totalCast > 0 && (maxVotes * 100) >= (totalCast * SUPERMAJORITY_THRESHOLD);

        p.finalized = true;

        // Emit final tallies and flags; off‐chain logic can pick “which index i had maxVotes”
        emit ProposalFinalized(proposalId, p.optionVotes, (quorumReached || softReached), supermajority);
    }
    
    /// Returns everything except the mapping and dynamic arrays must be read separately.
    function getProposalBasics(uint256 proposalId)
        external
        view
        returns (
            string memory description,
            uint256 startBlock,
            uint256 endBlock,
            uint256 quorumPercentage,
            bool useScaledVoting,
            uint256 totalAdjustedVotingPower,
            bool finalized,
            uint256 optionsCount
        )
    {
        if (proposalId >= proposals.length) revert InvalidProposal();
        Proposal storage p = proposals[proposalId];
        return (
            p.description,
            p.startBlock,
            p.endBlock,
            p.quorumPercentage,
            p.useScaledVoting,
            p.totalAdjustedVotingPower,
            p.finalized,
            p.options.length
        );
    }

    /// Fetch a single option’s description
    function getProposalOption(uint256 proposalId, uint256 optionIndex)
        external
        view
        returns (string memory)
    {
        if (proposalId >= proposals.length) revert InvalidProposal();
        Proposal storage p = proposals[proposalId];
        if (optionIndex >= p.options.length) revert InvalidOption();
        return p.options[optionIndex];
    }

    /// Fetch a single option’s final vote tally (0 if not yet voted/finalized)
    function getOptionVotes(uint256 proposalId, uint256 optionIndex)
        external
        view
        returns (uint256)
    {
        if (proposalId >= proposals.length) revert InvalidProposal();
        Proposal storage p = proposals[proposalId];
        if (optionIndex >= p.optionVotes.length) revert InvalidOption();
        return p.optionVotes[optionIndex];
    }

    /// Fetch whether an address has voted on a given proposal
    function hasVotedOn(uint256 proposalId, address voter) external view returns (bool) {
        if (proposalId >= proposals.length) revert InvalidProposal();
        return proposals[proposalId].hasVoted[voter];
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
        Proposal storage proposal = proposals[proposalId];
        uint256 totalSupplyAtSnapshot = proposal.useScaledVoting ? 
            proposal.totalAdjustedVotingPower : 
            token.getPastTotalSupply(proposal.startBlock);
        return (totalSupplyAtSnapshot * proposal.quorumPercentage) / 100;
    }
    
    /// @notice Get voting power for a specific address at a given block
    /// @param voter Address to check voting power for
    /// @param blockNumber Block number for the snapshot
    /// @return votingPower Voting power (adjusted if scaled voting is active)
    function getVotingPower(address voter, uint256 blockNumber) external view returns (uint256 votingPower) {
        uint256 tokenBalance = token.getPastVotes(voter, blockNumber);
        
        if (hasLargeHolders(blockNumber)) {
            uint256 totalSupply = token.getPastTotalSupply(blockNumber);
            uint256 ownershipBasisPoints = (tokenBalance * 10000) / totalSupply;
            uint256 votingPowerBasisPoints = calculateVotingPower(ownershipBasisPoints);
            return (totalSupply * votingPowerBasisPoints) / 10000;
        } else {
            return tokenBalance;
        }
    }
    
    /// @notice Check if governance is currently using scaled voting
    /// @return isScaled True if scaled voting is active
    function isScaledVotingActive() external view returns (bool isScaled) {
        return hasLargeHolders(block.number);
    }
}
