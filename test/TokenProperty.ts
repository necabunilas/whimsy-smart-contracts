import {
  Signer,
  solidityPacked,
  solidityPackedKeccak256,
  parseToUnits,
  toBeArray,
  parseUnits,
  formatUnits,
} from "ethers";
import { ethers } from "hardhat";
import {
  WhimsyPropertyToken,
  WhimsyPropertyTokenAdmin,
  WhimsyPropertyManager,
  MockUSDC,
  WhimsyPropertyTokenFactory,
  WhimsyPropertyGovernanceAdmin,
} from "../typechain-types";
import { expect } from "chai";
import { randomBytes } from "crypto";

let deployer: Signer,
  seller: Signer,
  eltonBuyer: Signer,
  simonBuyer: Signer,
  chrisBuyer: Signer,
  elyBuyer: Signer,
  iwaBuyer: Signer,
  paulBuyer: Signer,
  michaelBuyer: Signer,
  defaultSigner: Signer,
  operator: Signer,
  whimsyAddress: Signer;

let WhimsyAdmin: WhimsyPropertyTokenAdmin;
let SecondaryWhimsyAdmin: WhimsyPropertyTokenAdmin;
let WhimsyManager: WhimsyPropertyManager;
let USDC: MockUSDC;
let WhimsyFactory: WhimsyPropertyTokenFactory;
let GovernanceAdmin: WhimsyPropertyGovernanceAdmin;

const parseToUnits = (amount: string) => {
  return parseUnits(amount, 6);
};

const PROPERTY_NAME = "WHIMSY PROPERTY";
const PROPERTY_SYMBOL = "WHI";
const INITIAL_SUPPLY_DEC = 100;
const PRICE_DEC = 0.5;
const INITIAL_SUPPLY = parseToUnits(INITIAL_SUPPLY_DEC.toString());
const PRICE = parseToUnits(PRICE_DEC.toString());
const FIRST_PROPERTY_ID = 0;

beforeEach(async () => {
  [
    deployer,
    seller,
    eltonBuyer,
    simonBuyer,
    michaelBuyer,
    paulBuyer,
    chrisBuyer,
    iwaBuyer,
    elyBuyer,
    defaultSigner,
    operator,
    whimsyAddress,
  ] = await ethers.getSigners();

  const WhimsyAdminContract = await ethers.getContractFactory(
    "WhimsyPropertyTokenAdmin"
  );

  const WhimsyManagerContract = await ethers.getContractFactory(
    "WhimsyPropertyManager"
  );

  const WhimsyTokenFactoryContract = await ethers.getContractFactory(
    "WhimsyPropertyTokenFactory"
  );

  const WhimsyGovernanceAdminContract = await ethers.getContractFactory(
    "WhimsyPropertyGovernanceAdmin"
  );

  const USDCContract = await ethers.getContractFactory("MockUSDC");

  WhimsyAdmin = await WhimsyAdminContract.deploy(
    whimsyAddress.getAddress(),
    defaultSigner.getAddress()
  );

  SecondaryWhimsyAdmin = await WhimsyAdminContract.deploy(
    whimsyAddress.getAddress(),
    defaultSigner.getAddress()
  );

  WhimsyFactory = await WhimsyTokenFactoryContract.deploy(
    WhimsyAdmin.getAddress()
  );

  GovernanceAdmin = await WhimsyGovernanceAdminContract.deploy();

  USDC = await USDCContract.deploy();
  WhimsyManager = await WhimsyManagerContract.deploy(WhimsyAdmin.getAddress());
  await WhimsyAdmin.setPropertyManagerAddress(WhimsyManager.getAddress());
  await SecondaryWhimsyAdmin.setPropertyManagerAddress(
    WhimsyManager.getAddress()
  );

  await WhimsyAdmin.setTokenFactory(WhimsyFactory.getAddress());
  await WhimsyManager.setGovernanceAdmin(GovernanceAdmin.getAddress());
});

const deployProperty = async (): Promise<WhimsyPropertyToken> => {
  await WhimsyAdmin.connect(deployer).deployProperty(
    PROPERTY_NAME,
    PROPERTY_SYMBOL,
    USDC.getAddress(),
    seller.getAddress(),
    INITIAL_SUPPLY,
    parseToUnits("70"),
    PRICE
  );

  const tokenAddress = await WhimsyAdmin.properties(FIRST_PROPERTY_ID);
  return await ethers.getContractAt("WhimsyPropertyToken", tokenAddress);
};

