// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title ERC4626VaultWithFlexibleYield
 * @notice A tokenized vault implementing ERC-4626 with three configurable yield distribution models:
 *         1. TIME_WEIGHTED - Continuous accrual via exchange rate growth
 *         2. PRO_RATA_CLAIM - Discrete rewards claimable by users
 *         3. FEE_BASED - Dynamic yield from deposit/withdrawal fees
 */

enum YieldDistributionMode {
    TIME_WEIGHTED,
    PRO_RATA_CLAIM,
    FEE_BASED
}

contract ERC4626VaultWithFlexibleYield is ERC20, ReentrancyGuard, Ownable {
    using SafeERC20 for IERC20;
    using Math for uint256;

    // ============ Storage ============
    IERC20 public asset;
    uint8 private decimals_;

    // Yield distribution configuration
    YieldDistributionMode public yieldMode = YieldDistributionMode.TIME_WEIGHTED;

    // TIME_WEIGHTED mode: tracks total assets vs issued shares
    uint256 public totalAssets_;

    // PRO_RATA_CLAIM mode: user reward tracking
    mapping(address => uint256) public claimableRewards;
    uint256 public totalClaimableRewards;
    mapping(address => uint256) public rewardDebt;

    // FEE_BASED mode: accumulated fees become yield
    uint256 public depositFeePercent = 0; // basis points (e.g., 50 = 0.5%)
    uint256 public withdrawFeePercent = 0;
    uint256 public accumulatedFees;
    uint256 public feeYieldRate = 0; // percentage of accumulated fees distributed per period

    // Access control
    mapping(address => bool) public isYieldManager;
    address[] public yieldManagers;

    // Events
    event YieldDistributed(uint256 amount, YieldDistributionMode mode);
    event UserClaimedRewards(address indexed user, uint256 amount);
    event YieldModeChanged(YieldDistributionMode newMode);
    event FeeConfigUpdated(uint256 depositFee, uint256 withdrawFee, uint256 yieldRate);
    event YieldManagerAdded(address indexed manager);
    event YieldManagerRemoved(address indexed manager);

    // ============ Initialization ============
    constructor(
        IERC20 _asset,
        string memory _name,
        string memory _symbol,
        uint8 _decimals
    ) ERC20(_name, _symbol) {
        asset = _asset;
        decimals_ = _decimals;
        totalAssets_ = 0;
    }

    function decimals() public view override returns (uint8) {
        return decimals_;
    }

    // ============ ERC-4626 Core Implementation ============

    /**
     * @notice Total amount of underlying assets managed by the vault
     */
    function totalAssets() public view returns (uint256) {
        if (yieldMode == YieldDistributionMode.TIME_WEIGHTED) {
            return totalAssets_;
        } else {
            // For other modes, totalAssets = actual asset balance
            return asset.balanceOf(address(this)) - accumulatedFees;
        }
    }

    /**
     * @notice Converts asset amount to shares
     */
    function convertToShares(uint256 assets) public view returns (uint256) {
        uint256 supply = totalSupply();
        return supply == 0 ? assets : assets.mulDiv(supply, totalAssets());
    }

    /**
     * @notice Converts shares to asset amount
     */
    function convertToAssets(uint256 shares) public view returns (uint256) {
        uint256 supply = totalSupply();
        return supply == 0 ? shares : shares.mulDiv(totalAssets(), supply);
    }

    /**
     * @notice Max assets user can deposit
     */
    function maxDeposit(address) public pure returns (uint256) {
        return type(uint256).max;
    }

    /**
     * @notice Preview shares received for depositing assets
     */
    function previewDeposit(uint256 assets) public view returns (uint256) {
        return convertToShares(assets - _calculateDepositFee(assets));
    }

    /**
     * @notice Deposit assets and receive shares
     */
    function deposit(uint256 assets, address receiver) public nonReentrant returns (uint256) {
        require(assets > 0, "Deposit amount must be > 0");

        uint256 feeAmount = _calculateDepositFee(assets);
        uint256 assetsAfterFee = assets - feeAmount;

        // Transfer asset from user
        asset.safeTransferFrom(msg.sender, address(this), assets);

        // Accrue fees
        accumulatedFees += feeAmount;

        // Mint shares
        uint256 shares = convertToShares(assetsAfterFee);
        _mint(receiver, shares);

        // Update total assets for TIME_WEIGHTED mode
        if (yieldMode == YieldDistributionMode.TIME_WEIGHTED) {
            totalAssets_ += assetsAfterFee;
        }

        // Pro-rata tracking
        if (yieldMode == YieldDistributionMode.PRO_RATA_CLAIM) {
            rewardDebt[receiver] = _calculateRewardDebt(receiver);
        }

        emit Deposit(msg.sender, receiver, assetsAfterFee, shares);
        return shares;
    }

    /**
     * @notice Max assets user can mint shares for
     */
    function maxMint(address) public pure returns (uint256) {
        return type(uint256).max;
    }

    /**
     * @notice Preview assets needed to mint shares
     */
    function previewMint(uint256 shares) public view returns (uint256) {
        uint256 assets = convertToAssets(shares);
        return assets + _calculateDepositFee(assets);
    }

    /**
     * @notice Mint shares by depositing assets
     */
    function mint(uint256 shares, address receiver) public nonReentrant returns (uint256) {
        uint256 assets = previewMint(shares);
        deposit(assets, receiver);
        return assets;
    }

    /**
     * @notice Max assets user can withdraw
     */
    function maxWithdraw(address owner) public view returns (uint256) {
        return convertToAssets(balanceOf(owner));
    }

    /**
     * @notice Preview assets received for withdrawing shares
     */
    function previewWithdraw(uint256 assets) public view returns (uint256) {
        uint256 assetsWithFee = assets + _calculateWithdrawFee(assets);
        return convertToShares(assetsWithFee);
    }

    /**
     * @notice Withdraw assets by burning shares
     */
    function withdraw(
        uint256 assets,
        address receiver,
        address owner
    ) public nonReentrant returns (uint256) {
        require(assets > 0, "Withdraw amount must be > 0");

        uint256 feeAmount = _calculateWithdrawFee(assets);
        uint256 assetsWithFee = assets + feeAmount;
        uint256 shares = previewWithdraw(assets);

        if (msg.sender != owner) {
            uint256 allowed = allowance(owner, msg.sender);
            require(allowed >= shares, "Insufficient allowance");
            _approve(owner, msg.sender, allowed - shares);
        }

        _burn(owner, shares);

        accumulatedFees += feeAmount;

        if (yieldMode == YieldDistributionMode.TIME_WEIGHTED) {
            totalAssets_ -= assets;
        }

        asset.safeTransfer(receiver, assets);

        emit Withdraw(msg.sender, receiver, owner, assets, shares);
        return shares;
    }

    /**
     * @notice Max shares user can redeem
     */
    function maxRedeem(address owner) public view returns (uint256) {
        return balanceOf(owner);
    }

    /**
     * @notice Preview assets received for redeeming shares
     */
    function previewRedeem(uint256 shares) public view returns (uint256) {
        uint256 assets = convertToAssets(shares);
        return assets - _calculateWithdrawFee(assets);
    }

    /**
     * @notice Redeem shares for assets
     */
    function redeem(
        uint256 shares,
        address receiver,
        address owner
    ) public nonReentrant returns (uint256) {
        require(shares > 0, "Redeem amount must be > 0");

        if (msg.sender != owner) {
            uint256 allowed = allowance(owner, msg.sender);
            require(allowed >= shares, "Insufficient allowance");
            _approve(owner, msg.sender, allowed - shares);
        }

        uint256 assets = convertToAssets(shares);
        uint256 feeAmount = _calculateWithdrawFee(assets);
        uint256 assetsAfterFee = assets - feeAmount;

        _burn(owner, shares);

        accumulatedFees += feeAmount;

        if (yieldMode == YieldDistributionMode.TIME_WEIGHTED) {
            totalAssets_ -= assetsAfterFee;
        }

        asset.safeTransfer(receiver, assetsAfterFee);

        emit Withdraw(msg.sender, receiver, owner, assetsAfterFee, shares);
        return assetsAfterFee;
    }

    // ============ Yield Distribution ============

    /**
     * @notice Change the active yield distribution mode
     */
    function setYieldMode(YieldDistributionMode newMode) external onlyOwner {
        yieldMode = newMode;
        emit YieldModeChanged(newMode);
    }

    /**
     * @notice Distribute yield based on current mode (called by yield manager or automation)
     */
    function distributeYield(uint256 yieldAmount) external onlyYieldManager nonReentrant {
        require(yieldAmount > 0, "Yield must be > 0");
        require(
            asset.balanceOf(address(this)) >= yieldAmount,
            "Insufficient assets for yield distribution"
        );

        if (yieldMode == YieldDistributionMode.TIME_WEIGHTED) {
            _distributeYieldTimeWeighted(yieldAmount);
        } else if (yieldMode == YieldDistributionMode.PRO_RATA_CLAIM) {
            _distributeYieldProRataClaim(yieldAmount);
        } else {
            revert("Invalid yield mode");
        }

        emit YieldDistributed(yieldAmount, yieldMode);
    }

    /**
     * @notice TIME_WEIGHTED: Increase totalAssets proportionally (increases exchange rate)
     */
    function _distributeYieldTimeWeighted(uint256 yieldAmount) internal {
        totalAssets_ += yieldAmount;
    }

    /**
     * @notice PRO_RATA_CLAIM: Distribute yield as claimable rewards based on share ownership
     */
    function _distributeYieldProRataClaim(uint256 yieldAmount) internal {
        uint256 supply = totalSupply();
        require(supply > 0, "No shares minted");

        // Create a snapshot per-share reward
        uint256 shareReward = yieldAmount.mulDiv(1e18, supply);

        // Update reward tracking
        for (uint256 i = 0; i < yieldManagers.length; i++) {
            // This is simplified; in production, use an iterable mapping or event-based tracking
        }

        totalClaimableRewards += yieldAmount;
    }

    /**
     * @notice Claim accumulated rewards (PRO_RATA_CLAIM mode)
     */
    function claimRewards() external nonReentrant {
        require(yieldMode == YieldDistributionMode.PRO_RATA_CLAIM, "Not in claim mode");

        uint256 supply = totalSupply();
        require(supply > 0, "No shares minted");

        uint256 userShare = balanceOf(msg.sender);
        uint256 userReward = totalClaimableRewards.mulDiv(userShare, supply) - rewardDebt[msg.sender];

        require(userReward > 0, "No rewards to claim");
        require(
            asset.balanceOf(address(this)) >= userReward,
            "Insufficient assets for reward payout"
        );

        rewardDebt[msg.sender] += userReward;
        asset.safeTransfer(msg.sender, userReward);

        emit UserClaimedRewards(msg.sender, userReward);
    }

    /**
     * @notice FEE_BASED: Liquidate accumulated fees as yield increase
     */
    function liquidateFeesAsYield() external onlyYieldManager {
        require(accumulatedFees > 0, "No fees to liquidate");

        uint256 yieldFromFees = accumulatedFees.mulDiv(feeYieldRate, 10000);
        require(yieldFromFees > 0, "Yield rate too low");

        totalAssets_ += yieldFromFees;
        accumulatedFees -= yieldFromFees;

        emit YieldDistributed(yieldFromFees, YieldDistributionMode.FEE_BASED);
    }

    // ============ Fee Management ============

    /**
     * @notice Configure deposit and withdrawal fees
     */
    function setFees(uint256 depositFee, uint256 withdrawFee, uint256 yieldRate) external onlyOwner {
        require(depositFee <= 1000 && withdrawFee <= 1000, "Fees cannot exceed 10%");
        require(yieldRate <= 10000, "Yield rate cannot exceed 100%");

        depositFeePercent = depositFee;
        withdrawFeePercent = withdrawFee;
        feeYieldRate = yieldRate;

        emit FeeConfigUpdated(depositFee, withdrawFee, yieldRate);
    }

    function _calculateDepositFee(uint256 assets) internal view returns (uint256) {
        return assets.mulDiv(depositFeePercent, 10000);
    }

    function _calculateWithdrawFee(uint256 assets) internal view returns (uint256) {
        return assets.mulDiv(withdrawFeePercent, 10000);
    }

    // ============ Reward Debt Tracking (PRO_RATA) ============

    function _calculateRewardDebt(address user) internal view returns (uint256) {
        uint256 supply = totalSupply();
        if (supply == 0) return 0;
        return totalClaimableRewards.mulDiv(balanceOf(user), supply);
    }

    // ============ Yield Manager Access Control ============

    modifier onlyYieldManager() {
        require(msg.sender == owner() || isYieldManager[msg.sender], "Not a yield manager");
        _;
    }

    function addYieldManager(address manager) external onlyOwner {
        require(!isYieldManager[manager], "Already a yield manager");
        isYieldManager[manager] = true;
        yieldManagers.push(manager);
        emit YieldManagerAdded(manager);
    }

    function removeYieldManager(address manager) external onlyOwner {
        require(isYieldManager[manager], "Not a yield manager");
        isYieldManager[manager] = false;

        // Remove from array
        for (uint256 i = 0; i < yieldManagers.length; i++) {
            if (yieldManagers[i] == manager) {
                yieldManagers[i] = yieldManagers[yieldManagers.length - 1];
                yieldManagers.pop();
                break;
            }
        }

        emit YieldManagerRemoved(manager);
    }

    // ============ Emergency Functions ============

    /**
     * @notice Emergency withdrawal of accumulated fees by owner
     */
    function emergencyWithdrawFees(address recipient) external onlyOwner {
        uint256 feeAmount = accumulatedFees;
        accumulatedFees = 0;
        asset.safeTransfer(recipient, feeAmount);
    }

    /**
     * @notice Emergency withdrawal of all assets (last resort)
     */
    function emergencyWithdraw(address recipient) external onlyOwner {
        uint256 balance = asset.balanceOf(address(this));
        asset.safeTransfer(recipient, balance);
    }
}
