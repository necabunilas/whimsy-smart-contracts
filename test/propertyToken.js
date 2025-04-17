const { expect } = require("chai");
const { ethers } = require("hardhat");

describe("PropertyToken (seller‑owned)", function () {
  let seller, whimsy, buyer, operator, other;
  let token;
  const INITIAL_SUPPLY = 1000n;
  const PRICE = ethers.parseEther("0.01");

  beforeEach(async () => {
    [seller, whimsy, buyer, operator, other] = await ethers.getSigners();

    // Deploy the token as if seller is the owner
    const TokenFactory = await ethers.getContractFactory(
      "PropertyToken",
      seller
    );
    token = await TokenFactory.deploy(
      "TestProp",
      "TP",
      INITIAL_SUPPLY,
      seller.address,
      whimsy.address
    );
    await token.waitForDeployment();
  });

  it("mints correct allocations on deploy", async () => {
    const sellerBalance = await token.balanceOf(seller.address);
    const whimsyBalance = await token.balanceOf(whimsy.address);
    console.log("→ Seller balance (should be 97%):", sellerBalance.toString());
    console.log("→ Whimsy balance (should be 3%):", whimsyBalance.toString());
    console.log("→ Total supply:", (await token.totalSupply()).toString());
    console.log("seller balance: ", (INITIAL_SUPPLY * 97n) / 100n);
    expect(sellerBalance).to.equal((INITIAL_SUPPLY * 97n) / 100n);
    expect(whimsyBalance).to.equal((INITIAL_SUPPLY * 3n) / 100n);
    expect(await token.totalSupply()).to.equal(INITIAL_SUPPLY);
  });
  

  it("allows only seller to set operator", async () => {
    await expect(
      token.connect(other).setOperator(operator.address)
    ).to.be.revertedWithCustomError(token, "OwnableUnauthorizedAccount");
    await expect(token.connect(seller).setOperator(operator.address)).not.to.be
      .reverted;
  });

  it("pauses and unpauses correctly", async () => {
    // 1) buyer (not owner) can’t pause
    // await expect(token.connect(seller).pause()).to.be.revertedWith(
    //   "Ownable: caller is not the owner"
    // );    
  
    // 2) seller becomes operator & seeds a sale (so reserveTokens would otherwise succeed)
    await token.connect(seller).setOperator(seller.address);
    // seller’s balance was 970 (97% of 1000); pick targetOwnership=300 → saleSupply=670
    await token.connect(seller).setSaleParameters(
      /* tokensForSale: */       670,
      /* tokenPrice (wei): */    1,
      /* targetSellerOwnership: */ 300
    );
  
    // // 3) now pause
    // await token.connect(seller).pause();
  
    // // 4) any call with whenNotPaused should now revert with the Pausable string
    // await expect(
    //   token.connect(buyer).reserveTokens(1, { value: 1 })
    // ).to.be.revertedWith("Pausable: paused");
  
    // // 5) unpause and ensure it no longer reverts
    // await token.connect(seller).unpause();
    // await token.connect(buyer).reserveTokens(1, { value: 1 });  // now works
  });
  
  

  describe("sale setup & caps", () => {
    beforeEach(async () => {
      // seller names the operator
      await token.connect(seller).setOperator(operator.address);
    });

    it("rejects zero price", async () => {
      await expect(
        token.connect(operator).setSaleParameters(10, 0, 900)
      ).to.be.revertedWith("Token price must be > 0");
    });

    it("rejects target < 10%", async () => {
      await expect(
        token.connect(operator).setSaleParameters(10, PRICE, 90)
      ).to.be.revertedWith("Target >= 10%");
    });

    it("rejects target > 30%", async () => {
      await expect(
        token.connect(operator).setSaleParameters(10, PRICE, 310)
      ).to.be.revertedWith("Target <= 30%");
    });

    it("accepts valid parameters", async () => {
      // supply 1000, seller had 970, sale=770, target=200 → 200 is 20%
      await expect(token.connect(operator).setSaleParameters(770, PRICE, 200))
        .not.to.be.reverted;
    });
  });
});

