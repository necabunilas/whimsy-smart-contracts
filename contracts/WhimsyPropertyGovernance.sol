// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Votes.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "./interfaces/IWhimsyPropertyToken.sol";

contract WhimsyPropertyGovernance is ReentrancyGuard {
    ERC20Votes public immutable voteToken;
    IWhimsyPropertyToken public immutable propertyToken;

    uint256 public constant SUPERMAJORITY_THRESHOLD = 60;
    uint256 public constant MIN_PARTICIPATION_THRESHOLD = 10;
    uint256 public constant LARGE_HOLDER_THRESHOLD = 15;
    uint256 public constant MIN_VOTING_POWER = 1;

    struct Proposal {
        string description;
        address proposer;
        uint256 startBlock;
        uint256 start;
        uint256 end;
        uint256 quorum;
        uint256 yesVotes;
        uint256 noVotes;
        bool useScaledVoting;
        uint256 totalVotingSupply;
        // bool hasPassed;
    }

    mapping(uint256 => Proposal) public proposals;
    mapping(uint256 => bool) public finalized;
    mapping(uint256 => bool) public passed;
    string public name;

    mapping(uint256 => mapping(address => bool)) public hasVoted;
    uint256 public proposalCounter;

    modifier validProposal(uint256 proposalId) {
        require(
            proposalId > 0 && proposalId <= proposalCounter,
            "Invalid Proposal ID"
        );

        _;
    }

    constructor(string memory _name, address _token) {
        name = _name;
        voteToken = ERC20Votes(_token);
        propertyToken = IWhimsyPropertyToken(_token);
    }

    function checkIfScaledVotingIsNeeded() internal returns (bool) {
        address propertySeller = propertyToken.propertySeller();
        uint256 sellerBalance = voteToken.getPastVotes(
            propertySeller,
            block.number
        );
        uint256 totalSupply = voteToken.getPastTotalSupply(block.number);
        uint256 largeTokenAmount = (totalSupply * LARGE_HOLDER_THRESHOLD) / 100;

        return sellerBalance >= largeTokenAmount;
    }

    function getTotalVotingSupply() internal returns (uint256) {
        address propertySeller = propertyToken.propertySeller();
        uint256 currentSellerBalance = voteToken.getPastVotes(
            propertySeller,
            block.number
        );
        uint256 totalSupply = voteToken.getPastTotalSupply(block.number);

        //subtract current seller balance since we know only the seller can have more than 15%
        totalSupply -= currentSellerBalance;

        uint256 sellerVotingPower = getVotingPower(
            propertySeller,
            block.number
        );

        totalSupply += sellerVotingPower;

        return totalSupply;
    }

    function getVotingPower(
        address voter,
        uint256 blockNumber
    ) public view returns (uint256) {
        //TODO: apply the new function;
        return voteToken.getPastVotes(voter, blockNumber);
    }

    function createProposal(
        string calldata description,
        uint256 start,
        uint256 end,
        uint256 requiredQuorum
    ) public {
        address proposer = msg.sender;

        require(
            voteToken.balanceOf(proposer) > 0,
            "Must own tokens to propose"
        );

        uint256 proposalId = proposalCounter + 1;
        bool useScaledVoting = checkIfScaledVotingIsNeeded();
        uint256 totalVotingSupply = getTotalVotingSupply();

        Proposal memory newProposal = Proposal(
            description,
            proposer,
            block.number,
            start,
            end,
            requiredQuorum,
            0,
            0,
            useScaledVoting,
            totalVotingSupply
        );

        proposals[proposalId] = newProposal;
        proposalCounter += 1;
    }

    function voteFor(
        uint256 proposalId,
        bool isFor
    ) public validProposal(proposalId) {
        address voter = msg.sender;

        Proposal storage currentProposal = proposals[proposalId];

        require(currentProposal.start <= block.timestamp, "Voting not started");
        require(currentProposal.end > block.timestamp, "Voting ended");
        require(hasVoted[proposalId][voter], "Already Voted");

        uint256 tokenBalance = voteToken.getPastVotes(
            voter,
            currentProposal.startBlock
        );

        require(tokenBalance > 0, "No voting power");

        uint256 voteCount = tokenBalance;

        if (currentProposal.useScaledVoting) {
            voteCount = getVotingPower(voter, currentProposal.startBlock);
        }

        hasVoted[proposalId][voter] = true;

        if (isFor) {
            currentProposal.yesVotes += voteCount;
        } else {
            currentProposal.noVotes += voteCount;
        }
    }

    function finalizeProposal(
        uint256 proposalId
    ) public validProposal(proposalId) {
        Proposal storage proposal = proposals[proposalId];

        require(!finalized[proposalId], "Proposal already finalized");
        require(proposal.end > block.timestamp, "Voting still active");

        bool quorumMet = false;
        uint256 totalVotes = proposal.yesVotes + proposal.noVotes;
        uint256 totalQuoromCount = (proposal.quorum *
            proposal.totalVotingSupply) / 100;

        if (totalVotes >= totalQuoromCount) {
            quorumMet = true;
        } else {
            uint256 softQuorom = (proposal.totalVotingSupply *
                MIN_PARTICIPATION_THRESHOLD) / 100;
            if (totalVotes >= softQuorom) {
                quorumMet = true;
            }
        }

        if (quorumMet) {
            uint256 superMajorityVotes = (totalVotes *
                SUPERMAJORITY_THRESHOLD) / 100;

            if (
                proposal.yesVotes >= superMajorityVotes &&
                proposal.yesVotes > proposal.noVotes
            ) {
                passed[proposalId] = true;
            }
        }

        finalized[proposalId] = true;
    }
}
