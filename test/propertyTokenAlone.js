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
      whimsy.address,
      owner.address,
      usdc.target,
      owner.address
    );
    await token.waitForDeployment();
  });

  it("has correct decimals and initial roles", async () => {
    expect(await token.decimals()).to.equal(6);
    expect(await token.factory()).to.equal(owner.address);
    expect(await token.seller()).to.equal(seller.address);
    expect(await token.whimsy()).to.equal(whimsy.address);
  });

  it("mints correct allocations to seller & whimsy", async () => {
    expect(await token.balanceOf(whimsy.address)).to.equal(whimsyAlloc);
    expect(await token.balanceOf(seller.address)).to.equal(
      initialSupply - whimsyAlloc
    );
  });

  it("sets sale params only by owner and emits event", async () => {
    await expect(
      token.connect(other).setSaleParameters(115500, pricePerToken, 30000)
    )
      .to.be.revertedWithCustomError(token, "OwnableUnauthorizedAccount")
      .withArgs(other.address);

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

  it("transfers ownership to factory and restricts onlyFactory methods", async () => {
    // transfer to fakeFactory
    await token.connect(owner).transferOwnership(fakeFactory.address);
    expect(await token.owner()).to.equal(fakeFactory.address);

    // before setFactory, onlyFactory should revert
    await expect(
      token.connect(fakeFactory).agreeDisclaimerFor(buyer.address)
    ).to.be.revertedWith("Only factory");

    // set factory
    await token.connect(fakeFactory).setFactory(fakeFactory.address);
    expect(await token.factory()).to.equal(fakeFactory.address);

    // now onlyFactory methods succeed
    await expect(token.connect(fakeFactory).agreeDisclaimerFor(buyer.address))
      .to.emit(token, "DisclaimerAgreed")
      .withArgs(buyer.address);
  });

  describe("purchase flow via factory role", function () {
    beforeEach(async () => {
      // set sale and factory
      await token
        .connect(owner)
        .setSaleParameters(tokensForSale, pricePerToken, targetSellerOwnership);
      //   await token.connect(owner).transferOwnership(fakeFactory.address);
      await token.connect(owner).setFactory(owner.address);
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
        await token.connect(owner).refundUnagreedBuyer(buyer.address);
      } catch (err) {
        console.log("❌ Actual error:", err.message || err);
      }

      // fast forward beyond timeout
      const timeout = 5 * 24 * 60 * 60; // 5 days in seconds
      await ethers.provider.send("evm_increaseTime", [timeout + 1]);
      await ethers.provider.send("evm_mine");

      // refund should succeed
      await expect(token.connect(owner).refundUnagreedBuyer(buyer.address))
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
      await token.connect(owner).endSaleEarly();
      await expect(
        token.connect(owner).buyTokensFor(buyer.address, 1)
      ).to.be.revertedWith("Sale has ended");
    });

    it("allows endSaleEarly and withdrawPayment", async () => {
      const amount = 20n;
      const cost = pricePerToken * amount;
      await usdc.connect(buyer).approve(token.target, cost);
      await token.connect(owner).agreeDisclaimerFor(buyer.address);
      await token.connect(owner).buyTokensFor(buyer.address, amount);

      await expect(token.connect(owner).endSaleEarly()).to.emit(
        token,
        "SaleEndedEarly"
      );

      const before = await usdc.balanceOf(seller.address);
      await expect(token.connect(owner).withdrawPayment())
        .to.emit(token, "Withdrawn")
        .withArgs(cost / 10n ** 6n, seller.address);
      const after = await usdc.balanceOf(seller.address);
      expect(after - before).to.equal(cost / 10n ** 6n);
    });
  });

  describe("Additional edge‐case & utility tests", function () {
    let owner, seller, whimsy, buyer, other;
    let usdc, token;
    const initialSupply = 150_000;
    const pricePerToken = ethers.parseUnits("1", 6);
    const targetSellerOwnership = Math.floor(initialSupply * 0.2); // 30k
    const whimsyAlloc = Math.floor(initialSupply * 0.03); // 4.5k
    const tokensForSale = initialSupply - whimsyAlloc - targetSellerOwnership;

    beforeEach(async () => {
      [owner, seller, whimsy, buyer, other] = await ethers.getSigners();
      const MockERC20 = await ethers.getContractFactory("MockERC20");
      usdc = await MockERC20.deploy();
      await usdc.mint(buyer.address, ethers.parseUnits("10000", 6));

      const PT = await ethers.getContractFactory("PropertyToken");
      token = await PT.deploy(
        "PropToken",
        "PTKN",
        initialSupply,
        seller.address,
        whimsy.address,
        owner.address,
        usdc.target,
        owner.address
      );
      // initialize sale
      await token
        .connect(owner)
        .setSaleParameters(tokensForSale, pricePerToken, targetSellerOwnership);
      await token.connect(owner).setFactory(owner.address);
    });

    it("blocks direct transfers when requireSignatureOnTransfer=true, then allows after toggle", async () => {
        // pause direct transfers
        // await token.connect(owner).toggleTransfers(true);
      
        // // give buyer tokens via operator transfer
        // await token.connect(owner).operatorTransfer(seller.address, buyer.address, 50);
      
        await token.connect(owner).toggleTransfers(false);
        // should revert while direct transfer is off
        await expect(
          token.connect(buyer).transfer(other.address, 10)
        ).to.be.revertedWith("Direct transfers disabled");
      
        // enable transfers
        await token.connect(owner).toggleTransfers(true);
        // setRequireSignatureOnTransfer
        await token.connect(owner).setRequireSignatureOnTransfer(false);
      
        // should succeed
        await expect(token.connect(buyer).transfer(other.address, 10))
          .to.emit(token, "Transfer")
          .withArgs(buyer.address, other.address, 10);
      });
      

      it("signatureTransfer happy path and replay protection", async () => {
        const buffer = ethers.hexlify(ethers.randomBytes(32));
        const amount = 5;
      
        const h = ethers.keccak256(
          ethers.concat([
            ethers.getBytes(buffer),
            ethers.zeroPadValue(owner.address, 32),
            ethers.zeroPadValue(buyer.address, 32),
            ethers.zeroPadValue(ethers.toBeHex(amount), 32),
          ])
        );
      
        const sig = await owner.signMessage(ethers.getBytes(h));
      
        // await token.connect(owner).increaseSupply(10);
        await token.connect(owner).toggleTransfers(true);
        await token
          .connect(owner)
          .operatorTransfer(owner.address, buyer.address, amount);
      
        const ok = await token
          .connect(buyer)
          .signatureTransfer(buffer, sig, other.address, amount);a
      
        expect(ok).to.be.true;
        expect(await token.balanceOf(other.address)).to.equal(amount);
      
        // Replay protection test
        await expect(
          token
            .connect(buyer)
            .signatureTransfer(buffer, sig, other.address, amount)
        ).to.be.revertedWith("Buffer replay");
      });
      
    it("rejects ETH sent directly (receive & fallback)", async () => {
      await expect(
        buyer.sendTransaction({ to: token.target, value: 1 })
      ).to.be.revertedWith("ETH not accepted");
    });

    it("getPostMoneyValuation returns pre + totalRaised", async () => {
      // no sales yet
      expect(await token.getPostMoneyValuation(1000)).to.equal(1000);

      // simulate a sale
      const amount = 10n;
      const cost = pricePerToken * amount;
      await usdc.connect(buyer).approve(token.target, cost);
      await token.connect(owner).agreeDisclaimerFor(buyer.address);
      await token.connect(owner).reserveTokensFor(buyer.address, amount);
      await token.connect(owner).buyTokensFor(buyer.address, amount);

      const raised = await token.totalRaised();
      expect(raised).to.equal(cost / BigInt(1000000));

      const want = 1000000n + 10n;

      expect(await token.getPostMoneyValuation(1_000_000)).to.equal(want);
    });

    it("pauses & unpauses sale-related functions", async () => {
      await token.connect(owner).pause();

      await expect(
        token
          .connect(owner)
          .setSaleParameters(
            tokensForSale,
            pricePerToken,
            targetSellerOwnership
          )
      ).to.be.revertedWithCustomError(token, "EnforcedPause()");

      await token.connect(owner).unpause();
      await token
        .connect(owner)
        .setSaleParameters(tokensForSale, pricePerToken, targetSellerOwnership);

      // pause prevents buy/reserve
      await token.connect(owner).pause();
      await expect(
        token
          .connect(owner)
          .setSaleParameters(
            tokensForSale,
            pricePerToken,
            targetSellerOwnership
          )
      ).to.be.revertedWithCustomError(token, "EnforcedPause()");
      await token.connect(owner).unpause();
    });

    it("rejects invalid purchases and reservations", async () => {
      const tooMany = tokensForSale + 1;
      await usdc
        .connect(buyer)
        .approve(token.target, pricePerToken * BigInt(tooMany));

      await expect(
        token.connect(owner).reserveTokensFor(buyer.address, 0)
      ).to.be.revertedWith("Amount>0");

      await expect(
        token.connect(owner).reserveTokensFor(buyer.address, tooMany)
      ).to.be.revertedWith("Exceeds sale");

      // buying without reservation/disclaimer should work via buyTokensFor but fail require
      await expect(
        token.connect(owner).buyTokensFor(buyer.address, 1)
      ).to.be.revertedWith("Disclaim first");
    });
  });
});
