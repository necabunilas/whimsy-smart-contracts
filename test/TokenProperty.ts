import {
  Signer,
  solidityPacked,
  solidityPackedKeccak256,
  parseToUnits,
  toBeArray,
  parseUnits,
} from "ethers";
import { ethers } from "hardhat";
import {
  WhimsyPropertyToken,
  WhimsyPropertyTokenAdmin,
  WhimsyPropertyManager,
  MockUSDC,
} from "../typechain-types";
import { expect } from "chai";

let deployer: Signer,
  seller: Signer,
  eltonBuyer: Signer,
  simonBuyer: Signer,
  defaultSigner: Signer,
  operator: Signer,
  whimsyAddress: Signer;

let WhimsyAdmin: WhimsyPropertyTokenAdmin;
let WhimsyManager: WhimsyPropertyManager;
let USDC: MockUSDC;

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

  const USDCContract = await ethers.getContractFactory("MockUSDC");

  WhimsyAdmin = await WhimsyAdminContract.deploy(
    whimsyAddress.getAddress(),
    defaultSigner.getAddress()
  );

  USDC = await USDCContract.deploy();
  WhimsyManager = await WhimsyManagerContract.deploy(WhimsyAdmin.getAddress());
  await WhimsyAdmin.setPropertyManagerAddress(WhimsyManager.getAddress());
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

  it("check if seller gets his part", async () => {
    const property = await deployProperty();

    expect(await property.balanceOf(whimsyAddress.getAddress())).to.be.equals(
      parseToUnits("3")
    );
  });

  it("check if whimsy recipient address gets his part", async () => {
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
  });
});

//   it("should be able to end sale", async () => {
//     // test setting of closing
//     // test auto close when purchasing full amount
//     // test if can still purchase and reserve
//   });

//   it("should be able to limit transfer from seller wallet", async () => {
//     // transfer amount shouldnt go lower than seller target ownership
//   });

//   it("should be able to limit transfer to buyer wallet", async () => {
//     // transfer amount shouldnt go higher than buyers max ownership
//   });

//   it("should not be able to transfer if transfer is disabled", async () => {
//     // transfer shouldnt not go trough if disabled
//   });

//   it("should be able to transfer with signature transfer", async () => {
//     // signature transfer should be be allowed
//     // check if restrictions on seller and buyer max still applies
//   });

//   it("should be able to still transact after changing of property admin contract", async () => {});
