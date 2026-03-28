import { expect } from "chai";
import { ethers } from "hardhat";
import { SignerWithAddress } from "@nomicfoundation/hardhat-ethers/signers";
import { ERC4626VaultWithFlexibleYield, ERC20Mock } from "../typechain-types";

describe("ERC4626VaultWithFlexibleYield", () => {
  let vault: ERC4626VaultWithFlexibleYield;
  let asset: ERC20Mock;
  let owner: SignerWithAddress;
  let alice: SignerWithAddress;
  let bob: SignerWithAddress;
  let yieldManager: SignerWithAddress;

  const INITIAL_BALANCE = ethers.parseUnits("100000", 6); // 100k USDC
  const ZERO_ADDRESS = ethers.ZeroAddress;

  enum YieldDistributionMode {
    TIME_WEIGHTED = 0,
    PRO_RATA_CLAIM = 1,
    FEE_BASED = 2,
  }

  beforeEach(async () => {
    [owner, alice, bob, yieldManager] = await ethers.getSigners();

    // Deploy mock USDC
    const ERC20Factory = await ethers.getContractFactory("ERC20Mock");
    asset = await ERC20Factory.deploy();

    // Deploy vault
    const VaultFactory = await ethers.getContractFactory(
      "ERC4626VaultWithFlexibleYield"
    );
    vault = await VaultFactory.deploy(
      await asset.getAddress(),
      "Yield Vault",
      "yvUSDC",
      6
    );

    // Mint test tokens
    await asset.mint(alice.address, INITIAL_BALANCE);
    await asset.mint(bob.address, INITIAL_BALANCE);
    await asset.mint(owner.address, INITIAL_BALANCE);

    // Approve vault
    await asset.connect(alice).approve(await vault.getAddress(), ethers.MaxUint256);
    await asset.connect(bob).approve(await vault.getAddress(), ethers.MaxUint256);
    await asset.approve(await vault.getAddress(), ethers.MaxUint256);

    // Add yield manager
    await vault.addYieldManager(yieldManager.address);
  });

  // ============ Core ERC-4626 Tests ============

  describe("Deposit", () => {
    it("should deposit assets and mint shares", async () => {
      const depositAmount = ethers.parseUnits("1000", 6);

      const tx = await vault.connect(alice).deposit(depositAmount, alice.address);
      const receipt = await tx.wait();

      const shares = await vault.balanceOf(alice.address);
      expect(shares).to.be.gt(0);
      expect(await vault.totalAssets()).to.equal(depositAmount);
      expect(await asset.balanceOf(await vault.getAddress())).to.equal(
        depositAmount
      );
    });

    it("should deduct deposit fee correctly", async () => {
      await vault.setFees(50, 50, 0); // 0.5% deposit fee

      const depositAmount = ethers.parseUnits("1000", 6);
      const expectedFee = (depositAmount * BigInt(50)) / BigInt(10000);
      const expectedAssets = depositAmount - expectedFee;

      await vault.connect(alice).deposit(depositAmount, alice.address);

      expect(await vault.totalAssets()).to.equal(expectedAssets);
      expect(await vault.accumulatedFees()).to.equal(expectedFee);
    });

    it("should revert on zero deposit", async () => {
      await expect(
        vault.connect(alice).deposit(0, alice.address)
      ).to.be.revertedWith("Deposit amount must be > 0");
    });

    it("should transfer fee recipient correctly", async () => {
      await vault.setFees(100, 0, 0); // 1% deposit fee

      const depositAmount = ethers.parseUnits("1000", 6);
      const expectedFee = (depositAmount * BigInt(100)) / BigInt(10000);

      await vault.connect(alice).deposit(depositAmount, alice.address);

      const vaultBalance = await asset.balanceOf(await vault.getAddress());
      expect(vaultBalance).to.equal(depositAmount);
    });
  });

  describe("Withdraw", () => {
    beforeEach(async () => {
      const depositAmount = ethers.parseUnits("1000", 6);
      await vault.connect(alice).deposit(depositAmount, alice.address);
    });

    it("should withdraw assets and burn shares", async () => {
      const withdrawAmount = ethers.parseUnits("500", 6);
      const sharesBefore = await vault.balanceOf(alice.address);

      await vault
        .connect(alice)
        .withdraw(withdrawAmount, alice.address, alice.address);

      const sharesAfter = await vault.balanceOf(alice.address);
      expect(sharesAfter).to.be.lt(sharesBefore);
      expect(await asset.balanceOf(alice.address)).to.equal(
        INITIAL_BALANCE - ethers.parseUnits("500", 6)
      );
    });

    it("should deduct withdraw fee", async () => {
      await vault.setFees(0, 50, 0); // 0.5% withdraw fee

      const withdrawAmount = ethers.parseUnits("500", 6);
      const expectedFee = (withdrawAmount * BigInt(50)) / BigInt(10000);

      await vault
        .connect(alice)
        .withdraw(withdrawAmount, alice.address, alice.address);

      expect(await vault.accumulatedFees()).to.equal(expectedFee);
    });

    it("should revert on zero withdraw", async () => {
      await expect(
        vault
          .connect(alice)
          .withdraw(0, alice.address, alice.address)
      ).to.be.revertedWith("Withdraw amount must be > 0");
    });

    it("should revert on insufficient balance", async () => {
      const withdrawAmount = ethers.parseUnits("2000", 6);
      await expect(
        vault
          .connect(alice)
          .withdraw(withdrawAmount, alice.address, alice.address)
      ).to.be.reverted;
    });
  });

  describe("Mint & Redeem", () => {
    it("should mint shares for assets", async () => {
      const sharesToMint = ethers.parseUnits("500", 6);

      const tx = await vault
        .connect(alice)
        .mint(sharesToMint, alice.address);
      await tx.wait();

      expect(await vault.balanceOf(alice.address)).to.equal(sharesToMint);
    });

    it("should redeem shares for assets", async () => {
      const depositAmount = ethers.parseUnits("1000", 6);
      const sharesToRedeem = ethers.parseUnits("500", 6);

      await vault.connect(alice).deposit(depositAmount, alice.address);
      const assetsReceived = await vault
        .connect(alice)
        .redeem.staticCall(sharesToRedeem, alice.address, alice.address);

      expect(assetsReceived).to.be.gt(0);
    });

    it("should preview deposit correctly", async () => {
      await vault.setFees(50, 0, 0);

      const depositAmount = ethers.parseUnits("1000", 6);
      const previewShares = await vault.previewDeposit(depositAmount);

      const actualShares = await vault.connect(alice).deposit.staticCall(
        depositAmount,
        alice.address
      );

      expect(actualShares).to.equal(previewShares);
    });

    it("should preview withdraw correctly", async () => {
      const depositAmount = ethers.parseUnits("1000", 6);
      await vault.connect(alice).deposit(depositAmount, alice.address);

      const withdrawAmount = ethers.parseUnits("500", 6);
      const previewShares = await vault.previewWithdraw(withdrawAmount);

      const actualShares = await vault.connect(alice).withdraw.staticCall(
        withdrawAmount,
        alice.address,
        alice.address
      );

      expect(actualShares).to.equal(previewShares);
    });
  });

  describe("Conversions", () => {
    it("should convert assets to shares and back", async () => {
      const depositAmount = ethers.parseUnits("1000", 6);
      await vault.connect(alice).deposit(depositAmount, alice.address);

      const shares = await vault.convertToShares(ethers.parseUnits("1000", 6));
      const assetsBack = await vault.convertToAssets(shares);

      expect(assetsBack).to.equal(ethers.parseUnits("1000", 6));
    });

    it("should return correct max deposit/withdraw/redeem", async () => {
      const depositAmount = ethers.parseUnits("1000", 6);
      await vault.connect(alice).deposit(depositAmount, alice.address);

      const maxDeposit = await vault.maxDeposit(alice.address);
      expect(maxDeposit).to.equal(ethers.MaxUint256);

      const maxWithdraw = await vault.maxWithdraw(alice.address);
      expect(maxWithdraw).to.be.gt(0);

      const maxRedeem = await vault.maxRedeem(alice.address);
      expect(maxRedeem).to.equal(await vault.balanceOf(alice.address));
    });
  });

  // ============ Time-Weighted Yield Tests ============

  describe("Time-Weighted Yield Distribution", () => {
    beforeEach(async () => {
      await vault.setYieldMode(YieldDistributionMode.TIME_WEIGHTED);
    });

    it("should distribute yield and increase exchange rate", async () => {
      const depositAmount = ethers.parseUnits("1000", 6);
      await vault.connect(alice).deposit(depositAmount, alice.address);

      const exchangeRateBefore = await vault.convertToAssets(
        ethers.parseUnits("1", 6)
      );

      const yieldAmount = ethers.parseUnits("100", 6);
      await asset.mint(await vault.getAddress(), yieldAmount);
      await vault.connect(yieldManager).distributeYield(yieldAmount);

      const exchangeRateAfter = await vault.convertToAssets(
        ethers.parseUnits("1", 6)
      );

      expect(exchangeRateAfter).to.be.gt(exchangeRateBefore);
      expect(await vault.totalAssets()).to.equal(
        depositAmount + yieldAmount
      );
    });

    it("should benefit all shareholders equally", async () => {
      const depositAmount = ethers.parseUnits("1000", 6);
      await vault.connect(alice).deposit(depositAmount, alice.address);
      const sharesAlice = await vault.balanceOf(alice.address);

      await vault.connect(bob).deposit(depositAmount, bob.address);
      const sharesBob = await vault.balanceOf(bob.address);

      const yieldAmount = ethers.parseUnits("100", 6);
      await asset.mint(await vault.getAddress(), yieldAmount);
      await vault.connect(yieldManager).distributeYield(yieldAmount);

      const aliceAssets = await vault.convertToAssets(sharesAlice);
      const bobAssets = await vault.convertToAssets(sharesBob);

      expect(aliceAssets).to.be.closeTo(
        depositAmount + ethers.parseUnits("50", 6),
        ethers.parseUnits("1", 6)
      );
      expect(bobAssets).to.be.closeTo(
        depositAmount + ethers.parseUnits("50", 6),
        ethers.parseUnits("1", 6)
      );
    });

    it("should compound yield on multiple distributions", async () => {
      const depositAmount = ethers.parseUnits("1000", 6);
      await vault.connect(alice).deposit(depositAmount, alice.address);

      // First yield
      const yield1 = ethers.parseUnits("100", 6);
      await asset.mint(await vault.getAddress(), yield1);
      await vault.connect(yieldManager).distributeYield(yield1);

      const totalAfterYield1 = await vault.totalAssets();

      // Second yield
      const yield2 = ethers.parseUnits("50", 6);
      await asset.mint(await vault.getAddress(), yield2);
      await vault.connect(yieldManager).distributeYield(yield2);

      expect(await vault.totalAssets()).to.equal(
        totalAfterYield1 + yield2
      );
    });
  });

  // ============ Pro-Rata Claim Yield Tests ============

  describe("Pro-Rata Claim Yield Distribution", () => {
    beforeEach(async () => {
      await vault.setYieldMode(YieldDistributionMode.PRO_RATA_CLAIM);
    });

    it("should distribute yield to claimable rewards pool", async () => {
      const depositAmount = ethers.parseUnits("1000", 6);
      await vault.connect(alice).deposit(depositAmount, alice.address);

      const yieldAmount = ethers.parseUnits("100", 6);
      await asset.mint(await vault.getAddress(), yieldAmount);
      await vault.connect(yieldManager).distributeYield(yieldAmount);

      const balanceBefore = await asset.balanceOf(alice.address);
      await vault.connect(alice).claimRewards();
      const balanceAfter = await asset.balanceOf(alice.address);

      expect(balanceAfter).to.be.gt(balanceBefore);
    });

    it("should give pro-rata shares based on ownership", async () => {
      // Alice: 1000, Bob: 2000
      await vault.connect(alice).deposit(ethers.parseUnits("1000", 6), alice.address);
      await vault.connect(bob).deposit(ethers.parseUnits("2000", 6), bob.address);

      const yieldAmount = ethers.parseUnits("300", 6);
      await asset.mint(await vault.getAddress(), yieldAmount);
      await vault.connect(yieldManager).distributeYield(yieldAmount);

      const aliceBalanceBefore = await asset.balanceOf(alice.address);
      const bobBalanceBefore = await asset.balanceOf(bob.address);

      await vault.connect(alice).claimRewards();
      await vault.connect(bob).claimRewards();

      const aliceReward = (await asset.balanceOf(alice.address)) - aliceBalanceBefore;
      const bobReward = (await asset.balanceOf(bob.address)) - bobBalanceBefore;

      // Bob should get ~2x reward
      const ratio = bobReward / aliceReward;
      expect(ratio).to.be.closeTo(BigInt(2), BigInt(1));
    });

    it("should prevent double claiming", async () => {
      const depositAmount = ethers.parseUnits("1000", 6);
      await vault.connect(alice).deposit(depositAmount, alice.address);

      const yieldAmount = ethers.parseUnits("100", 6);
      await asset.mint(await vault.getAddress(), yieldAmount);
      await vault.connect(yieldManager).distributeYield(yieldAmount);

      // First claim succeeds
      await expect(vault.connect(alice).claimRewards()).not.to.be.reverted;

      // Second claim without new yield reverts
      await expect(vault.connect(alice).claimRewards()).to.be.revertedWith(
        "No rewards to claim"
      );
    });
  });

  // ============ Fee-Based Yield Tests ============

  describe("Fee-Based Yield Distribution", () => {
    it("should accumulate deposit fees", async () => {
      await vault.setFees(100, 0, 0); // 1% deposit fee

      const depositAmount = ethers.parseUnits("1000", 6);
      await vault.connect(alice).deposit(depositAmount, alice.address);

      const expectedFee = (depositAmount * BigInt(100)) / BigInt(10000);
      expect(await vault.accumulatedFees()).to.equal(expectedFee);
    });

    it("should accumulate withdraw fees", async () => {
      await vault.setFees(50, 50, 0);

      const depositAmount = ethers.parseUnits("1000", 6);
      await vault.connect(alice).deposit(depositAmount, alice.address);

      const withdrawAmount = ethers.parseUnits("500", 6);
      await vault
        .connect(alice)
        .withdraw(withdrawAmount, alice.address, alice.address);

      const expectedWithdrawFee = (withdrawAmount * BigInt(50)) / BigInt(10000);
      const expectedDepositFee = (depositAmount * BigInt(50)) / BigInt(10000);

      expect(await vault.accumulatedFees()).to.be.closeTo(
        expectedDepositFee + expectedWithdrawFee,
        ethers.parseUnits("1", 6)
      );
    });

    it("should liquidate fees as yield", async () => {
      await vault.setYieldMode(YieldDistributionMode.TIME_WEIGHTED);
      await vault.setFees(100, 0, 5000); // 1% deposit, 50% of fees → yield

      const depositAmount = ethers.parseUnits("1000", 6);
      await vault.connect(alice).deposit(depositAmount, alice.address);

      const fees = await vault.accumulatedFees();
      const expectedYield = (fees * BigInt(5000)) / BigInt(10000);

      const totalAssetsBefore = await vault.totalAssets();
      await vault.connect(yieldManager).liquidateFeesAsYield();

      expect(await vault.totalAssets()).to.be.closeTo(
        totalAssetsBefore + expectedYield,
        ethers.parseUnits("1", 6)
      );
    });
  });

  // ============ Access Control Tests ============

  describe("Access Control", () => {
    it("should restrict yield distribution to managers", async () => {
      vault.setYieldMode(YieldDistributionMode.TIME_WEIGHTED);

      const yieldAmount = ethers.parseUnits("100", 6);
      await asset.mint(await vault.getAddress(), yieldAmount);

      await expect(
        vault.connect(alice).distributeYield(yieldAmount)
      ).to.be.revertedWith("Not a yield manager");

      await expect(
        vault.connect(yieldManager).distributeYield(yieldAmount)
      ).not.to.be.reverted;
    });

    it("should restrict fee configuration to owner", async () => {
      await expect(
        vault.connect(alice).setFees(50, 50, 5000)
      ).to.be.reverted;

      await expect(vault.setFees(50, 50, 5000)).not.to.be.reverted;
    });

    it("should allow owner to add/remove yield managers", async () => {
      const newManager = alice.address;

      await vault.addYieldManager(newManager);
      expect(await vault.isYieldManager(newManager)).to.be.true;

      await vault.removeYieldManager(newManager);
      expect(await vault.isYieldManager(newManager)).to.be.false;
    });

    it("should prevent non-owner from adding managers", async () => {
      await expect(
        vault.connect(alice).addYieldManager(bob.address)
      ).to.be.reverted;
    });
  });

  // ============ Allowance & Approval Tests ============

  describe("Allowance & Approvals", () => {
    it("should handle approve and transferFrom", async () => {
      const depositAmount = ethers.parseUnits("1000", 6);
      await vault.connect(alice).deposit(depositAmount, alice.address);

      const shares = await vault.balanceOf(alice.address);
      await vault.connect(alice).approve(bob.address, shares);

      expect(await vault.allowance(alice.address, bob.address)).to.equal(shares);
    });

    it("should allow approved user to withdraw", async () => {
      const depositAmount = ethers.parseUnits("1000", 6);
      await vault.connect(alice).deposit(depositAmount, alice.address);

      const shares = await vault.balanceOf(alice.address);
      await vault.connect(alice).approve(bob.address, shares);

      const withdrawAmount = ethers.parseUnits("500", 6);
      await vault
        .connect(bob)
        .withdraw(withdrawAmount, bob.address, alice.address);

      expect(await asset.balanceOf(bob.address)).to.be.gt(0);
    });

    it("should revert on insufficient allowance", async () => {
      const depositAmount = ethers.parseUnits("1000", 6);
      await vault.connect(alice).deposit(depositAmount, alice.address);

      const withdrawAmount = ethers.parseUnits("500", 6);
      await expect(
        vault
          .connect(bob)
          .withdraw(withdrawAmount, bob.address, alice.address)
      ).to.be.reverted;
    });
  });

  // ============ Edge Cases & Emergency Tests ============

  describe("Emergency Functions", () => {
    it("should allow owner to withdraw accumulated fees", async () => {
      await vault.setFees(100, 0, 0);

      const depositAmount = ethers.parseUnits("1000", 6);
      await vault.connect(alice).deposit(depositAmount, alice.address);

      const fees = await vault.accumulatedFees();
      const balanceBefore = await asset.balanceOf(owner.address);

      await vault.emergencyWithdrawFees(owner.address);

      expect(await vault.accumulatedFees()).to.equal(0);
      expect(await asset.balanceOf(owner.address)).to.equal(
        balanceBefore + fees
      );
    });

    it("should allow owner to emergency withdraw all assets", async () => {
      const depositAmount = ethers.parseUnits("1000", 6);
      await vault.connect(alice).deposit(depositAmount, alice.address);

      const balanceBefore = await asset.balanceOf(owner.address);
      const vaultBalance = await asset.balanceOf(await vault.getAddress());

      await vault.emergencyWithdraw(owner.address);

      expect(await asset.balanceOf(await vault.getAddress())).to.equal(0);
      expect(await asset.balanceOf(owner.address)).to.equal(
        balanceBefore + vaultBalance
      );
    });
  });

  // ============ Integration Tests ============

  describe("Integration Scenarios", () => {
    it("should handle complex multi-user scenario", async () => {
      await vault.setYieldMode(YieldDistributionMode.TIME_WEIGHTED);
      await vault.setFees(50, 50, 5000);

      // Multiple deposits
      await vault.connect(alice).deposit(ethers.parseUnits("1000", 6), alice.address);
      await vault.connect(bob).deposit(ethers.parseUnits("2000", 6), bob.address);
      await vault.connect(owner).deposit(ethers.parseUnits("1500", 6), owner.address);

      // Distribute yield
      await asset.mint(await vault.getAddress(), ethers.parseUnits("300", 6));
      await vault.connect(yieldManager).distributeYield(ethers.parseUnits("300", 6));

      // Users withdraw
      await vault.connect(alice).withdraw(ethers.parseUnits("500", 6), alice.address, alice.address);

      // New yield
      await asset.mint(await vault.getAddress(), ethers.parseUnits("100", 6));
      await vault.connect(yieldManager).distributeYield(ethers.parseUnits("100", 6));

      // Verify vault is solvent
      const totalAssets = await vault.totalAssets();
      const vaultBalance = await asset.balanceOf(await vault.getAddress());
      expect(vaultBalance).to.be.gte(totalAssets);
    });

    it("should switch between yield modes", async () => {
      // Start with TIME_WEIGHTED
      await vault.setYieldMode(YieldDistributionMode.TIME_WEIGHTED);
      await vault.connect(alice).deposit(ethers.parseUnits("1000", 6), alice.address);

      // Switch to PRO_RATA_CLAIM
      await vault.setYieldMode(YieldDistributionMode.PRO_RATA_CLAIM);
      await vault.connect(bob).deposit(ethers.parseUnits("1000", 6), bob.address);

      // Distribute yield
      await asset.mint(await vault.getAddress(), ethers.parseUnits("100", 6));
      await vault.connect(yieldManager).distributeYield(ethers.parseUnits("100", 6));

      // Claim works
      await expect(vault.connect(bob).claimRewards()).not.to.be.reverted;
    });
  });
});
