const { expect } = require("chai");
const { ethers } = require("hardhat");
import { Signer } from "ethers";
import {
  MockERC20,
  PropertyTokenAdmin,
  MockERC20__factory,
  PropertyTokenAdmin__factory,
  PropertyTokenFactory__factory,
  PropertyTokenFactory,
  PropertyToken,
  PropertyToken__factory,
  PropertyGovernance,
  PropertyGovernance__factory,
} from "../typechain-types";

// Utils
async function callTokenFunctionUsingTokenAdmin(
  tokenAdminContract: PropertyTokenAdmin,
  admin: Signer,
  propertyId: bigint,
  token: PropertyToken,
  functionName: any,
  args: any
) {
  try {
    const callData = token.interface.encodeFunctionData(functionName, args);

    await tokenAdminContract
      .connect(admin)
      .callPropertyToken(propertyId, callData);
  } catch (e) {
    console.error(e);
    throw e;
  }
}

describe("PropertyToken Test", function () {
  let token;
  let usdcContract: MockERC20;
  let owner: Signer,
    seller: Signer,
    admin: Signer,
    buyer: Signer,
    newSeller: Signer,
    otherAccount: Signer,
    buyer2: Signer,
    buyer3: Signer,
    buyer4: Signer,
    buyer5: Signer,
    signer: Signer;
  const USDC_DECIMALS = 6;
  const PROPERTY_TOKEN_DECIMALS = 18;
  const PROPERTY_TOKEN_NAME = "TestProp";
  const PROPERTY_TOKEN_SYMBOL = "TP";
  const PROPERTY_TOKEN_INITIAL_SUPPLY = ethers.parseUnits(
    "100",
    PROPERTY_TOKEN_DECIMALS
  );
  const PROPERTY_TOKEN_TARGET_SELLER_OWNERSHIP_PERCENT = 25;
  const PROPERTY_TOKEN_TARGET_SELLER_OWNERSHIP = ethers.parseUnits(
    PROPERTY_TOKEN_TARGET_SELLER_OWNERSHIP_PERCENT.toString(),
    PROPERTY_TOKEN_DECIMALS
  );
  const PROPERTY_TOKEN_TOKEN_PRICE = ethers.parseUnits("1", USDC_DECIMALS);
  const DEFAULT_START_DELAY = 20;
  const DEFAULT_VOTING_PERIOD_IN_BLOCKS = 40;
  const DEFAULT_QUORUM_PERCENTAGE = 50;
  const DEFAULT_PROPOSAL_NAME = "Test Proposal";

  let tokenAdminContract: PropertyTokenAdmin;

  let tokenPrice: bigint;
  let propertyId: bigint;
  let totalSupply: bigint;

  let propertyGovernance: PropertyGovernance;
  let propertyGovernanceContract: PropertyGovernance__factory;

  const PROPERTY_GOVERNANCE_NAME = "PropertyGovernance #1";

  beforeEach(async function () {
    [
      owner,
      seller,
      admin,
      buyer,
      newSeller,
      otherAccount,
      signer,
      buyer2,
      buyer3,
      buyer4,
      buyer5,
    ] = await ethers.getSigners();

    // Deploy Mock USDC
    const MockERC20: MockERC20__factory = await ethers.getContractFactory(
      "MockERC20",
      owner
    );

    usdcContract = await MockERC20.deploy();
    await usdcContract.waitForDeployment();

    // Deploy PropertyTokenFactory
    const PropertyTokenFactory: PropertyTokenFactory__factory =
      await ethers.getContractFactory("PropertyTokenFactory");

    const propertyTokenFactory: PropertyTokenFactory =
      await PropertyTokenFactory.connect(admin).deploy(
        await admin.getAddress()
      );

    await propertyTokenFactory.waitForDeployment();

    // Deploy PropertyTokenAdmin
    const TokenAdmin: PropertyTokenAdmin__factory =
      await ethers.getContractFactory("PropertyTokenAdmin");

    tokenAdminContract = await TokenAdmin.connect(admin).deploy(
      await admin.getAddress(),
      await usdcContract.getAddress(),
      await propertyTokenFactory.getAddress()
    );
    await tokenAdminContract.waitForDeployment();

    // Set up property token factory to use the token admin
    await propertyTokenFactory
      .connect(admin)
      .setPropertyTokenAdminAddress(await tokenAdminContract.getAddress());

    // Deploy PropertyToken
    const txn = await tokenAdminContract
      .connect(admin)
      .deployPropertyToken(
        PROPERTY_TOKEN_NAME,
        PROPERTY_TOKEN_SYMBOL,
        PROPERTY_TOKEN_INITIAL_SUPPLY,
        seller,
        PROPERTY_TOKEN_TARGET_SELLER_OWNERSHIP,
        PROPERTY_TOKEN_TOKEN_PRICE
      );

    // Get the contract address for the new token to create contract object
    const receipt = await txn.wait();
    const logs = receipt?.logs;
    const iface = tokenAdminContract.interface;
    const newPropertyLog = logs?.find((log) => {
      try {
        const parsed = iface.parseLog(log);
        return parsed?.name === "NewProperty";
      } catch (e) {
        return false;
      }
    });

    if (!newPropertyLog) {
      throw new Error("NewProperty log not found");
    }
    const parsedLog = iface.parseLog(newPropertyLog);
    if (!parsedLog) {
      throw new Error("Parsed log not found");
    }

    const newTokenAddress = parsedLog.args.tokenAddress;
    token = await ethers.getContractAt("PropertyToken", newTokenAddress);

    // Get the property ID for our token
    const propertyCount = await tokenAdminContract.getTokenCount();
    propertyId = propertyCount; // Use the last deployed token's ID

    // Calculate appropriate values based on seller's balance
    const sellerBalance = await token.balanceOf(await seller.getAddress());
    totalSupply = await token.totalSupply();

    // Target seller ownership is 25% of total supply (different from previous test)
    const targetSellerOwnership =
      (BigInt(totalSupply) *
        BigInt(PROPERTY_TOKEN_TARGET_SELLER_OWNERSHIP_PERCENT)) /
      100n;

    // Token for sale is sellerBalance - targetSellerOwnership
    const tokensForSale = sellerBalance - targetSellerOwnership;

    tokenPrice = ethers.parseUnits(PROPERTY_TOKEN_TOKEN_PRICE.toString(), 6);

    await callTokenFunctionUsingTokenAdmin(
      tokenAdminContract,
      admin,
      propertyId,
      token,
      "setSaleParameters",
      [tokensForSale, tokenPrice, targetSellerOwnership]
    );

    const buyerMaxPercent = 15n;
    const buyerMaxTokens =
      (BigInt(await token.totalSupply()) * buyerMaxPercent) / 100n;
    const buyerMaxCost = buyerMaxTokens * ethers.parseUnits("3", 6);

    await usdcContract.mint(await buyer.getAddress(), buyerMaxCost);

    await usdcContract.mint(await buyer2.getAddress(), buyerMaxCost);

    await usdcContract.mint(await buyer3.getAddress(), buyerMaxCost);

    await usdcContract.mint(await buyer4.getAddress(), buyerMaxCost);

    await usdcContract.mint(await buyer5.getAddress(), buyerMaxCost);

    await usdcContract.connect(buyer).approve(token.target, buyerMaxCost);
    await usdcContract.connect(buyer2).approve(token.target, buyerMaxCost);
    await usdcContract.connect(buyer3).approve(token.target, buyerMaxCost);
    await usdcContract.connect(buyer4).approve(token.target, buyerMaxCost);
    await usdcContract.connect(buyer5).approve(token.target, buyerMaxCost);

    await callTokenFunctionUsingTokenAdmin(
      tokenAdminContract,
      admin,
      propertyId,
      token,
      "buyTokensFor",
      [await buyer.getAddress(), buyerMaxTokens]
    );

    await callTokenFunctionUsingTokenAdmin(
      tokenAdminContract,
      admin,
      propertyId,
      token,
      "buyTokensFor",
      [await buyer2.getAddress(), buyerMaxTokens]
    );

    await callTokenFunctionUsingTokenAdmin(
      tokenAdminContract,
      admin,
      propertyId,
      token,
      "buyTokensFor",
      [await buyer3.getAddress(), buyerMaxTokens]
    );

    await callTokenFunctionUsingTokenAdmin(
      tokenAdminContract,
      admin,
      propertyId,
      token,
      "buyTokensFor",
      [await buyer4.getAddress(), buyerMaxTokens]
    );

    const leftOverTokens = await token.tokensForSale();

    await callTokenFunctionUsingTokenAdmin(
      tokenAdminContract,
      admin,
      propertyId,
      token,
      "buyTokensFor",
      [await buyer5.getAddress(), leftOverTokens]
    );

    expect(await token.balanceOf(buyer.getAddress())).to.equal(buyerMaxTokens);
    expect(await token.balanceOf(buyer2.getAddress())).to.equal(buyerMaxTokens);
    expect(await token.balanceOf(buyer3.getAddress())).to.equal(buyerMaxTokens);
    expect(await token.balanceOf(buyer4.getAddress())).to.equal(buyerMaxTokens);
    expect(await token.balanceOf(buyer5.getAddress())).to.equal(leftOverTokens);
    expect(await token.saleEnded()).to.be.true;

    // Deploy PropertyGovernance
    propertyGovernanceContract = await ethers.getContractFactory(
      "PropertyGovernance"
    );

    propertyGovernance = await propertyGovernanceContract
      .connect(admin)
      .deploy(PROPERTY_GOVERNANCE_NAME, token);

    await propertyGovernance.waitForDeployment();
  });

  it("should not allow a non token-owner to create a proposal", async function () {
    await expect(
      propertyGovernance
        .connect(signer)
        .createProposal(
          DEFAULT_PROPOSAL_NAME,
          DEFAULT_START_DELAY,
          DEFAULT_VOTING_PERIOD_IN_BLOCKS,
          DEFAULT_QUORUM_PERCENTAGE
        )
    ).to.be.revertedWith("Must own tokens to propose");
  });

  it("should create a proposal", async function () {
    const txn = await propertyGovernance
      .connect(buyer)
      .createProposal(
        DEFAULT_PROPOSAL_NAME,
        DEFAULT_START_DELAY,
        DEFAULT_VOTING_PERIOD_IN_BLOCKS,
        DEFAULT_QUORUM_PERCENTAGE
      );

    const receipt = await txn.wait();
    const logs = receipt?.logs;
    const iface = propertyGovernance.interface;
    const newProposalLog = logs?.find((log) => {
      try {
        const parsed = iface.parseLog(log);
        return parsed?.name === "ProposalCreated";
      } catch (e) {
        return false;
      }
    });

    if (!newProposalLog) {
      throw new Error("NewProposal log not found");
    }
    const parsedLog = iface.parseLog(newProposalLog);
    if (!parsedLog) {
      throw new Error("Parsed log not found");
    }

    const proposalId = parsedLog.args.proposalId;
    const proposalDescription = parsedLog.args.description;
    const startBlock = parsedLog.args.startBlock;
    const endBlock = parsedLog.args.endBlock;
    const quorumPercentage = parsedLog.args.quorumPercentage;
    expect(proposalDescription).to.equal(DEFAULT_PROPOSAL_NAME);

    expect(await propertyGovernance.getProposal(proposalId)).to.be.deep.equal([
      "Test Proposal",
      0n,
      0n,
      false,
      startBlock,
      endBlock,
      quorumPercentage,
    ]);
  });

  describe("Voting", function () {
    let voter: Signer;
    let proposalId: bigint;
    let vote: boolean;

    beforeEach(async function () {
      const txn = await propertyGovernance
        .connect(buyer)
        .createProposal(
          DEFAULT_PROPOSAL_NAME,
          DEFAULT_START_DELAY,
          DEFAULT_VOTING_PERIOD_IN_BLOCKS,
          DEFAULT_QUORUM_PERCENTAGE
        );

      const receipt = await txn.wait();
      const logs = receipt?.logs;
      const iface = propertyGovernance.interface;
      const newProposalLog = logs?.find((log) => {
        try {
          const parsed = iface.parseLog(log);
          return parsed?.name === "ProposalCreated";
        } catch (e) {
          return false;
        }
      });

      if (!newProposalLog) {
        throw new Error("NewProposal log not found");
      }
      const parsedLog = iface.parseLog(newProposalLog);
      if (!parsedLog) {
        throw new Error("Parsed log not found");
      }

      proposalId = parsedLog.args.proposalId;

      const startBlock = parsedLog.args[2];
      const endBlock = parsedLog.args[3];
      const quorumPercentage = parsedLog.args[4];
      voter = buyer;
      vote = true;

      expect(await propertyGovernance.getProposal(proposalId)).to.be.deep.equal(
        ["Test Proposal", 0n, 0n, false, startBlock, endBlock, quorumPercentage]
      );

      // Delegate voting power to themselves so they can vote
      await token.connect(buyer).delegate(await buyer.getAddress());
      await token.connect(buyer2).delegate(await buyer2.getAddress());
      await token.connect(buyer3).delegate(await buyer3.getAddress());
      await token.connect(buyer4).delegate(await buyer4.getAddress());
      await token.connect(buyer5).delegate(await buyer5.getAddress());
      await token.connect(seller).delegate(await seller.getAddress());

      // Move forward to start of voting period by mining blocks
      for (let i = 0; i < DEFAULT_START_DELAY; i++) {
        await ethers.provider.send("evm_mine", []);
      }
    });

    async function subject() {
      return await propertyGovernance
        .connect(voter)
        .voteFor(await voter.getAddress(), proposalId, vote);
    }

    it("should allow a voters to vote for a proposal", async function () {
      expect(await subject()).to.be.ok;

      voter = buyer2;
      vote = true;

      expect(await subject()).to.be.ok;

      voter = buyer3;
      vote = true;

      expect(await subject()).to.be.ok;

      voter = buyer4;
      vote = false;

      expect(await subject()).to.be.ok;

      voter = buyer5;
      vote = false;

      expect(await subject()).to.be.ok;
    });

    it("should not allow a voter to vote then transfer their tokens and have that user vote", async function () {
      await propertyGovernance
        .connect(buyer)
        .voteFor(await buyer.getAddress(), proposalId, vote);

      await callTokenFunctionUsingTokenAdmin(
        tokenAdminContract,
        admin,
        propertyId,
        token,
        "adminTransfer",
        [
          await buyer.getAddress(),
          await signer.getAddress(),
          await token.balanceOf(await buyer.getAddress()),
        ]
      );

      voter = signer;
      vote = true;

      await expect(subject()).to.be.revertedWith("No voting power");
    });

    describe("Finalizing", function () {
      beforeEach(async function () {
        const initialVotes = [{ voter: buyer, vote: true }];

        for (const vote of initialVotes) {
          await propertyGovernance
            .connect(vote.voter)
            .voteFor(await vote.voter.getAddress(), proposalId, vote.vote);
        }
      });

      it("should not finalize a proposal if the voting period has not ended", async function () {
        await expect(
          propertyGovernance.connect(buyer).finalizeProposal(proposalId)
        ).to.be.revertedWithCustomError(
          propertyGovernance,
          "VotingStillActive"
        );
      });

      it("should not pass if the quorum has not been reached", async function () {
        // Move forward to end of voting period by mining blocks
        for (let i = 0; i < DEFAULT_VOTING_PERIOD_IN_BLOCKS; i++) {
          await ethers.provider.send("evm_mine", []);
        }
        const txn = await propertyGovernance
          .connect(buyer)
          .finalizeProposal(proposalId);

        const receipt = await txn.wait();
        const logs = receipt?.logs;
        const iface = propertyGovernance.interface;
        const proposalFinalizedLog = logs?.find((log) => {
          try {
            const parsed = iface.parseLog(log);
            return parsed?.name === "ProposalFinalized";
          } catch (e) {
            return false;
          }
        });

        if (!proposalFinalizedLog) {
          throw new Error("ProposalFinalized log not found");
        }
        const parsedLog = iface.parseLog(proposalFinalizedLog);
        if (!parsedLog) {
          throw new Error("Parsed log not found");
        }
        const passed = parsedLog.args.passed;
        expect(passed).to.be.false;
      });

      describe("Quorum Pass", function () {
        beforeEach(async function () {
          const votes = [
            { voter: buyer2, vote: true },
            { voter: buyer3, vote: true },
            { voter: buyer4, vote: false },
            { voter: buyer5, vote: false },
          ];

          for (const vote of votes) {
            await propertyGovernance
              .connect(vote.voter)
              .voteFor(await vote.voter.getAddress(), proposalId, vote.vote);
          }
          for (let i = 0; i < DEFAULT_VOTING_PERIOD_IN_BLOCKS; i++) {
            await ethers.provider.send("evm_mine", []);
          }
        });

        it("should finalize a proposal if the quorum has been reached and voting period has ended", async function () {
          // Move forward to end of voting period by mining blocks
          for (let i = 0; i < DEFAULT_VOTING_PERIOD_IN_BLOCKS; i++) {
            await ethers.provider.send("evm_mine", []);
          }
          const txn = await propertyGovernance
            .connect(buyer)
            .finalizeProposal(proposalId);

          const receipt = await txn.wait();
          const logs = receipt?.logs;
          const iface = propertyGovernance.interface;
          const proposalFinalizedLog = logs?.find((log) => {
            try {
              const parsed = iface.parseLog(log);
              return parsed?.name === "ProposalFinalized";
            } catch (e) {
              return false;
            }
          });

          if (!proposalFinalizedLog) {
            throw new Error("ProposalFinalized log not found");
          }
          const parsedLog = iface.parseLog(proposalFinalizedLog);
          if (!parsedLog) {
            throw new Error("Parsed log not found");
          }
          const passed = parsedLog.args.passed;
          expect(passed).to.be.true;
        });
      });

      describe("Quorum Fail", function () {
        beforeEach(async function () {
          const votes = [
            { voter: buyer2, vote: false },
            { voter: buyer3, vote: true },
            { voter: buyer4, vote: false },
            { voter: buyer5, vote: false },
          ];

          for (const vote of votes) {
            await propertyGovernance
              .connect(vote.voter)
              .voteFor(await vote.voter.getAddress(), proposalId, vote.vote);
          }
          for (let i = 0; i < DEFAULT_VOTING_PERIOD_IN_BLOCKS; i++) {
            await ethers.provider.send("evm_mine", []);
          }
        });

        it("should finalize a proposal if the quorum has been reached and voting period has ended", async function () {
          // Move forward to end of voting period by mining blocks
          for (let i = 0; i < DEFAULT_VOTING_PERIOD_IN_BLOCKS; i++) {
            await ethers.provider.send("evm_mine", []);
          }
          const txn = await propertyGovernance
            .connect(buyer)
            .finalizeProposal(proposalId);

          const receipt = await txn.wait();
          const logs = receipt?.logs;
          const iface = propertyGovernance.interface;
          const proposalFinalizedLog = logs?.find((log) => {
            try {
              const parsed = iface.parseLog(log);
              return parsed?.name === "ProposalFinalized";
            } catch (e) {
              return false;
            }
          });

          if (!proposalFinalizedLog) {
            throw new Error("ProposalFinalized log not found");
          }
          const parsedLog = iface.parseLog(proposalFinalizedLog);
          if (!parsedLog) {
            throw new Error("Parsed log not found");
          }
          const passed = parsedLog.args.passed;
          expect(passed).to.be.false;
        });
      });
    });
  });
});