const generateSignature = async (
  sender: string,
  to: string,
  amount: string
): Promise<{
  buffer: string;
  signature: string;
}> => {
  const buffer = "0x" + randomBytes(32).toString("hex");
  const signedPack = solidityPacked(
    ["bytes32", "address", "address", "uint256"],
    [buffer, sender, to, amount]
  );

  const signMessage = solidityPackedKeccak256(["bytes"], [signedPack]);
  const signature = await defaultSigner.signMessage(toBeArray(signMessage));

  return {
    buffer,
    signature,
  };
};

const jumpTime = async (seconds: number) => {
  await ethers.provider.send("evm_increaseTime", [seconds]);
  await ethers.provider.send("evm_mine");
};

describe("should be able to deploy property token", async () => {
  it("test for seller allocation lower than 10%", async () => {
    await expect(
      WhimsyAdmin.connect(deployer).deployProperty(
        PROPERTY_NAME,
        PROPERTY_SYMBOL,
        USDC.getAddress(),
        seller.getAddress(),
        INITIAL_SUPPLY,
        parseToUnits("96"),
        PRICE
      )
    ).to.be.rejectedWith("Target >= MIN_PERCENT");
  });

  it("test for seller allocatin lower than 30%", async () => {
    await expect(
      WhimsyAdmin.connect(deployer).deployProperty(
        PROPERTY_NAME,
        PROPERTY_SYMBOL,
        USDC.getAddress(),
        seller.getAddress(),
        INITIAL_SUPPLY,
        parseToUnits("10"),
        PRICE
      )
    ).to.be.rejectedWith("Target <= MAX_PERCENT");
  });

  it("token decimals should be the same as the payment amount", async () => {
    const property = await deployProperty();

    expect(await property.decimals()).to.be.equals(await USDC.decimals());
  });

  it("check if whimsy gets his part", async () => {
    const property = await deployProperty();

    expect(await property.balanceOf(whimsyAddress.getAddress())).to.be.equals(
      parseToUnits("3")
    );
  });

  it("check if seller gets his part", async () => {
    const property = await deployProperty();

    expect(await property.balanceOf(seller.getAddress())).to.be.equals(
      parseToUnits("97")
    );
  });
});

describe("should be able to deploy property token", async () => {
  it("can reserve", async () => {
    await deployProperty();

    await expect(
      WhimsyAdmin.reserveTokens(
        FIRST_PROPERTY_ID,
        await eltonBuyer.getAddress(),
        parseToUnits("1")
      )
    ).to.be.ok;
  });

  it("cant reserve again", async () => {
    await deployProperty();

    await expect(
      WhimsyAdmin.reserveTokens(
        FIRST_PROPERTY_ID,
        eltonBuyer.getAddress(),
        parseToUnits("1")
      )
    ).to.be.ok;

    await expect(
      WhimsyAdmin.reserveTokens(
        FIRST_PROPERTY_ID,
        eltonBuyer.getAddress(),
        parseToUnits("1")
      )
    ).to.be.rejectedWith("Already Reserved");
  });

  it("cant reserve for amount higher than available", async () => {
    await deployProperty();

    await expect(
      WhimsyAdmin.reserveTokens(
        FIRST_PROPERTY_ID,
        eltonBuyer.getAddress(),
        parseToUnits("70")
      )
    ).to.be.ok;

    await expect(
      WhimsyAdmin.reserveTokens(
        FIRST_PROPERTY_ID,
        simonBuyer.getAddress(),
        parseToUnits("1")
      )
    ).to.be.rejectedWith("Amount greater than available");
  });
});

describe("it should be able to cancel reserve tokens", async () => {
  it("can cancel reserve", async () => {
    await deployProperty();

    await expect(
      WhimsyAdmin.reserveTokens(
        FIRST_PROPERTY_ID,
        eltonBuyer.getAddress(),
        parseToUnits("1")
      )
    ).to.be.ok;

    await expect(
      WhimsyAdmin.cancelReservation(FIRST_PROPERTY_ID, eltonBuyer.getAddress())
    ).to.be.rejectedWith("Too early for cancellation");

    await jumpTime(16 * 24 * 60 * 60);

    await expect(
      WhimsyAdmin.cancelReservation(FIRST_PROPERTY_ID, eltonBuyer.getAddress())
    ).to.be.ok;
  });
});

