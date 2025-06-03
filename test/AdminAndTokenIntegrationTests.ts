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
    signer: Signer,
    externalPropertyTokenFactory: PropertyToken__factory,
    externalTokenInitialAdmin: Signer;
  let externalToken: PropertyToken;
  const USDC_DECIMALS = 6;
  const PROPERTY_TOKEN_DECIMALS = 18;
  const PROPERTY_TOKEN_NAME = "TestProp";
  const PROPERTY_TOKEN_SYMBOL = "TP";
  const PROPERTY_TOKEN_INITIAL_SUPPLY = ethers.parseUnits(
    "100",
    PROPERTY_TOKEN_DECIMALS
  );
  const PROPERTY_TOKEN_TARGET_SELLER_OWNERSHIP = ethers.parseUnits(
    "30",
    PROPERTY_TOKEN_DECIMALS
  );

  const EXTERNAL_TOKEN_NAME = "ExternalToken";
  const PROPERTY_TOKEN_TOKEN_PRICE = ethers.parseUnits("1", USDC_DECIMALS);
  let tokenAdminContract: PropertyTokenAdmin;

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
      externalTokenInitialAdmin,
    ] = await ethers.getSigners();

    // Deploy Mock USDC
    const MockERC20: MockERC20__factory = await ethers.getContractFactory(
      "MockERC20",
      owner
    );
    usdcContract = await MockERC20.deploy();
    await usdcContract.waitForDeployment();

    const PropertyTokenFactory: PropertyTokenFactory__factory =
      await ethers.getContractFactory("PropertyTokenFactory");

    const propertyTokenFactory: PropertyTokenFactory =
      await PropertyTokenFactory.connect(admin).deploy(
        await admin.getAddress()
      );

    await propertyTokenFactory.waitForDeployment();

    const TokenAdmin: PropertyTokenAdmin__factory =
      await ethers.getContractFactory("PropertyTokenAdmin");

    tokenAdminContract = await TokenAdmin.connect(admin).deploy(
      await admin.getAddress(),
      await usdcContract.getAddress(),
      await propertyTokenFactory.getAddress()
    );
    await tokenAdminContract.waitForDeployment();

    // Deploy PropertyToken directly
    await propertyTokenFactory
      .connect(admin)
      .setPropertyTokenAdminAddress(await tokenAdminContract.getAddress());

    const externalTokenFactory: PropertyToken__factory =
      await ethers.getContractFactory("PropertyToken");

    externalToken = await externalTokenFactory
      .connect(admin)
      .deploy(
        "ExternalToken",
        "ET",
        PROPERTY_TOKEN_INITIAL_SUPPLY,
        newSeller,
        externalTokenInitialAdmin,
        await usdcContract.getAddress()
      );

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
  });

  it("should set the decimals for the property token to 18 and store the payment token decimals", async function () {
    const paymentTokenDecimals = await usdcContract.decimals();
    const paymentTokenDecimalsFromPT = await token.paymentTokenDecimals();
    const propertyTokenDecimals = await token.decimals();

    expect(paymentTokenDecimals).to.equal(paymentTokenDecimalsFromPT);
    expect(propertyTokenDecimals).to.equal(18);
  });

  it("deploys and mints correct allocations", async () => {
    expect(await token.name()).to.equal(PROPERTY_TOKEN_NAME);
    expect(await token.symbol()).to.equal(PROPERTY_TOKEN_SYMBOL);

    // Test total supply
    expect(await token.totalSupply()).to.equal(PROPERTY_TOKEN_INITIAL_SUPPLY);

    // Test seller allocation (97%)
    expect(await token.balanceOf(await seller.getAddress())).to.equal(
      (PROPERTY_TOKEN_INITIAL_SUPPLY * 97n) / 100n
    );

    // Test admin allocation (3%)
    expect(
      await token.balanceOf(await tokenAdminContract.getAddress())
    ).to.equal((PROPERTY_TOKEN_INITIAL_SUPPLY * 3n) / 100n);
  });

  it("properly initializes contract state", async () => {
    expect(await token.seller()).to.equal(await seller.getAddress());
    expect(await token.admin()).to.equal(await tokenAdminContract.getAddress());
    expect(await token.requireSignatureOnTransfer()).to.be.true;
    expect(await token.transfersEnabled()).to.be.true;
    expect(await token.saleEnded()).to.be.false;
  });

  it("allows admin to use callPropertyToken to set sale parameters", async () => {
    // Get the property ID for our token
    const propertyCount = await tokenAdminContract.getTokenCount();
    const propertyId = propertyCount; // Use the last deployed token's ID

    // Calculate appropriate values based on seller's balance
    const sellerBalance = await token.balanceOf(await seller.getAddress());
    const totalSupply = await token.totalSupply();

    // Target seller ownership is 25% of total supply (different from previous test)
    const targetSellerOwnership = (BigInt(totalSupply) * 25n) / 100n;

    // Token for sale is sellerBalance - targetSellerOwnership
    const tokensForSale = sellerBalance - targetSellerOwnership;

    const tokenPrice = ethers.parseUnits("3", 6); // 3 USDC

    await callTokenFunctionUsingTokenAdmin(
      tokenAdminContract,
      admin,
      propertyId,
      token,
      "setSaleParameters",
      [tokensForSale, tokenPrice, targetSellerOwnership]
    );

    // Verify the parameters were set correctly
    expect(await token.tokensForSale()).to.equal(tokensForSale);
    expect(await token.tokenPrice()).to.equal(tokenPrice);
    expect(await token.targetSellerOwnership()).to.equal(targetSellerOwnership);
  });

  it("enforces admin-only functions", async () => {
    await expect(
      token.connect(buyer).setRequireSignatureOnTransfer(false)
    ).to.be.revertedWithCustomError(token, "CallerNotAdmin");

    // Get the property ID for our token
    const propertyCount = await tokenAdminContract.getTokenCount();
    const propertyId = propertyCount; // Use the last deployed token's ID

    await callTokenFunctionUsingTokenAdmin(
      tokenAdminContract,
      admin,
      propertyId,
      token,
      "setRequireSignatureOnTransfer",
      [false]
    );

    // Verify the parameter was updated
    expect(await token.requireSignatureOnTransfer()).to.be.false;

    await callTokenFunctionUsingTokenAdmin(
      tokenAdminContract,
      admin,
      propertyId,
      token,
      "setRequireSignatureOnTransfer",
      [true]
    );

    // Verify the parameter was updated
    expect(await token.requireSignatureOnTransfer()).to.be.true;
  });

  it("enforces seller minimum ownership", async () => {
    // Setup sale
    const sellerBalance = await token.balanceOf(seller.getAddress());
    const totalSupply = await token.totalSupply();
    const targetSellerOwnership = (BigInt(totalSupply) * 20n) / 100n;
    const tokensForSale = sellerBalance - targetSellerOwnership;

    // Get the property ID for our token
    const propertyCount = await tokenAdminContract.getTokenCount();
    const propertyId = propertyCount; // Use the last deployed token's ID

    const tokenPrice = ethers.parseUnits("1", 6); // 1 USDC

    await callTokenFunctionUsingTokenAdmin(
      tokenAdminContract,
      admin,
      propertyId,
      token,
      "setSaleParameters",
      [tokensForSale, tokenPrice, targetSellerOwnership]
    );

    await callTokenFunctionUsingTokenAdmin(
      tokenAdminContract,
      admin,
      propertyId,
      token,
      "setRequireSignatureOnTransfer",
      [false]
    );

    // Try to transfer more tokens than allowed (would breach seller minimum)
    const newAmount = 1n; // Just need to go over by 1
    await expect(
      token
        .connect(seller)
        .transfer(otherAccount.getAddress(), tokensForSale + newAmount)
    ).to.be.revertedWith("Seller must retain minimum ownership.");

    await token.connect(seller).transfer(otherAccount.getAddress(), 100);
    expect(await token.balanceOf(seller.getAddress())).to.be.greaterThanOrEqual(
      targetSellerOwnership
    );
  });

  it("enforces buyer maximum ownership", async () => {
    // Setup sale
    const sellerBalance = await token.balanceOf(seller.getAddress());
    const totalSupply = await token.totalSupply();
    const targetSellerOwnership = (BigInt(totalSupply) * 20n) / 100n;
    const tokensForSale = sellerBalance - targetSellerOwnership;
    const buyerMaxPercent = 15n;
    const buyerMaxTokens = (BigInt(totalSupply) * buyerMaxPercent) / 100n;

    // Get the property ID for our token
    const propertyCount = await tokenAdminContract.getTokenCount();
    const propertyId = propertyCount; // Use the last deployed token's ID

    const tokenPrice = ethers.parseUnits("1", 6); // 1 USDC

    await callTokenFunctionUsingTokenAdmin(
      tokenAdminContract,
      admin,
      propertyId,
      token,
      "setSaleParameters",
      [tokensForSale, tokenPrice, targetSellerOwnership]
    );

    // Give tokens to buyer through adminTransfer up to almost the max
    const initialAmount = buyerMaxTokens - 100n;

    await callTokenFunctionUsingTokenAdmin(
      tokenAdminContract,
      admin,
      propertyId,
      token,
      "adminTransfer",
      [await seller.getAddress(), await buyer.getAddress(), initialAmount]
    );

    await callTokenFunctionUsingTokenAdmin(
      tokenAdminContract,
      admin,
      propertyId,
      token,
      "setRequireSignatureOnTransfer",
      [false]
    );

    // Send some tokens to other account
    const additionalAmount = 200n;
    const safeAmount = buyerMaxTokens - initialAmount;
    // Try to exceed the 15% cap
    await expect(
      token.connect(seller).transfer(await buyer.getAddress(), additionalAmount)
    ).to.be.revertedWith("Buyer exceeds maximum buyer percentage.");

    // Transfer just enough to reach the limit (should succeed)

    expect(
      await token.connect(seller).transfer(await buyer.getAddress(), safeAmount)
    ).to.be.ok;

    expect(await token.balanceOf(buyer.getAddress())).to.equal(buyerMaxTokens);
  });

  describe("after setting up sale parameters", () => {
    let tokenPrice: bigint;
    let propertyId: bigint;
    let totalSupply: bigint;

    beforeEach(async () => {
      // Get the property ID for our token
      const propertyCount = await tokenAdminContract.getTokenCount();
      propertyId = propertyCount; // Use the last deployed token's ID

      // Calculate appropriate values based on seller's balance
      const sellerBalance = await token.balanceOf(await seller.getAddress());
      totalSupply = await token.totalSupply();

      // Target seller ownership is 25% of total supply (different from previous test)
      const targetSellerOwnership = (BigInt(totalSupply) * 25n) / 100n;

      // Token for sale is sellerBalance - targetSellerOwnership
      const tokensForSale = sellerBalance - targetSellerOwnership;

      tokenPrice = ethers.parseUnits("3", 6); // 3 USDC

      await callTokenFunctionUsingTokenAdmin(
        tokenAdminContract,
        admin,
        propertyId,
        token,
        "setSaleParameters",
        [tokensForSale, tokenPrice, targetSellerOwnership]
      );

      // Create the calldata for setSaleParameters function

      // Verify the parameters were set correctly
      expect(await token.tokensForSale()).to.equal(tokensForSale);
      expect(await token.tokenPrice()).to.equal(tokenPrice);
      expect(await token.targetSellerOwnership()).to.equal(
        targetSellerOwnership
      );
    });

    it("allows buying tokens after setting up a sale", async () => {
      // Mint some USDC for the buyer
      await usdcContract.mint(
        await buyer.getAddress(),
        ethers.parseUnits("10000", 6)
      );

      // Approve USDC spending
      const purchaseAmount = 1000n;
      const decimals = await usdcContract.decimals();
      const cost =
        (purchaseAmount * tokenPrice) / BigInt(10 ** Number(decimals));
      await usdcContract.connect(buyer).approve(token.target, cost);

      await callTokenFunctionUsingTokenAdmin(
        tokenAdminContract,
        admin,
        propertyId,
        token,
        "buyTokensFor",
        [await buyer.getAddress(), purchaseAmount]
      );

      // Check balances
      expect(await token.balanceOf(buyer.getAddress())).to.equal(
        purchaseAmount
      );
      expect(await usdcContract.balanceOf(token.target)).to.equal(cost);
    });

    it("handles selling out properly", async () => {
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

      expect(await token.balanceOf(buyer.getAddress())).to.equal(
        buyerMaxTokens
      );
      expect(await token.balanceOf(buyer2.getAddress())).to.equal(
        buyerMaxTokens
      );
      expect(await token.balanceOf(buyer3.getAddress())).to.equal(
        buyerMaxTokens
      );
      expect(await token.balanceOf(buyer4.getAddress())).to.equal(
        buyerMaxTokens
      );
      expect(await token.balanceOf(buyer5.getAddress())).to.equal(
        leftOverTokens
      );

      expect(await token.saleEnded()).to.be.true;
    });

    it("handles reservations correctly", async () => {
      // Mint USDC to buyers
      await usdcContract.mint(
        buyer.getAddress(),
        ethers.parseUnits("10000", 6)
      );

      await usdcContract.mint(
        otherAccount.getAddress(),
        ethers.parseUnits("10000", 6)
      );

      // Approve USDC spending
      const reserveAmount = 1000n;
      const cost = (reserveAmount * tokenPrice) / 10n ** 6n;
      await usdcContract.connect(buyer).approve(token.target, cost);
      await usdcContract.connect(otherAccount).approve(token.target, cost);

      // Cannot reserve zero amount
      await expect(
        callTokenFunctionUsingTokenAdmin(
          tokenAdminContract,
          admin,
          propertyId,
          token,
          "reserveTokensFor",
          [await buyer.getAddress(), 0]
        )
      ).to.be.revertedWithCustomError(tokenAdminContract, "CallFailed");

      // Cannot reserve for zero address
      await expect(
        callTokenFunctionUsingTokenAdmin(
          tokenAdminContract,
          admin,
          propertyId,
          token,
          "reserveTokensFor",
          [ethers.ZeroAddress, reserveAmount]
        )
      ).to.be.revertedWithCustomError(tokenAdminContract, "CallFailed");

      // Cannot reserve more than available
      const tokensForSale = await token.tokensForSale();
      await expect(
        callTokenFunctionUsingTokenAdmin(
          tokenAdminContract,
          admin,
          propertyId,
          token,
          "reserveTokensFor",
          [await buyer.getAddress(), tokensForSale + 1n]
        )
      ).to.be.revertedWithCustomError(tokenAdminContract, "CallFailed");

      // Reserve tokens successfully
      await callTokenFunctionUsingTokenAdmin(
        tokenAdminContract,
        admin,
        propertyId,
        token,
        "reserveTokensFor",
        [await buyer.getAddress(), reserveAmount]
      );

      // Check reservation
      const reservation = await token.pendingReservations(buyer.getAddress());
      expect(reservation.amount).to.equal(reserveAmount);
      expect(await token.totalReserved()).to.equal(reserveAmount);

      // Cannot reserve again for same buyer
      await expect(
        callTokenFunctionUsingTokenAdmin(
          tokenAdminContract,
          admin,
          propertyId,
          token,
          "reserveTokensFor",
          [await buyer.getAddress(), 500n]
        )
      ).to.be.revertedWithCustomError(tokenAdminContract, "CallFailed");

      // Cannot buy different amount than reserved
      await expect(
        callTokenFunctionUsingTokenAdmin(
          tokenAdminContract,
          admin,
          propertyId,
          token,
          "buyTokensFor",
          [await buyer.getAddress(), reserveAmount - 100n]
        )
      ).to.be.revertedWithCustomError(tokenAdminContract, "CallFailed");

      // Buy reserved tokens
      await callTokenFunctionUsingTokenAdmin(
        tokenAdminContract,
        admin,
        propertyId,
        token,
        "buyTokensFor",
        [await buyer.getAddress(), reserveAmount]
      );

      // Reservation should be cleared
      const afterReservation = await token.pendingReservations(
        buyer.getAddress()
      );
      expect(afterReservation.amount).to.equal(0);
      expect(await token.totalReserved()).to.equal(0);
      expect(await token.balanceOf(await buyer.getAddress())).to.equal(
        reserveAmount
      );
    });

    it("handles reservation cancellation correctly", async () => {
      // Reserve tokens for buyer
      const reserveAmount = 1000n;
      await callTokenFunctionUsingTokenAdmin(
        tokenAdminContract,
        admin,
        propertyId,
        token,
        "reserveTokensFor",
        [await buyer.getAddress(), reserveAmount]
      );

      // Check reservation
      const initialReservation = await token.pendingReservations(
        buyer.getAddress()
      );
      expect(initialReservation.amount).to.equal(reserveAmount);
      expect(await token.totalReserved()).to.equal(reserveAmount);

      // Cannot cancel too early
      await expect(
        callTokenFunctionUsingTokenAdmin(
          tokenAdminContract,
          admin,
          propertyId,
          token,
          "cancelReservation",
          [await buyer.getAddress()]
        )
      ).to.be.revertedWithCustomError(tokenAdminContract, "CallFailed");

      // Advance time by 5 days + 1 second
      await ethers.provider.send("evm_increaseTime", [5 * 24 * 60 * 60 + 1]);
      await ethers.provider.send("evm_mine");

      await callTokenFunctionUsingTokenAdmin(
        tokenAdminContract,
        admin,
        propertyId,
        token,
        "cancelReservation",
        [await buyer.getAddress()]
      );

      // Check refund and reservation clearing
      const reservationAfterCancel = await token.pendingReservations(
        await buyer.getAddress()
      );

      // Check that the reservation is cleared
      expect(reservationAfterCancel.amount).to.equal(0);

      // Reserved amount decreased
      expect(await token.totalReserved()).to.equal(0);
    });

    it("verifies increaseSupply does not work when there are still tokens for sale", async () => {
      // It should fail when there are still tokens for sale (> 0)
      await expect(
        callTokenFunctionUsingTokenAdmin(
          tokenAdminContract,
          admin,
          propertyId,
          token,
          "increaseSupply",
          [1000]
        )
      ).to.be.revertedWithCustomError(tokenAdminContract, "CallFailed");
    });

    it("should allow signature transfers while sale is active", async function () {
      await callTokenFunctionUsingTokenAdmin(
        tokenAdminContract,
        admin,
        propertyId,
        token,
        "adminTransfer",
        [await tokenAdminContract.getAddress(), await buyer.getAddress(), 1000]
      );

      const buffer = ethers.randomBytes(32);
      const amount = 100;

      const destinationAddress = await otherAccount.getAddress();

      const senderAddress = await buyer.getAddress();

      const messageHash = ethers.keccak256(
        ethers.solidityPacked(
          ["bytes32", "address", "address", "uint256"],
          [buffer, senderAddress, destinationAddress, amount]
        )
      );

      const signerAddress = await token.getSigner();
      const signerAccount = await ethers.getSigner(signerAddress);

      const signature = await signerAccount.signMessage(
        ethers.getBytes(messageHash)
      );

      const initialBalance = await token.balanceOf(
        await otherAccount.getAddress()
      );

      expect(
        await token
          .connect(buyer)
          .signatureTransfer(buffer, signature, destinationAddress, amount)
      ).to.be.ok;

      const finalBalance = await token.balanceOf(
        await otherAccount.getAddress()
      );

      expect(finalBalance - initialBalance).to.equal(amount);
    });

    describe("Early sale end", () => {
      it("allows ending sale and withdrawing funds", async () => {
        // Mint some USDC for the buyer
        await usdcContract.mint(
          buyer.getAddress(),
          ethers.parseUnits("1000", 6)
        );

        const purchaseAmount = 1000n;
        const usdcCost = purchaseAmount * ethers.parseUnits("3", 6);
        await usdcContract
          .connect(buyer)
          .approve(await token.getAddress(), usdcCost);
        // Attempt to buy tokens
        callTokenFunctionUsingTokenAdmin(
          tokenAdminContract,
          admin,
          propertyId,
          token,
          "buyTokensFor",
          [await buyer.getAddress(), purchaseAmount]
        );

        await callTokenFunctionUsingTokenAdmin(
          tokenAdminContract,
          admin,
          propertyId,
          token,
          "setIsSaleEnded",
          [true]
        );

        expect(await token.saleEnded()).to.equal(true);

        const sellerUsdcBefore = await usdcContract.balanceOf(
          await seller.getAddress()
        );

        const usdcBalance = await usdcContract.balanceOf(
          await token.getAddress()
        );

        await token.connect(seller).withdrawPayment();

        const sellerUsdcAfter = await usdcContract.balanceOf(
          await seller.getAddress()
        );

        expect(sellerUsdcAfter - sellerUsdcBefore).to.equal(usdcBalance);
        expect(await usdcContract.balanceOf(token.target)).to.equal(0);
      });
    });

    describe("Sold out", () => {
      beforeEach(async () => {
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

        expect(await token.balanceOf(buyer.getAddress())).to.equal(
          buyerMaxTokens
        );
        expect(await token.balanceOf(buyer2.getAddress())).to.equal(
          buyerMaxTokens
        );
        expect(await token.balanceOf(buyer3.getAddress())).to.equal(
          buyerMaxTokens
        );
        expect(await token.balanceOf(buyer4.getAddress())).to.equal(
          buyerMaxTokens
        );
        expect(await token.balanceOf(buyer5.getAddress())).to.equal(
          leftOverTokens
        );

        expect(await token.saleEnded()).to.be.true;
      });

      it("allows ending sale and withdrawing funds", async () => {
        const purchaseAmount = 1000n;

        await usdcContract
          .connect(buyer)
          .approve(
            await token.getAddress(),
            purchaseAmount * ethers.parseUnits("3", 6)
          );
        // Attempt to buy more tokens should fail
        await expect(
          callTokenFunctionUsingTokenAdmin(
            tokenAdminContract,
            admin,
            propertyId,
            token,
            "buyTokensFor",
            [await buyer.getAddress(), purchaseAmount]
          )
        ).to.be.revertedWithCustomError(tokenAdminContract, "CallFailed");

        // Withdraw payment
        const sellerUsdcBefore = await usdcContract.balanceOf(
          await seller.getAddress()
        );

        const usdcBalance = await usdcContract.balanceOf(
          await token.getAddress()
        );

        await token.connect(seller).withdrawPayment();

        const sellerUsdcAfter = await usdcContract.balanceOf(
          await seller.getAddress()
        );

        expect(sellerUsdcAfter - sellerUsdcBefore).to.equal(usdcBalance);
        expect(await usdcContract.balanceOf(token.target)).to.equal(0);
      });

      it("verifies increaseSupply should work when there are no tokens for sale", async () => {
        // It should fail when there are still tokens for sale (> 0)
        const initialSupply = await token.totalSupply();

        await callTokenFunctionUsingTokenAdmin(
          tokenAdminContract,
          admin,
          propertyId,
          token,
          "increaseSupply",
          [1000]
        );

        expect(await token.totalSupply()).to.equal(initialSupply + 1000n);
      });

      it("should allow signature transfers", async function () {
        const buffer = ethers.randomBytes(32);
        const amount = 100;

        const destinationAddress = await otherAccount.getAddress();

        const senderAddress = await buyer.getAddress();

        const messageHash = ethers.keccak256(
          ethers.solidityPacked(
            ["bytes32", "address", "address", "uint256"],
            [buffer, senderAddress, destinationAddress, amount]
          )
        );

        const signerAddress = await token.getSigner();
        const signerAccount = await ethers.getSigner(signerAddress);

        const signature = await signerAccount.signMessage(
          ethers.getBytes(messageHash)
        );

        const initialBalance = await token.balanceOf(
          await otherAccount.getAddress()
        );

        await token
          .connect(buyer)
          .signatureTransfer(buffer, signature, destinationAddress, amount);

        const finalBalance = await token.balanceOf(
          await otherAccount.getAddress()
        );

        expect(finalBalance - initialBalance).to.equal(amount);
      });
    });

    it("allows toggling transfers", async () => {
      expect(await token.transfersEnabled()).to.be.true;

      // Only admin can toggle transfers
      await expect(
        token.connect(buyer).toggleTransfers(false)
      ).to.be.revertedWithCustomError(token, "CallerNotAdmin");

      // First give some tokens to buyer via adminTransfer
      await callTokenFunctionUsingTokenAdmin(
        tokenAdminContract,
        admin,
        propertyId,
        token,
        "adminTransfer",
        [await seller.getAddress(), await buyer.getAddress(), 1000]
      );

      // Disable transfers
      await callTokenFunctionUsingTokenAdmin(
        tokenAdminContract,
        admin,
        propertyId,
        token,
        "toggleTransfers",
        [false]
      );
      expect(await token.transfersEnabled()).to.be.false;

      // Allow direct transfers for testing
      await callTokenFunctionUsingTokenAdmin(
        tokenAdminContract,
        admin,
        propertyId,
        token,
        "setRequireSignatureOnTransfer",
        [false]
      );

      // Transfers should fail when transfers are disabled
      await expect(
        token.connect(buyer).transfer(otherAccount.getAddress(), 100)
      ).to.be.revertedWith("Transfers are disabled");

      // Enable transfers
      await callTokenFunctionUsingTokenAdmin(
        tokenAdminContract,
        admin,
        propertyId,
        token,
        "toggleTransfers",
        [true]
      );

      expect(await token.transfersEnabled()).to.be.true;

      // Now transfers should work
      await token.connect(buyer).transfer(otherAccount.getAddress(), 100);
      expect(await token.balanceOf(otherAccount.getAddress())).to.equal(100);
    });

    it("allows updating seller address", async () => {
      expect(await token.seller()).to.equal(await seller.getAddress());

      // Only admin can update seller address
      await expect(
        token.connect(buyer).updateSellerAddress(await newSeller.getAddress())
      ).to.be.revertedWithCustomError(token, "CallerNotAdmin");

      // Can't set to zero address
      await expect(
        callTokenFunctionUsingTokenAdmin(
          tokenAdminContract,
          admin,
          propertyId,
          token,
          "updateSellerAddress",
          [ethers.ZeroAddress]
        )
      ).to.be.revertedWithCustomError(tokenAdminContract, "CallFailed");

      // Update seller address
      await callTokenFunctionUsingTokenAdmin(
        tokenAdminContract,
        admin,
        propertyId,
        token,
        "updateSellerAddress",
        [await newSeller.getAddress()]
      );

      expect(await token.seller()).to.equal(await newSeller.getAddress());
    });

    it("tests direct transfers when disabled", async () => {
      // Direct transfers are blocked when requireSignatureOnTransfer is true
      const transferAmount = 100n;

      await callTokenFunctionUsingTokenAdmin(
        tokenAdminContract,
        admin,
        propertyId,
        token,
        "adminTransfer",
        [await seller.getAddress(), await buyer.getAddress(), transferAmount]
      );

      await expect(
        token
          .connect(buyer)
          .transfer(await otherAccount.getAddress(), transferAmount)
      ).to.be.revertedWith("Direct transfers disabled");

      await expect(
        token.connect(seller).approve(await buyer.getAddress(), transferAmount)
      ).not.to.be.reverted;

      await expect(
        token
          .connect(buyer)
          .transferFrom(
            await buyer.getAddress(),
            await otherAccount.getAddress(),
            transferAmount
          )
      ).to.be.revertedWith("Direct transfers disabled");

      // Allow direct transfers
      await callTokenFunctionUsingTokenAdmin(
        tokenAdminContract,
        admin,
        propertyId,
        token,
        "setRequireSignatureOnTransfer",
        [false]
      );

      // Now transfers should work
      await token
        .connect(buyer)
        .transfer(await otherAccount.getAddress(), transferAmount);
      expect(await token.balanceOf(otherAccount.getAddress())).to.equal(
        transferAmount
      );
    });
  });

  describe("external token", () => {
    it("should deploy an external token", async () => {
      expect(await externalToken.name()).to.equal("ExternalToken");
      expect(await externalToken.symbol()).to.equal("ET");
      expect(await externalToken.totalSupply()).to.equal(
        PROPERTY_TOKEN_INITIAL_SUPPLY
      );
    });

    it("should set sale parameters", async () => {
      // Calculate appropriate values based on seller's balance
      const sellerBalance = await externalToken.balanceOf(
        await newSeller.getAddress()
      );
      const totalSupply = await externalToken.totalSupply();

      // Target seller ownership is 25% of total supply (different from previous test)
      const targetSellerOwnership = (BigInt(totalSupply) * 25n) / 100n;

      // Token for sale is sellerBalance - targetSellerOwnership
      const tokensForSale = sellerBalance - targetSellerOwnership;

      const tokenPrice = ethers.parseUnits("3", 6); // 3 USDC

      await externalToken
        .connect(externalTokenInitialAdmin)
        .setSaleParameters(tokensForSale, tokenPrice, targetSellerOwnership);

      expect(await externalToken.tokensForSale()).to.equal(tokensForSale);
      expect(await externalToken.tokenPrice()).to.equal(tokenPrice);
      expect(await externalToken.targetSellerOwnership()).to.equal(
        targetSellerOwnership
      );
    });

    describe("with set parameters", () => {
      beforeEach(async () => {
        // Calculate appropriate values based on seller's balance
        const sellerBalance = await externalToken.balanceOf(
          await newSeller.getAddress()
        );
        const totalSupply = await externalToken.totalSupply();

        // Target seller ownership is 25% of total supply (different from previous test)
        const targetSellerOwnership = (BigInt(totalSupply) * 25n) / 100n;

        // Token for sale is sellerBalance - targetSellerOwnership
        const tokensForSale = sellerBalance - targetSellerOwnership;

        const tokenPrice = ethers.parseUnits("3", 6); // 3 USDC

        await externalToken
          .connect(externalTokenInitialAdmin)
          .setSaleParameters(tokensForSale, tokenPrice, targetSellerOwnership);
      });

      it("should be able to transfer admin to admin contract", async () => {
        await externalToken
          .connect(externalTokenInitialAdmin)
          .setAdmin(await tokenAdminContract.getAddress());

        expect(await externalToken.admin()).to.equal(
          await tokenAdminContract.getAddress()
        );

        await tokenAdminContract
          .connect(admin)
          .registerExternalProperty(await externalToken.getAddress());
        const id = await tokenAdminContract.getTokenCount();
        const address = await tokenAdminContract
          .connect(admin)
          .getPropertyToken(id);
        expect(await externalToken.getAddress()).to.equal(address);
      });
    });
  });
});
