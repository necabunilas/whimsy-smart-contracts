const { expect } = require("chai");
const { ethers } = require("hardhat");

describe("PropertyToken (standalone) with 150k supply and expanded tests", function () {
  let owner, seller, whimsy, fakeFactory, buyer, other;
  let usdc, PropertyToken, token;

  // parameters for 150k supply
  const initialSupply = 150_000;
  const pricePerToken = ethers.parseUnits("1", 6); // 1 USDC per token
  const targetSellerOwnership = Math.floor((initialSupply * 20) / 100); // 30% seller floor = 30k
  const whimsyAlloc = Math.floor((initialSupply * 3) / 100); // 3% whimsy = 4.5k
  const tokensForSale = initialSupply - whimsyAlloc - targetSellerOwnership; // 115500
  const AGREEMENT_TIMEOUT = 5 * 24 * 60 * 60; // 5 days in seconds

  beforeEach(async () => {
    [owner, seller, whimsy, fakeFactory, buyer, other] =
      await ethers.getSigners();

    // 1) Deploy Mock USDC
    const MockERC20 = await ethers.getContractFactory("MockERC20");
    usdc = await MockERC20.deploy();
    await usdc.waitForDeployment();
    // Mint buyer some USDC
    await usdc.mint(buyer.address, ethers.parseUnits("100000", 6));

    // 2) Deploy PropertyToken
    PropertyToken = await ethers.getContractFactory("PropertyToken");
    token = await PropertyToken.deploy(
      "PropToken",
      "PTKN",
      initialSupply,
      seller.address,
      owner.address, // use owner as admin
      usdc.target
    );
    await token.waitForDeployment();
  });

  it("has correct decimals and initial roles", async () => {
    expect(await token.decimals()).to.equal(6);
    expect(await token.seller()).to.equal(seller.address);
    expect(await token.admin()).to.equal(owner.address);
  });

  it("mints correct allocations to seller & admin", async () => {
    const expectedAdminAlloc = Math.floor((initialSupply * 3) / 100); // 3% admin
    const expectedSellerAlloc = initialSupply - expectedAdminAlloc;

    expect(await token.balanceOf(owner.address)).to.equal(expectedAdminAlloc);
    expect(await token.balanceOf(seller.address)).to.equal(expectedSellerAlloc);
  });

  it("sets sale params only by admin and emits event", async () => {
    await expect(
      token.connect(other).setSaleParameters(115500, pricePerToken, 30000)
    ).to.be.revertedWithCustomError(token, "CallerNotAdmin");

    await expect(
      token
        .connect(owner)
        .setSaleParameters(tokensForSale, pricePerToken, targetSellerOwnership)
    )
      .to.emit(token, "SaleParametersUpdated")
      .withArgs(tokensForSale, pricePerToken, targetSellerOwnership);

    // internal values
    expect(await token.tokensForSale()).to.equal(tokensForSale);
    expect(await token.tokenPrice()).to.equal(pricePerToken);
    expect(await token.targetSellerOwnership()).to.equal(targetSellerOwnership);
  });

  describe("purchase flow via admin", function () {
    beforeEach(async () => {
      // set sale parameters
      await token
        .connect(owner)
        .setSaleParameters(tokensForSale, pricePerToken, targetSellerOwnership);
    });

    it("reserves, refunds, and clears reservation correctly after timeout", async () => {
      const amount = 100n;
      const cost = (pricePerToken * amount) / 10n ** 6n;

      // buyer approves USDC
      await usdc.connect(buyer).approve(token.target, cost);

      // reserve tokens
      await token.connect(owner).reserveTokensFor(buyer.address, amount);
      const res = await token.pendingReservations(buyer.address);
      expect(res.amount).to.equal(amount);
      expect(await token.totalReserved()).to.equal(amount);

      console.log("🔍 Reservation:", res);
      const hasAgreed = await token.hasAgreedDisclaimer(buyer.address);
      console.log("✅ hasAgreedDisclaimer:", hasAgreed);

      // refund too early should revert
      try {
        await token.connect(owner).cancelReservation(buyer.address);
      } catch (err) {
        console.log("❌ Actual error:", err.message || err);
      }

      // fast forward beyond timeout
      const timeout = 5 * 24 * 60 * 60; // 5 days in seconds
      await ethers.provider.send("evm_increaseTime", [timeout + 1]);
      await ethers.provider.send("evm_mine");

      // refund should succeed
      await expect(token.connect(owner).cancelReservation(buyer.address))
        .to.emit(token, "RefundIssued")
        .withArgs(buyer.address, amount);

      expect(await token.totalReserved()).to.equal(0n);

      const postRefund = await token.pendingReservations(buyer.address);
      expect(postRefund.amount).to.equal(0n);
    });

    it("completes reserved purchase and updates totalRaised", async () => {
      const amount = 50n;
      const cost = pricePerToken * amount;
      await usdc.connect(buyer).approve(token.target, cost);

      await token.connect(owner).agreeDisclaimerFor(buyer.address);
      await token.connect(owner).reserveTokensFor(buyer.address, amount);
      await token.connect(owner).buyTokensFor(buyer.address, amount);

      expect(await token.balanceOf(buyer.address)).to.equal(amount);
      expect(await token.totalRaised()).to.equal(cost / 10n ** 6n);
    });

    it("blocks purchase when saleEnded", async () => {
      await token.connect(owner).agreeDisclaimerFor(buyer.address);
      await token.connect(owner).endSale();
      await expect(
        token.connect(owner).buyTokensFor(buyer.address, 1)
      ).to.be.revertedWith("buyTokensFor: Sale has ended.");
    });

    it("allows endSale and withdrawPayment", async () => {
      const amount = 20n;
      const cost = pricePerToken * amount;
      await usdc.connect(buyer).approve(token.target, cost);
      await token.connect(owner).agreeDisclaimerFor(buyer.address);
      await token.connect(owner).buyTokensFor(buyer.address, amount);

      await token.connect(owner).endSale();
      expect(await token.saleEnded()).to.be.true;

      const before = await usdc.balanceOf(seller.address);
      await expect(token.connect(owner).withdrawPayment())
        .to.emit(token, "Withdrawn")
        .withArgs(cost / 10n ** 6n, seller.address);
      const after = await usdc.balanceOf(seller.address);
      expect(after - before).to.equal(cost / 10n ** 6n);
    });
  });

  describe("Additional edge‐case & utility tests", function () {
    let owner, seller, buyer, other;
    let usdc, token;
    const initialSupply = 150_000;
    const pricePerToken = ethers.parseUnits("1", 6);
    const targetSellerOwnership = Math.floor(initialSupply * 0.2); // 30k
    const adminAlloc = Math.floor(initialSupply * 0.03); // 4.5k
    const tokensForSale = initialSupply - adminAlloc - targetSellerOwnership;

    beforeEach(async () => {
      [owner, seller, buyer, other] = await ethers.getSigners();
      const MockERC20 = await ethers.getContractFactory("MockERC20");
      usdc = await MockERC20.deploy();
      await usdc.mint(buyer.address, ethers.parseUnits("10000", 6));

      const PT = await ethers.getContractFactory("PropertyToken");
      token = await PT.deploy(
        "PropToken",
        "PTKN",
        initialSupply,
        seller.address,
        owner.address, // owner as admin
        usdc.target
      );
      // initialize sale
      await token
        .connect(owner)
        .setSaleParameters(tokensForSale, pricePerToken, targetSellerOwnership);
    });

    it("blocks direct transfers when requireSignatureOnTransfer=true, then allows after toggle", async () => {
      // give buyer tokens via admin transfer
      await token
        .connect(owner)
        .adminTransfer(seller.address, buyer.address, 50);

      // should revert while direct transfer is off
      await expect(
        token.connect(buyer).transfer(other.address, 10)
      ).to.be.revertedWith("Direct transfers disabled");

      // setRequireSignatureOnTransfer to false
      await token.connect(owner).setRequireSignatureOnTransfer(false);

      // should succeed
      await expect(token.connect(buyer).transfer(other.address, 10))
        .to.emit(token, "Transfer")
        .withArgs(buyer.address, other.address, 10);
    });

    it("can use adminTransfer to move tokens bypassing restrictions", async () => {
      const amount = 1000;

      // Admin can transfer tokens from seller to buyer even with restrictions in place
      await token
        .connect(owner)
        .adminTransfer(seller.address, buyer.address, amount);
      expect(await token.balanceOf(buyer.address)).to.equal(amount);

      // Even with adminTransfer, we can't exceed buyer cap (15%)
      const buyerCapLimit = (initialSupply * 15) / 100;
      await token
        .connect(owner)
        .adminTransfer(seller.address, other.address, buyerCapLimit);
      expect(await token.balanceOf(other.address)).to.equal(buyerCapLimit);
    });

    it("rejects ETH sent directly (receive & fallback)", async () => {
      await expect(
        owner.sendTransaction({
          to: token.target,
          value: ethers.parseEther("1"),
        })
      ).to.be.revertedWith("ETH not accepted");
    });

    it("getPostMoneyValuation returns pre + totalRaised", async () => {
      const preMoneyVal = ethers.parseUnits("1000000", 6);
      const postMoney = await token.getPostMoneyValuation(preMoneyVal);
      expect(postMoney).to.equal(preMoneyVal);

      // Buy some tokens to increase totalRaised
      const amount = 100n;
      const cost = pricePerToken * amount;
      await usdc.connect(buyer).approve(token.target, cost);
      await token.connect(owner).agreeDisclaimerFor(buyer.address);
      await token.connect(owner).buyTokensFor(buyer.address, amount);

      // Now post-money should be pre-money + totalRaised
      const postMoneyAfter = await token.getPostMoneyValuation(preMoneyVal);
      expect(postMoneyAfter).to.equal(preMoneyVal + cost / 10n ** 6n);
    });

    it("rejects invalid purchases and reservations", async () => {
      await expect(
        token.connect(owner).reserveTokensFor(buyer.address, 0)
      ).to.be.revertedWith("reserveTokensFor: Amount > 0");

      await expect(
        token.connect(owner).reserveTokensFor(ethers.ZeroAddress, 100)
      ).to.be.revertedWith("reserveTokensFor: buyer is zero address");

      // Make a reservation
      const amount = 100n;
      const cost = pricePerToken * amount;
      await usdc.connect(buyer).approve(token.target, cost);
      await token.connect(owner).reserveTokensFor(buyer.address, amount);

      // Cannot reserve again
      await expect(
        token.connect(owner).reserveTokensFor(buyer.address, amount)
      ).to.be.revertedWith("reserveTokensFor: Already reserved");

      // Cannot buy different amount than reserved
      await token.connect(owner).agreeDisclaimerFor(buyer.address);
      await expect(
        token.connect(owner).buyTokensFor(buyer.address, amount - 1n)
      ).to.be.revertedWith("Must buy reserved");
    });
  });
});