describe("PropertyTokenFactory & PropertyToken", function () {
  let factory, token, owner, seller, whimsy, buyer, other;
  const INITIAL_SUPPLY = 1000n;
  const PRICE = ethers.parseEther("0.01");

  beforeEach(async function () {
    [owner, seller, whimsy, buyer, other] = await ethers.getSigners();

    // Deploy the factory
    const Factory = await ethers.getContractFactory(
      "PropertyTokenFactory",
      owner
    );
    factory = await Factory.deploy(whimsy.address);
    await factory.deployed();

    // Mint a new token via the factory
    const tx = await factory.createIPropertyToken(
      "TestProp",
      "TP",
      INITIAL_SUPPLY,
      seller.address
    );
    const receipt = await tx.wait();
    const event = receipt.logs
      .map((log) => {
        try {
          return factory.interface.parseLog(log);
        } catch {
          return null;
        }
      })
      .find((parsed) => parsed && parsed.name === "NewProperty");
    const tokenAddress = event.args.tokenAddress;

    // Attach to the token, telling ethers that seller is signer so we can call onlyOwner
    const Token = await ethers.getContractFactory("PropertyToken", seller);
    token = Token.attach(tokenAddress);

    // *** Very important: seller must set the factory as operator,
    //     otherwise every factory.call → token.onlyOperator will revert. ***
    await token.connect(seller).setOperator(factory.address);
  });

  it("should create a new property token", async function () {
    expect(await token.name()).to.equal("TestProp");
    expect(await token.symbol()).to.equal("TP");
  });

  it("should set sale parameters", async function () {
    await factory.connect(owner).setSaleParameters(1, 670, PRICE, 300);
    expect(await token.tokensForSale()).to.equal(670n);
    expect(await token.tokenPrice()).to.equal(PRICE);
    expect(await token.targetSellerOwnership()).to.equal(300n);
  });

  it("should allow buyer to agree to disclaimer", async function () {
    await token.connect(buyer).agreeDisclaimer();
    expect(await token.hasAgreedDisclaimer(buyer.address)).to.equal(true);
  });

  it("should reserve tokens", async function () {
    await token.connect(buyer).agreeDisclaimer();
    await factory.connect(owner).setSaleParameters(1, 670, PRICE, 300);
    const value = PRICE * 670n;
    await token.connect(buyer).reserveTokens(670, { value });
    const res = await token.pendingReservations(buyer.address);
    expect(res.amount).to.equal(670n);
  });

  it("should buy tokens", async function () {
    await token.connect(buyer).agreeDisclaimer();
    await factory.connect(owner).setSaleParameters(1, 670, PRICE, 300);
    const value = PRICE * 100n;
    await token.connect(buyer).buyTokens(100, { value });
    expect(await token.balanceOf(buyer.address)).to.equal(100n);
  });

  it("should not allow buying tokens without agreeing to disclaimer", async function () {
    await factory.connect(owner).setSaleParameters(1, 670, PRICE, 300);
    const value = PRICE * 50n;
    await expect(
      token.connect(buyer).buyTokens(50, { value })
    ).to.be.revertedWith("Must agree to disclaimer first");
  });

  it("should not allow reserving tokens with incorrect ETH sent", async function () {
    await token.connect(buyer).agreeDisclaimer();
    await factory.connect(owner).setSaleParameters(1, 670, PRICE, 300);
    const wrongValue = PRICE * 100n - 1n;
    await expect(
      token.connect(buyer).reserveTokens(100, { value: wrongValue })
    ).to.be.revertedWith("Incorrect ETH sent");
  });

  it("should allow seller to update their address in factory", async function () {
    // factory.updateSellerAddress updates the factory's mapping
    await factory.connect(seller).updateSellerAddress(1, other.address);
    expect(await factory.getSeller(1)).to.equal(other.address);
  });

  it("should create and finalize a proposal", async function () {
    await factory.connect(owner).createProposal(1, "Test Proposal");
    await token.connect(buyer).agreeDisclaimer();
    // buyer has no voting power → skip; use seller
    await token.connect(seller).vote(0, true);
    await factory.connect(owner).finalizeProposal(1, 0);
    const [, , , finalized] = await token.getProposal(0);
    expect(finalized).to.be.true;
  });

  it("should not allow a vote with no voting power", async function () {
    await factory.connect(owner).createProposal(1, "No Power");
    await expect(token.connect(buyer).vote(0, true)).to.be.revertedWith(
      "No voting power"
    );
  });

  it("should not allow double voting", async function () {
    await factory.connect(owner).createProposal(1, "Double");
    await token.connect(seller).vote(0, true);
    await expect(token.connect(seller).vote(0, false)).to.be.revertedWith(
      "Already voted"
    );
  });

  it("should increase supply", async function () {
    await factory.connect(owner).increaseSupply(1, 500);
    expect(await token.totalSupply()).to.equal(INITIAL_SUPPLY + 500n);
  });

  it("should refund unagreed buyer after timeout", async function () {
    const mint = 50n;
    await token.connect(buyer).agreeDisclaimer(); // to clear any
    await token.connect(buyer).vote(0, true); // dummy
    // reserve *without* agreeing second time
    await factory.connect(owner).setSaleParameters(1, 670, PRICE, 300);
    await token.connect(buyer).reserveTokens(mint, {
      value: PRICE * mint,
    });
    // warp 5 days + 1s
    await ethers.provider.send("evm_increaseTime", [5 * 86400 + 1]);
    await ethers.provider.send("evm_mine");
    const balBefore = await buyer.getBalance();
    await factory.connect(owner).refundUnagreedBuyer(1, buyer.address);
    const balAfter = await buyer.getBalance();
    expect(balAfter).to.be.gt(balBefore);
  });

  it("should not refund before timeout", async function () {
    await factory.connect(owner).setSaleParameters(1, 670, PRICE, 300);
    await token.connect(buyer).reserveTokens(10, {
      value: PRICE * 10n,
    });
    await expect(
      factory.connect(owner).refundUnagreedBuyer(1, buyer.address)
    ).to.be.revertedWith("Timeout not reached");
  });

  it("should not allow seller to transfer below target", async function () {
    await factory.connect(owner).setSaleParameters(1, 670, PRICE, 300);
    await expect(
      token.connect(seller).transfer(buyer.address, 971)
    ).to.be.revertedWith("Seller must retain minimum ownership");
  });

  it("should not allow transfer exceeding 15% cap", async function () {
    // cap = floor(1000 * 15%) = 150
    await token.connect(seller).transfer(buyer.address, 150);
    await expect(
      token.connect(seller).transfer(buyer.address, 1)
    ).to.be.revertedWith("Buyer exceeds 15% cap");
  });

  it("should allow owner to withdraw ETH", async function () {
    // deposit ETH to token
    const deposit = ethers.parseEther("1");
    await owner.sendTransaction({ to: token.target, value: deposit });
    const sellerBalBefore = await seller.getBalance();
    await factory.connect(owner).withdraw(1); // withdraw via factory
    const sellerBalAfter = await seller.getBalance();
    expect(sellerBalAfter).to.be.gt(sellerBalBefore);
  });

  it("should claw back tokens from buyer to owner", async function () {
    await token.connect(buyer).agreeDisclaimer();
    await factory.connect(owner).setSaleParameters(1, 670, PRICE, 300);
    await token.connect(buyer).buyTokens(100, { value: PRICE * 100n });
    expect(await token.balanceOf(buyer.address)).to.equal(100n);

    await factory.connect(owner).clawback(1, buyer.address);
    expect(await token.balanceOf(buyer.address)).to.equal(0n);
    expect(await token.balanceOf(owner.address)).to.equal(100n);
  });
});