describe("it should be able to buy tokens for", async () => {
  it("test when sale is open", async () => {
    await deployProperty();

    await WhimsyAdmin.endSale(FIRST_PROPERTY_ID);

    await expect(
      WhimsyAdmin.buyTokens(FIRST_PROPERTY_ID, eltonBuyer.getAddress(), 0)
    ).to.be.rejectedWith("Sale already ended");
  });

  it("test amount greater than 0", async () => {
    await deployProperty();

    await expect(
      WhimsyAdmin.buyTokens(FIRST_PROPERTY_ID, eltonBuyer.getAddress(), 0)
    ).to.be.rejectedWith("Amount should be greater than 0");
  });

  it("test getting reserved amount", async () => {
    const property = await deployProperty();
    await expect(
      WhimsyAdmin.reserveTokens(
        FIRST_PROPERTY_ID,
        eltonBuyer.getAddress(),
        parseToUnits("1")
      )
    ).to.be.not.rejected;

    await expect(
      WhimsyAdmin.buyTokens(
        FIRST_PROPERTY_ID,
        eltonBuyer.getAddress(),
        parseToUnits("2")
      )
    ).to.be.rejectedWith(
      "There is a reserved amount. Amount should be the same as reserved amount"
    );

    await expect(
      WhimsyAdmin.buyTokens(
        FIRST_PROPERTY_ID,
        eltonBuyer.getAddress(),
        parseToUnits("1")
      )
    ).to.be.not.rejected;

    expect(await property.balanceOf(eltonBuyer.getAddress())).to.be.equals(
      parseToUnits("1")
    );

    expect(await property.balanceOf(seller.getAddress())).to.be.equals(
      parseToUnits("96")
    );
  });

  it("test purchasing with proper cost", async () => {
    const property = await deployProperty();

    await USDC.mint(eltonBuyer.getAddress(), parseToUnits("10"));
    await USDC.connect(eltonBuyer).approve(
      await property.getAddress(),
      parseToUnits("10")
    );

    await expect(
      WhimsyAdmin.buyTokens(
        FIRST_PROPERTY_ID,
        eltonBuyer.getAddress(),
        parseToUnits("2")
      )
    ).to.be.not.rejected;

    expect(await property.balanceOf(seller.getAddress())).to.be.equals(
      parseToUnits("95")
    );

    expect(await property.balanceOf(eltonBuyer.getAddress())).to.be.equals(
      parseToUnits("2")
    );

    expect(await USDC.balanceOf(eltonBuyer.getAddress())).to.be.equals(
      parseToUnits((10 - 2 * PRICE_DEC).toString())
    );

    const details = await property.currentSale();

    expect(details.totalRemainingTokens).to.be.equals(
      parseToUnits((70 - 2).toString())
    );
    expect(details.totalRaised).to.be.equals(parseToUnits((1).toString()));
    expect(details.totalTokensSold).to.be.equals(parseToUnits((2).toString()));
  });
});

