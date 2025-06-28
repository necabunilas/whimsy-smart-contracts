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
error InsufficientSupermajority();
error QuorumNotMet();

contract WhimsyPropertyGovernance is ReentrancyGuard {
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
        string description;
        uint256 yesVotes;
        uint256 noVotes;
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
        uint256 startBlock,
        uint256 endBlock,
        uint256 quorumPercentage,
        bool useScaledVoting
    );
    event VoteCast(
        uint256 indexed proposalId,
        address indexed voter,
        bool support,
        uint256 weight,
        uint256 adjustedWeight
    );
    event ProposalFinalized(
        uint256 indexed proposalId,
        bool passed,
        bool quorumMet,
        bool supermajorityMet
    );
    event OwnershipTransferred(
        address indexed previousOwner,
        address indexed newOwner
    );
    event GovernanceModeChanged(bool indexed scaledVoting);

    // @notice modifier to restrict access to owner only
    modifier onlyOwner() {
        if (msg.sender != owner) {
            revert CallerNotOwner();
        }
        _;
    }

    constructor(string memory _name, ERC20Votes _token) {
        name = _name;
        token = _token;
        owner = msg.sender;
    }

    /// @notice Calculate voting power based on ownership percentage using the scaled governance mechanism
    /// @param ownershipBasisPoints Ownership percentage in basis points (10000 = 100%)
    /// @return votingPowerBasisPoints Voting power in basis points
    function calculateVotingPower(
        uint256 ownershipBasisPoints
    ) public pure returns (uint256 votingPowerBasisPoints) {
        if (ownershipBasisPoints >= 1500) {
            // >= 15%
            // Apply logarithmic scaling: 0.15 + (0.45 * ln(ownership/0.15))
            // Convert to basis points and use fixed-point math
            uint256 ratio = (ownershipBasisPoints * 1e18) / 1500; // ownership/0.15 in 18 decimals
            int256 lnRatio = ln(ratio); // Natural log with 18 decimals
            int256 scaledPower = 1500 + (4500 * lnRatio) / 1e18; // 0.15 + 0.45 * ln(ratio) in basis points

            // Cap at maximum reasonable value and ensure non-negative
            if (scaledPower > 6000) scaledPower = 6000; // Cap at 60%
            if (scaledPower < 1500) scaledPower = 1500; // Minimum 15%

            return uint256(scaledPower);
        } else if (ownershipBasisPoints >= 10) {
            // >= 0.1%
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
    function hasLargeHolders(
        uint256 snapshotBlock
    ) public view returns (bool hasLargeHolder) {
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
    function calculateTotalAdjustedVotingPower(
        uint256 snapshotBlock
    ) public view returns (uint256 totalAdjusted) {
        uint256 totalSupply = token.getPastTotalSupply(snapshotBlock);

        // This is a simplified calculation - in practice, you'd need to iterate through all holders
        // For now, we'll approximate based on the assumption that the adjustment
        // reduces total voting power proportionally
        return totalSupply; // Placeholder - would need holder enumeration in full implementation
    }

    /// @dev One block is 12 seconds
    /// @param description Short description of the proposal
    /// @param startBlocksDelay Number of blocks to wait before voting starts
    /// @param votingPeriod Number of blocks for voting
    /// @param quorumPercentage Percentage of tokens required to pass a proposal
    function createProposal(
        string calldata description,
        uint256 startBlocksDelay,
        uint256 votingPeriod,
        uint256 quorumPercentage
    ) external {
        require(token.balanceOf(msg.sender) > 0, "Must own tokens to propose");

        uint256 proposalId = proposals.length;
        Proposal storage newProposal = proposals.push();
        newProposal.description = description;
        newProposal.startBlock = block.number + startBlocksDelay;
        newProposal.endBlock = newProposal.startBlock + votingPeriod;
        newProposal.quorumPercentage = quorumPercentage;

        // Determine if scaled voting should be used
        newProposal.useScaledVoting = hasLargeHolders(newProposal.startBlock);

        if (newProposal.useScaledVoting) {
            newProposal
                .totalAdjustedVotingPower = calculateTotalAdjustedVotingPower(
                newProposal.startBlock
            );
        }

        emit ProposalCreated(
            proposalId,
            description,
            newProposal.startBlock,
            newProposal.endBlock,
            quorumPercentage,
            newProposal.useScaledVoting
        );
    }

    function voteFor(
        address voter,
        uint256 proposalId,
        bool isFor
    ) external nonReentrant {
        if (proposalId >= proposals.length) revert InvalidProposal();

        Proposal storage proposal = proposals[proposalId];

        require(block.number >= proposal.startBlock, "Voting not started");
        require(block.number <= proposal.endBlock, "Voting ended");
        require(!proposal.hasVoted[voter], "Already voted");

        uint256 tokenBalance = token.getPastVotes(voter, proposal.startBlock);
        require(tokenBalance > 0, "No voting power");

        uint256 adjustedWeight = tokenBalance;
        uint256 votingBasePoints = 10000;
        // Apply scaled voting if enabled for this proposal
        if (proposal.useScaledVoting) {
            uint256 totalSupply = token.getPastTotalSupply(proposal.startBlock);
            uint256 ownershipBasisPoints = (tokenBalance * 10000) / totalSupply;
            uint256 votingPowerBasisPoints = calculateVotingPower(
                ownershipBasisPoints
            );
            adjustedWeight =
                (totalSupply * votingPowerBasisPoints) /
                votingBasePoints;
        }

        proposal.hasVoted[voter] = true;

        if (isFor) {
            proposal.yesVotes += adjustedWeight;
        } else {
            proposal.noVotes += adjustedWeight;
        }

        emit VoteCast(proposalId, voter, isFor, tokenBalance, adjustedWeight);
    }

    function finalizeProposal(uint256 proposalId) external nonReentrant {
        if (proposalId >= proposals.length) revert InvalidProposal();

        Proposal storage proposal = proposals[proposalId];

        if (proposal.finalized) revert ProposalAlreadyFinalized();
        if (block.number <= proposal.endBlock) revert VotingStillActive();

        uint256 totalVotes = proposal.yesVotes + proposal.noVotes;
        uint256 totalSupplyAtSnapshot = proposal.useScaledVoting
            ? proposal.totalAdjustedVotingPower
            : token.getPastTotalSupply(proposal.startBlock);

        // Check quorum
        bool quorumReached = (totalVotes * 100) >=
            (totalSupplyAtSnapshot * proposal.quorumPercentage);

        // Soft quorum mechanism - if regular quorum not met, check minimum participation
        bool softQuorumMet = false;
        if (!quorumReached) {
            uint256 participationPercentage = (totalVotes * 100) /
                totalSupplyAtSnapshot;
            softQuorumMet =
                participationPercentage >= MIN_PARTICIPATION_THRESHOLD;
        }

        // Check supermajority (60% of votes cast must be in favor)
        bool supermajorityMet = (proposal.yesVotes * 100) >=
            (totalVotes * SUPERMAJORITY_THRESHOLD);

        // Proposal passes if:
        // 1. (Quorum reached OR soft quorum met) AND
        // 2. Supermajority of yes votes AND
        // 3. More yes than no votes
        bool passed = (quorumReached || softQuorumMet) &&
            supermajorityMet &&
            proposal.yesVotes > proposal.noVotes;

        proposal.finalized = true;

        emit ProposalFinalized(
            proposalId,
            passed,
            quorumReached || softQuorumMet,
            supermajorityMet
        );
    }

    function getProposal(
        uint256 proposalId
    )
        external
        view
        returns (
            string memory description,
            uint256 yesVotes,
            uint256 noVotes,
            bool finalized,
            uint256 startBlock,
            uint256 endBlock,
            uint256 quorumPercentage,
            bool useScaledVoting,
            uint256 totalAdjustedVotingPower
        )
    {
        if (proposalId >= proposals.length) revert InvalidProposal();

        Proposal storage proposal = proposals[proposalId];

        return (
            proposal.description,
            proposal.yesVotes,
            proposal.noVotes,
            proposal.finalized,
            proposal.startBlock,
            proposal.endBlock,
            proposal.quorumPercentage,
            proposal.useScaledVoting,
            proposal.totalAdjustedVotingPower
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
        Proposal storage proposal = proposals[proposalId];
        uint256 totalSupplyAtSnapshot = proposal.useScaledVoting
            ? proposal.totalAdjustedVotingPower
            : token.getPastTotalSupply(proposal.startBlock);
        return (totalSupplyAtSnapshot * proposal.quorumPercentage) / 100;
    }

    /// @notice Get voting power for a specific address at a given block
    /// @param voter Address to check voting power for
    /// @param blockNumber Block number for the snapshot
    /// @return votingPower Voting power (adjusted if scaled voting is active)
    function getVotingPower(
        address voter,
        uint256 blockNumber
    ) external view returns (uint256 votingPower) {
        uint256 tokenBalance = token.getPastVotes(voter, blockNumber);

        if (hasLargeHolders(blockNumber)) {
            uint256 totalSupply = token.getPastTotalSupply(blockNumber);
            uint256 ownershipBasisPoints = (tokenBalance * 10000) / totalSupply;
            uint256 votingPowerBasisPoints = calculateVotingPower(
                ownershipBasisPoints
            );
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
