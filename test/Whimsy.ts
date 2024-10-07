import {
  Signer,
  solidityPacked,
  solidityPackedKeccak256,
  parseEther,
  toBeArray,
} from "ethers";
import { randomBytes } from "crypto";
import { ethers } from "hardhat";
import { WhimsyOffering, WhimsyRouter } from "../typechain-types";
import { expect } from "chai";

let deployer: Signer,
  owner: Signer,
  transferee: Signer,
  defaultSigner: Signer,
  operator: Signer;

let whimsyRouter: WhimsyRouter;
let whimsyCounter = 1;
let whimsyOffering: WhimsyOffering;

const generateSignature = async (
  sender: string,
  to: string,
  value: number
): Promise<{
  buffer: string;
  signature: string;
}> => {
  const buffer = "0x" + randomBytes(32).toString("hex");
  const signedPack = solidityPacked(
    ["bytes32", "address", "address", "uint256"],
    [buffer, sender, to, parseEther(value.toString())]
  );

  const signMessage = solidityPackedKeccak256(["bytes"], [signedPack]);
  const signature = await defaultSigner.signMessage(toBeArray(signMessage));

  return {
    buffer,
    signature,
  };
};

const generateClaimList = async () => {
  const claimerList = [await owner.getAddress()];
  const amountList = [parseEther("100")];

  await expect(
    whimsyRouter.connect(operator).assignClaimList(1, claimerList, amountList)
  ).to.be.not.reverted;
};

const operatorClaim = async () => {
  await generateClaimList();

  await whimsyRouter
    .connect(operator)
    .claim(whimsyCounter, await owner.getAddress());
};

beforeEach(async () => {
  [deployer, owner, transferee, defaultSigner, operator] =
    await ethers.getSigners();

  const WhimsyRouterContract = await ethers.getContractFactory("WhimsyRouter");

  whimsyRouter = await WhimsyRouterContract.deploy();

  await whimsyRouter.assignOperator(await operator.getAddress(), true);
  await whimsyRouter.setSigner(await defaultSigner.getAddress());

  await whimsyRouter.connect(operator).createOffering("First Offering", "OFF");
  const whimsyOfferingAddress = await whimsyRouter.offeringList(whimsyCounter);
  whimsyOffering = await ethers.getContractAt(
    "WhimsyOffering",
    whimsyOfferingAddress
  );
});

describe("Whimsy Test", async () => {
  it("should be able to assign claim list as operator", async () => {
    await generateClaimList();

    expect(
      await whimsyRouter.connect(owner).claimable(whimsyCounter)
    ).to.be.equals(parseEther("100"));
  });

  it("should be able to claim as operator", async () => {
    await generateClaimList();

    await expect(
      whimsyRouter.connect(owner).claim(whimsyCounter, await owner.getAddress())
    ).to.be.revertedWithCustomError(whimsyRouter, "NotOperator");

    await expect(
      whimsyRouter
        .connect(operator)
        .claim(whimsyCounter, await owner.getAddress())
    ).to.be.not.reverted;

    expect(
      await whimsyOffering.balanceOf(await owner.getAddress())
    ).to.be.equals(parseEther("100"));
  });

  it("should be able to claim as standalone user", async () => {
    await generateClaimList();

    await expect(whimsyOffering.connect(owner).claim()).to.be.not.reverted;

    expect(
      await whimsyOffering.balanceOf(await owner.getAddress())
    ).to.be.equals(parseEther("100"));
  });

  it("should be able to transfer tokens as operator", async () => {
    await operatorClaim();

    await expect(
      whimsyRouter
        .connect(owner)
        .transfer(
          whimsyCounter,
          await owner.getAddress(),
          await transferee.getAddress(),
          parseEther("10")
        )
    ).to.be.revertedWithCustomError(whimsyRouter, "NotOperator");

    await expect(
      whimsyRouter
        .connect(operator)
        .transfer(
          whimsyCounter,
          await owner.getAddress(),
          await transferee.getAddress(),
          parseEther("10")
        )
    ).to.be.not.reverted;

    expect(
      await whimsyOffering.balanceOf(await owner.getAddress())
    ).to.be.equals(parseEther("90"));

    expect(
      await whimsyOffering.balanceOf(await transferee.getAddress())
    ).to.be.equals(parseEther("10"));
  });

  it("should be able to transfer tokens as stand alone user", async () => {
    await operatorClaim();

    const ownerAddress = await owner.getAddress();
    const transferredAddress = await transferee.getAddress();

    const signatureData = await generateSignature(
      ownerAddress,
      transferredAddress,
      10
    );

    await expect(
      whimsyOffering
        .connect(owner)
        .signatureTransfer(
          signatureData.buffer,
          signatureData.signature,
          transferredAddress,
          parseEther("10")
        )
    ).to.be.not.reverted;

    expect(
      await whimsyOffering.balanceOf(await owner.getAddress())
    ).to.be.equals(parseEther("90"));

    expect(
      await whimsyOffering.balanceOf(await transferee.getAddress())
    ).to.be.equals(parseEther("10"));
  });

  it("should be able to clawback tokens as operator", async () => {
    await operatorClaim();

    await expect(
      whimsyRouter
        .connect(owner)
        .clawback(whimsyCounter, await owner.getAddress())
    ).to.be.revertedWithCustomError(whimsyRouter, "NotOperator");

    await expect(
      whimsyRouter
        .connect(operator)
        .clawback(whimsyCounter, await owner.getAddress())
    ).to.be.not.reverted;

    expect(
      await whimsyOffering.balanceOf(await owner.getAddress())
    ).to.be.equals(parseEther("0"));

    expect(
      await whimsyOffering.balanceOf(await deployer.getAddress())
    ).to.be.equals(parseEther("100"));
  });
});