describe("should be able to end sale", async () => {
  it("should be able to end sale", async () => {
    const property = await deployProperty();

    await USDC.mint(eltonBuyer.getAddress(), parseToUnits("10"));
    await USDC.connect(eltonBuyer).approve(
      await property.getAddress(),
      parseToUnits("10")
    );

    await expect(
      WhimsyAdmin.buyTokens(
        FIRST_PROPERTY_ID,
        eltonBuyer.getAddress(),
        parseToUnits("2")
      )
    ).to.be.not.rejected;

    await WhimsyAdmin.endSale(FIRST_PROPERTY_ID);

    await expect(
      WhimsyAdmin.buyTokens(
        FIRST_PROPERTY_ID,
        eltonBuyer.getAddress(),
        parseToUnits("2")
      )
    ).to.be.rejectedWith("Sale already ended");

    await expect(
      WhimsyAdmin.reserveTokens(
        FIRST_PROPERTY_ID,
        eltonBuyer.getAddress(),
        parseToUnits("70")
      )
    ).to.be.rejectedWith("Sale has ended");

    await expect(property.connect(seller).withdrawPayment()).to.be.not.rejected;

    expect(await USDC.balanceOf(seller.getAddress())).to.be.equals(
      parseToUnits((1).toString())
    );
  });

  it("should be able to end sale automatically", async () => {
    const property = await deployProperty();

    const approveAndMint = async (buyer: Signer, mintAmount: string) => {
      await USDC.mint(buyer.getAddress(), parseToUnits(mintAmount));
      await USDC.connect(buyer).approve(
        await property.getAddress(),
        parseToUnits(mintAmount)
      );
    };

    await approveAndMint(eltonBuyer, "100");
    await approveAndMint(simonBuyer, "100");
    await approveAndMint(iwaBuyer, "100");
    await approveAndMint(michaelBuyer, "100");
    await approveAndMint(elyBuyer, "100");

    await expect(
      WhimsyAdmin.buyTokens(
        FIRST_PROPERTY_ID,
        eltonBuyer.getAddress(),
        parseToUnits("15")
      )
    ).to.be.not.rejected;

    await expect(
      WhimsyAdmin.buyTokens(
        FIRST_PROPERTY_ID,
        simonBuyer.getAddress(),
        parseToUnits("15")
      )
    ).to.be.not.rejected;

    await expect(
      WhimsyAdmin.buyTokens(
        FIRST_PROPERTY_ID,
        iwaBuyer.getAddress(),
        parseToUnits("15")
      )
    ).to.be.not.rejected;

    await expect(
      WhimsyAdmin.buyTokens(
        FIRST_PROPERTY_ID,
        michaelBuyer.getAddress(),
        parseToUnits("15")
      )
    ).to.be.not.rejected;

    await expect(
      WhimsyAdmin.buyTokens(
        FIRST_PROPERTY_ID,
        elyBuyer.getAddress(),
        parseToUnits("15")
      )
    ).to.be.rejectedWith("Amount greater than available");

    await expect(
      WhimsyAdmin.buyTokens(
        FIRST_PROPERTY_ID,
        elyBuyer.getAddress(),
        parseToUnits("10")
      )
    ).to.be.not.rejected;

    await expect(
      WhimsyAdmin.buyTokens(
        FIRST_PROPERTY_ID,
        elyBuyer.getAddress(),
        parseToUnits("1")
      )
    ).to.be.rejectedWith("Sale already ended");
  });
});

describe("should be able to limit transfer from seller wallet", async () => {
  it("should be able to limit transfer from seller wallet", async () => {
    const property = await deployProperty();

    await WhimsyAdmin.endSale(FIRST_PROPERTY_ID);

    await expect(
      property
        .connect(seller)
        .transfer(eltonBuyer.getAddress(), parseToUnits("96"))
    ).to.be.rejectedWith("Seller must retain minimum ownership.");

    await expect(
      property
        .connect(seller)
        .transfer(eltonBuyer.getAddress(), parseToUnits("10"))
    ).to.be.not.rejected;

    await expect(
      property
        .connect(seller)
        .transfer(paulBuyer.getAddress(), parseToUnits("10"))
    ).to.be.not.rejected;

    await expect(
      property
        .connect(seller)
        .transfer(simonBuyer.getAddress(), parseToUnits("10"))
    ).to.be.not.rejected;

    await expect(
      property
        .connect(seller)
        .transfer(michaelBuyer.getAddress(), parseToUnits("10"))
    ).to.be.not.rejected;

    await expect(
      property
        .connect(seller)
        .transfer(chrisBuyer.getAddress(), parseToUnits("10"))
    ).to.be.not.rejected;

    await expect(
      property
        .connect(seller)
        .transfer(iwaBuyer.getAddress(), parseToUnits("10"))
    ).to.be.not.rejected;

    await expect(
      property
        .connect(seller)
        .transfer(elyBuyer.getAddress(), parseToUnits("10"))
    ).to.be.not.rejected;

    await expect(
      property
        .connect(seller)
        .transfer(simonBuyer.getAddress(), parseToUnits("1"))
    ).to.be.rejectedWith("Seller must retain minimum ownership.");
  });
});

