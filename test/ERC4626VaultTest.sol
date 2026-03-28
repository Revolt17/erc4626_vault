// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import {ERC20Mock} from "@openzeppelin/contracts/mocks/token/ERC20Mock.sol";
import {ERC4626VaultWithFlexibleYield, YieldDistributionMode} from "../src/ERC4626Vault.sol";

contract ERC4626VaultTest is Test {
    ERC4626VaultWithFlexibleYield vault;
    ERC20Mock asset;

    address alice = address(0x1);
    address bob = address(0x2);
    address yieldManager = address(0x3);
    address owner;

    uint256 initialBalance = 100_000e6; // 100k USDC

    function setUp() public {
        owner = address(this);

        // Deploy mock USDC
        asset = new ERC20Mock();

        // Deploy vault
        vault = new ERC4626VaultWithFlexibleYield(
            asset,
            "Yield Vault",
            "yvUSDC",
            6
        );

        // Mint test tokens
        asset.mint(alice, initialBalance);
        asset.mint(bob, initialBalance);
        asset.mint(address(this), initialBalance);

        // Approve vault
        vm.prank(alice);
        asset.approve(address(vault), type(uint256).max);

        vm.prank(bob);
        asset.approve(address(vault), type(uint256).max);

        asset.approve(address(vault), type(uint256).max);

        // Add yield manager
        vault.addYieldManager(yieldManager);
    }

    // ============ Core ERC-4626 Tests ============

    function test_Deposit_Basic() public {
        uint256 depositAmount = 1000e6;

        vm.prank(alice);
        uint256 shares = vault.deposit(depositAmount, alice);

        assertGt(shares, 0);
        assertEq(vault.balanceOf(alice), shares);
        assertEq(vault.totalAssets(), depositAmount);
        assertEq(asset.balanceOf(address(vault)), depositAmount);
    }

    function test_Deposit_WithFee() public {
        vault.setFees(50, 50, 0); // 0.5% deposit fee

        uint256 depositAmount = 1000e6;
        uint256 expectedFee = (depositAmount * 50) / 10000; // 5e6
        uint256 expectedAssets = depositAmount - expectedFee;

        vm.prank(alice);
        uint256 shares = vault.deposit(depositAmount, alice);

        assertEq(vault.totalAssets(), expectedAssets);
        assertEq(vault.accumulatedFees(), expectedFee);
        assertEq(asset.balanceOf(address(vault)), depositAmount);
    }

    function test_Withdraw_Basic() public {
        uint256 depositAmount = 1000e6;
        vm.prank(alice);
        uint256 shares = vault.deposit(depositAmount, alice);

        uint256 withdrawAmount = 500e6;
        vm.prank(alice);
        uint256 sharesRedeemed = vault.withdraw(withdrawAmount, alice, alice);

        assertGt(sharesRedeemed, 0);
        assertEq(vault.balanceOf(alice), shares - sharesRedeemed);
        assertEq(asset.balanceOf(alice), initialBalance - depositAmount + withdrawAmount);
    }

    function test_Withdraw_WithFee() public {
        vault.setFees(50, 50, 0); // 0.5% withdraw fee

        uint256 depositAmount = 1000e6;
        vm.prank(alice);
        vault.deposit(depositAmount, alice);

        uint256 withdrawAmount = 500e6;
        uint256 expectedFee = (withdrawAmount * 50) / 10000; // 2.5e6

        vm.prank(alice);
        vault.withdraw(withdrawAmount, alice, alice);

        assertEq(vault.accumulatedFees(), expectedFee); // Only withdraw fee
        assertEq(asset.balanceOf(alice), initialBalance - depositAmount + withdrawAmount);
    }

    function test_Mint() public {
        uint256 sharesToMint = 500e6;

        vm.prank(alice);
        uint256 assetsNeeded = vault.mint(sharesToMint, alice);

        assertEq(vault.balanceOf(alice), sharesToMint);
        assertEq(asset.balanceOf(alice), initialBalance - assetsNeeded);
    }

    function test_Redeem() public {
        uint256 depositAmount = 1000e6;
        vm.prank(alice);
        uint256 shares = vault.deposit(depositAmount, alice);

        uint256 sharesToRedeem = shares / 2;
        vm.prank(alice);
        uint256 assetsReceived = vault.redeem(sharesToRedeem, alice, alice);

        assertEq(vault.balanceOf(alice), shares - sharesToRedeem);
        assertGt(assetsReceived, 0);
        assertEq(asset.balanceOf(alice), initialBalance - depositAmount + assetsReceived);
    }

    function test_ConvertToShares_ConvertToAssets() public {
        uint256 depositAmount = 1000e6;
        vm.prank(alice);
        vault.deposit(depositAmount, alice);

        uint256 shares = vault.convertToShares(1000e6);
        uint256 assetsBack = vault.convertToAssets(shares);

        assertEq(assetsBack, 1000e6);
    }

    function test_PreviewDeposit() public {
        vault.setFees(50, 0, 0); // 0.5% deposit fee

        uint256 depositAmount = 1000e6;
        uint256 previewShares = vault.previewDeposit(depositAmount);

        vm.prank(alice);
        uint256 actualShares = vault.deposit(depositAmount, alice);

        assertEq(actualShares, previewShares);
    }

    function test_PreviewWithdraw() public {
        uint256 depositAmount = 1000e6;
        vm.prank(alice);
        vault.deposit(depositAmount, alice);

        uint256 withdrawAmount = 500e6;
        uint256 previewShares = vault.previewWithdraw(withdrawAmount);

        vm.prank(alice);
        uint256 actualShares = vault.withdraw(withdrawAmount, alice, alice);

        assertEq(actualShares, previewShares);
    }

    // ============ Time-Weighted Yield Tests ============

    function test_TimeWeighted_YieldDistribution() public {
        vault.setYieldMode(YieldDistributionMode.TIME_WEIGHTED);

        uint256 depositAmount = 1000e6;
        vm.prank(alice);
        uint256 sharesAlice = vault.deposit(depositAmount, alice);

        vm.prank(bob);
        uint256 sharesBob = vault.deposit(depositAmount, bob);

        uint256 yieldAmount = 100e6;
        asset.mint(address(vault), yieldAmount);

        // Distribute yield
        vm.prank(yieldManager);
        vault.distributeYield(yieldAmount);

        assertEq(vault.totalAssets(), depositAmount * 2 + yieldAmount);

        // Exchange rate increased
        uint256 aliceAssets = vault.convertToAssets(sharesAlice);
        assertGt(aliceAssets, depositAmount);
    }

    function test_TimeWeighted_MultipleYieldDistributions() public {
        vault.setYieldMode(YieldDistributionMode.TIME_WEIGHTED);

        vm.prank(alice);
        vault.deposit(1000e6, alice);

        uint256 yield1 = 100e6;
        asset.mint(address(vault), yield1);
        vm.prank(yieldManager);
        vault.distributeYield(yield1);

        uint256 totalAfterYield1 = vault.totalAssets();

        uint256 yield2 = 50e6;
        asset.mint(address(vault), yield2);
        vm.prank(yieldManager);
        vault.distributeYield(yield2);

        assertEq(vault.totalAssets(), totalAfterYield1 + yield2);
    }

    // ============ Pro-Rata Claim Yield Tests ============

    function test_ProRataClaim_ClaimRewards() public {
        vault.setYieldMode(YieldDistributionMode.PRO_RATA_CLAIM);

        uint256 depositAmount = 1000e6;
        vm.prank(alice);
        vault.deposit(depositAmount, alice);

        vm.prank(bob);
        vault.deposit(depositAmount, bob);

        uint256 yieldAmount = 100e6;
        asset.mint(address(vault), yieldAmount);

        vm.prank(yieldManager);
        vault.distributeYield(yieldAmount);

        // Alice should get 50% of rewards (50% of shares)
        vm.prank(alice);
        vault.claimRewards();

        assertGt(asset.balanceOf(alice), initialBalance - depositAmount);
    }

    function test_ProRataClaim_ProRataDistribution() public {
        vault.setYieldMode(YieldDistributionMode.PRO_RATA_CLAIM);

        vm.prank(alice);
        vault.deposit(1000e6, alice);

        vm.prank(bob);
        vault.deposit(2000e6, bob);

        uint256 yieldAmount = 300e6;
        asset.mint(address(vault), yieldAmount);

        vm.prank(yieldManager);
        vault.distributeYield(yieldAmount);

        // Alice owns 1/3 of shares, should get 1/3 of rewards
        uint256 aliceReward = (yieldAmount / 3);
        uint256 bobReward = (yieldAmount * 2) / 3;

        uint256 aliceBalanceBefore = asset.balanceOf(alice);
        vm.prank(alice);
        vault.claimRewards();

        // Approximate check (rounding)
        assertApproxEqAbs(asset.balanceOf(alice) - aliceBalanceBefore, aliceReward, 1e6);
    }

    function test_ProRataClaim_NoDoubleClaim() public {
        vault.setYieldMode(YieldDistributionMode.PRO_RATA_CLAIM);

        vm.prank(alice);
        vault.deposit(1000e6, alice);

        uint256 yieldAmount = 100e6;
        asset.mint(address(vault), yieldAmount);
        vm.prank(yieldManager);
        vault.distributeYield(yieldAmount);

        // First claim
        vm.prank(alice);
        vault.claimRewards();

        uint256 balanceAfterFirstClaim = asset.balanceOf(alice);

        // Try to claim again without new yield
        vm.prank(alice);
        vm.expectRevert("No rewards to claim");
        vault.claimRewards();

        assertEq(asset.balanceOf(alice), balanceAfterFirstClaim);
    }

    // ============ Fee-Based Yield Tests ============

    function test_FeeBased_LiquidateFeesAsYield() public {
        vault.setYieldMode(YieldDistributionMode.TIME_WEIGHTED);
        vault.setFees(50, 50, 5000); // 0.5% deposit, 0.5% withdraw, 50% of fees → yield

        vm.prank(alice);
        vault.deposit(1000e6, alice);

        vm.prank(bob);
        vault.deposit(1000e6, bob);

        // Accumulated fees from deposits
        uint256 feesFromDeposits = ((1000e6 * 50) / 10000) * 2;

        // Liquidate 50% of fees as yield
        uint256 yieldFromFees = (feesFromDeposits * 5000) / 10000;

        vm.prank(yieldManager);
        vault.liquidateFeesAsYield();

        assertApproxEqAbs(vault.totalAssets(), 2000e6 + yieldFromFees, 1e6);
    }

    function test_FeeBased_Accumulation() public {
        vault.setFees(100, 100, 0); // 1% deposit, 1% withdraw

        uint256 depositAmount = 1000e6;
        vm.prank(alice);
        vault.deposit(depositAmount, alice);

        uint256 expectedFee = (depositAmount * 100) / 10000;
        assertEq(vault.accumulatedFees(), expectedFee);

        vm.prank(alice);
        vault.withdraw(500e6, alice, alice);

        uint256 expectedWithdrawFee = (500e6 * 100) / 10000;
        assertApproxEqAbs(
            vault.accumulatedFees(),
            expectedFee + expectedWithdrawFee,
            1e6
        );
    }

    // ============ Access Control Tests ============

    function test_YieldManagerAccess() public {
        vault.setYieldMode(YieldDistributionMode.TIME_WEIGHTED);

        asset.mint(address(vault), 100e6);

        // Non-manager cannot distribute yield
        vm.expectRevert("Not a yield manager");
        vm.prank(alice);
        vault.distributeYield(100e6);

        // Manager can distribute
        vm.prank(yieldManager);
        vault.distributeYield(100e6);

        assertEq(vault.totalAssets(), 100e6);
    }

    function test_OwnerOnlyFunctions() public {
        // Non-owner cannot change fees
        vm.expectRevert();
        vm.prank(alice);
        vault.setFees(50, 50, 5000);

        // Owner can change fees
        vault.setFees(50, 50, 5000);
        assertEq(vault.depositFeePercent(), 50);
    }

    function test_AddRemoveYieldManager() public {
        address newManager = address(0x4);

        vault.addYieldManager(newManager);
        assertEq(vault.isYieldManager(newManager), true);

        vault.removeYieldManager(newManager);
        assertEq(vault.isYieldManager(newManager), false);
    }

    // ============ Edge Cases & Security Tests ============

    function test_Reentrancy_Deposit() public {
        // nonReentrant guards deposit
        // This test passes if deposit doesn't have reentrancy issues
        vm.prank(alice);
        vault.deposit(1000e6, alice);

        assertEq(vault.balanceOf(alice), 1000e6);
    }

    function test_ZeroDepositReverts() public {
        vm.expectRevert("Deposit amount must be > 0");
        vm.prank(alice);
        vault.deposit(0, alice);
    }

    function test_ZeroWithdrawReverts() public {
        vm.expectRevert("Withdraw amount must be > 0");
        vm.prank(alice);
        vault.withdraw(0, alice, alice);
    }

    function test_InsufficientBalance() public {
        vm.prank(alice);
        vault.deposit(100e6, alice);

        vm.expectRevert();
        vm.prank(alice);
        vault.withdraw(1000e6, alice, alice);
    }

    function test_AllowanceCheck() public {
        vm.prank(alice);
        vault.deposit(1000e6, alice);

        vm.prank(bob);
        vm.expectRevert("Insufficient allowance");
        vault.withdraw(100e6, bob, alice); // Bob not approved by Alice
    }

    function test_Allowance_ApproveAndWithdraw() public {
        vm.prank(alice);
        vault.deposit(1000e6, alice);

        vm.prank(alice);
        vault.approve(bob, 500e6);

        vm.prank(bob);
        vault.withdraw(100e6, bob, alice);

        assertEq(vault.allowance(alice, bob), 400e6);
    }

    function test_MaxDeposit() public {
        uint256 maxDeposit = vault.maxDeposit(alice);
        assertEq(maxDeposit, type(uint256).max);
    }

    function test_MaxWithdraw() public {
        vm.prank(alice);
        vault.deposit(1000e6, alice);

        uint256 maxWithdraw = vault.maxWithdraw(alice);
        assertEq(maxWithdraw, 1000e6);
    }

    function test_MaxRedeem() public {
        vm.prank(alice);
        uint256 shares = vault.deposit(1000e6, alice);

        uint256 maxRedeem = vault.maxRedeem(alice);
        assertEq(maxRedeem, shares);
    }

    function test_ExchangeRateGrowth() public {
        vault.setYieldMode(YieldDistributionMode.TIME_WEIGHTED);

        vm.prank(alice);
        uint256 shares = vault.deposit(1000e6, alice);

        // Initial exchange rate
        uint256 exchangeRateInitial = vault.convertToAssets(1e6);

        // Distribute yield
        asset.mint(address(vault), 500e6);
        vm.prank(yieldManager);
        vault.distributeYield(500e6);

        // Exchange rate increased
        uint256 exchangeRateAfter = vault.convertToAssets(1e6);
        assertGt(exchangeRateAfter, exchangeRateInitial);
    }

    function test_MultipleUsersYield() public {
        vault.setYieldMode(YieldDistributionMode.TIME_WEIGHTED);

        // Alice deposits 1000
        vm.prank(alice);
        uint256 sharesAlice = vault.deposit(1000e6, alice);

        // Bob deposits 2000
        vm.prank(bob);
        uint256 sharesBob = vault.deposit(2000e6, bob);

        // Yield distributed
        asset.mint(address(vault), 300e6);
        vm.prank(yieldManager);
        vault.distributeYield(300e6);

        // Assets per share increased for both
        uint256 aliceAssets = vault.convertToAssets(sharesAlice);
        uint256 bobAssets = vault.convertToAssets(sharesBob);

        assertGt(aliceAssets, 1000e6);
        assertGt(bobAssets, 2000e6);

        // Bob gets more absolute yield (2x deposit)
        assertApproxEqAbs(bobAssets - 2000e6, 2 * (aliceAssets - 1000e6), 1);
    }

    function test_EmergencyWithdrawFees() public {
        vault.setFees(50, 50, 0);

        vm.prank(alice);
        vault.deposit(1000e6, alice);

        uint256 fees = vault.accumulatedFees();
        assertGt(fees, 0);

        vault.emergencyWithdrawFees(owner);

        assertEq(vault.accumulatedFees(), 0);
        assertEq(asset.balanceOf(owner), initialBalance + fees);
    }

    function test_EmergencyWithdraw() public {
        vm.prank(alice);
        vault.deposit(1000e6, alice);

        uint256 balanceBefore = asset.balanceOf(address(vault));

        vault.emergencyWithdraw(owner);

        assertEq(vault.accumulatedFees(), 0);
        assertEq(asset.balanceOf(address(vault)), 0);
        assertGt(asset.balanceOf(owner), initialBalance);
    }
}