describe("should be able to limit transfer to buyer wallet", async () => {
  it("should be able to limit transfer from seller wallet", async () => {
    const property = await deployProperty();

    await WhimsyAdmin.endSale(FIRST_PROPERTY_ID);

    await expect(
      property
        .connect(seller)
        .transfer(eltonBuyer.getAddress(), parseToUnits("60"))
    ).to.be.rejectedWith("Buyer exceeds maximum buyer percentage.");

    await expect(
      property
        .connect(seller)
        .transfer(eltonBuyer.getAddress(), parseToUnits("15"))
    ).to.be.not.rejected;

    await expect(
      property
        .connect(seller)
        .transfer(simonBuyer.getAddress(), parseToUnits("10"))
    ).to.be.not.rejected;

    await expect(
      property
        .connect(simonBuyer)
        .transfer(eltonBuyer.getAddress(), parseToUnits("1"))
    ).to.be.rejectedWith("Buyer exceeds maximum buyer percentage.");
  });
});

describe("should not be able to transfer if transfer is disabled", async () => {
  it("should not be able to transfer if transfer is disabled", async () => {
    const property = await deployProperty();

    await WhimsyAdmin.endSale(FIRST_PROPERTY_ID);

    await expect(
      property
        .connect(seller)
        .transfer(simonBuyer.getAddress(), parseToUnits("15"))
    ).to.be.not.rejected;

    await WhimsyAdmin.toggleTransfers(FIRST_PROPERTY_ID);

    await expect(
      property
        .connect(simonBuyer)
        .transfer(eltonBuyer.getAddress(), parseToUnits("1"))
    ).to.be.rejectedWith("Transfers are disabled");
  });
});

describe("should be able to transfer with signature transfer", async () => {
  it("should be able to transfer with signature transfer", async () => {
    const property = await deployProperty();

    await WhimsyAdmin.endSale(FIRST_PROPERTY_ID);

    await expect(
      property
        .connect(seller)
        .transfer(simonBuyer.getAddress(), parseToUnits("15"))
    ).to.be.not.rejected;

    await WhimsyAdmin.toggleTransfers(FIRST_PROPERTY_ID);

    await expect(
      property
        .connect(simonBuyer)
        .transfer(eltonBuyer.getAddress(), parseToUnits("1"))
    ).to.be.rejectedWith("Transfers are disabled");
  });
});

describe("should be able to transfer with signature transfer", async () => {
  it("should be able to transfer with signature transfer", async () => {
    const property = await deployProperty();

    await WhimsyAdmin.endSale(FIRST_PROPERTY_ID);

    await expect(
      property
        .connect(seller)
        .transfer(simonBuyer.getAddress(), parseToUnits("15"))
    ).to.be.not.rejected;

    const generatedSignature = await generateSignature(
      await simonBuyer.getAddress(),
      await eltonBuyer.getAddress(),
      parseToUnits("1").toString()
    );

    await expect(
      property
        .connect(simonBuyer)
        .signatureTransfer(
          generatedSignature.buffer,
          generatedSignature.signature,
          eltonBuyer.getAddress(),
          parseToUnits("1").toString()
        )
    ).to.be.not.rejected;

    expect(await property.balanceOf(simonBuyer.getAddress())).to.be.equals(
      parseToUnits((14).toString())
    );

    expect(await property.balanceOf(eltonBuyer.getAddress())).to.be.equals(
      parseToUnits((1).toString())
    );
  });
});

describe("should be able to still transact after changing of property admin contract", async () => {
  it("should be able to still transact after changing of property admin contract", async () => {
    const property = await deployProperty();

    await WhimsyManager.setPropertyAdmin(SecondaryWhimsyAdmin.getAddress());

    await expect(
      property
        .connect(seller)
        .transfer(simonBuyer.getAddress(), parseToUnits("15"))
    ).to.be.not.rejected;

    await SecondaryWhimsyAdmin.toggleTransfers(FIRST_PROPERTY_ID);

    const generatedSignature = await generateSignature(
      await simonBuyer.getAddress(),
      await eltonBuyer.getAddress(),
      parseToUnits("1").toString()
    );

    await expect(
      property
        .connect(simonBuyer)
        .signatureTransfer(
          generatedSignature.buffer,
          generatedSignature.signature,
          eltonBuyer.getAddress(),
          parseToUnits("1").toString()
        )
    ).to.be.not.rejected;

    expect(await property.balanceOf(simonBuyer.getAddress())).to.be.equals(
      parseToUnits((14).toString())
    );

    expect(await property.balanceOf(eltonBuyer.getAddress())).to.be.equals(
      parseToUnits((1).toString())
    );
  });
});
