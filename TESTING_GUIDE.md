# ERC-4626 Vault Testing Guide

## Quick Start (Choose One)

### Option 1: Foundry (Solidity Native - Fastest)

```bash
# 1. Install Foundry (if not already installed)
curl -L https://foundry.paradigm.xyz | bash
foundryup

# 2. Clone dependencies
forge install OpenZeppelin/openzeppelin-contracts

# 3. Run tests
forge test

# 4. Run with verbose output
forge test -vv

# 5. Run specific test
forge test --match-test "test_Deposit_Basic"

# 6. Gas profiling
forge test --gas-report
```

### Option 2: Hardhat (JavaScript/TypeScript)

```bash
# 1. Install dependencies
npm install

# 2. Compile contracts
npx hardhat compile

# 3. Run tests
npm test

# 4. Run specific test
npx hardhat test test/ERC4626VaultTest.ts --grep "Deposit"

# 5. Test coverage
npm run test:coverage

# 6. Gas report
npm run test:gas

# 7. Watch mode (auto-rerun on file changes)
npm run test:watch
```

---

## Test Suite Breakdown

### Both suites test these core areas:

#### 1. **Core ERC-4626 Functions** (~15 tests each)
- `deposit()` - basic flow, fee deduction, zero-amount revert
- `withdraw()` - basic flow, fee deduction, insufficient balance
- `mint()` & `redeem()` - share creation and redemption
- Preview functions (`previewDeposit`, `previewWithdraw`)
- Conversion functions (`convertToShares`, `convertToAssets`)
- Max functions (`maxDeposit`, `maxWithdraw`, `maxRedeem`)

#### 2. **Time-Weighted Yield Mode** (~4 tests each)
- Exchange rate growth on yield distribution
- Multiple users benefit proportionally
- Compound yield on sequential distributions
- Integration with deposit/withdrawal

#### 3. **Pro-Rata Claim Yield Mode** (~4 tests each)
- Yield accumulation in claimable pool
- Pro-rata distribution based on share ownership
- Reward debt tracking (no double-claiming)
- Claims work correctly

#### 4. **Fee-Based Yield Mode** (~3 tests each)
- Fee accumulation from deposits/withdrawals
- Fee liquidation as vault yield
- Correct yield rate application

#### 5. **Access Control** (~4 tests each)
- Only managers can distribute yield
- Only owner can configure fees
- Add/remove yield managers
- Non-owners cannot execute restricted functions

#### 6. **Allowance & Approvals** (~3 tests each)
- ERC-20 approve/transferFrom flow
- Withdrawal with 3rd-party approval
- Insufficient allowance reverts

#### 7. **Edge Cases & Security** (~8 tests each)
- Zero-amount reverts
- Insufficient balance checks
- Reentrancy guards
- Emergency withdraw functions
- Multi-user complex scenarios
- Mode switching

**Total: 60+ tests per framework**

---

## Setup Instructions

### Foundry Setup

**Directory Structure:**
```
project/
├── src/
│   └── ERC4626Vault.sol
├── test/
│   └── ERC4626VaultTest.sol
├── lib/
│   └── openzeppelin-contracts/
├── foundry.toml
└── .gitignore
```

**Create `.gitignore`:**
```
out/
cache/
.DS_Store
```

**Install OpenZeppelin:**
```bash
forge install OpenZeppelin/openzeppelin-contracts@v5.0.0
```

### Hardhat Setup

**Directory Structure:**
```
project/
├── contracts/
│   └── ERC4626Vault.sol
├── test/
│   └── ERC4626VaultTest.ts
├── artifacts/
├── typechain-types/
├── hardhat.config.ts
├── package.json
└── tsconfig.json
```

**Create `tsconfig.json`:**
```json
{
  "compilerOptions": {
    "target": "ES2020",
    "module": "commonjs",
    "lib": ["ES2020"],
    "outDir": "./dist",
    "rootDir": "./",
    "strict": true,
    "esModuleInterop": true,
    "skipLibCheck": true,
    "forceConsistentCasingInFileNames": true,
    "resolveJsonModule": true,
    "declaration": true,
    "declarationMap": true,
    "sourceMap": true,
    "baseUrl": ".",
    "paths": {
      "hardhat/": ["node_modules/hardhat/"],
      "@nomicfoundation/hardhat-toolbox": ["node_modules/@nomicfoundation/hardhat-toolbox"]
    }
  },
  "include": ["hardhat.config.ts", "test/**/*.ts", "scripts/**/*.ts"],
  "exclude": ["node_modules"]
}
```

---

## Running Specific Tests

### Foundry

```bash
# Run all tests in Deposit section
forge test --match-contract "ERC4626VaultTest" --match-test "Deposit"

# Run with trace output (step-by-step execution)
forge test -vvv --match-test "test_Deposit_Basic"

# Run gas report for specific test
forge test --gas-report --match-test "test_TimeWeighted"

# Deploy locally and test (dry run)
forge test --fork-url http://localhost:8545
```

### Hardhat

```bash
# Run all deposit tests
npx hardhat test --grep "Deposit"

# Run all tests in specific file
npx hardhat test test/ERC4626VaultTest.ts

# Run with detailed output
npx hardhat test --verbose

# Generate coverage report
npx hardhat coverage --solcoverjs .solcover.js
```

---

## Test Execution Flow

### Deposit Test Example (Foundry)

```solidity
function test_Deposit_WithFee() public {
    // Setup: Configure 0.5% deposit fee
    vault.setFees(50, 50, 0);

    uint256 depositAmount = 1000e6;
    uint256 expectedFee = (depositAmount * 50) / 10000;
    uint256 expectedAssets = depositAmount - expectedFee;

    // Execute: Alice deposits 1000 USDC
    vm.prank(alice);
    uint256 shares = vault.deposit(depositAmount, alice);

    // Assert:
    assertEq(vault.totalAssets(), expectedAssets);  // 995 USDC
    assertEq(vault.accumulatedFees(), expectedFee); // 5 USDC
    assertEq(asset.balanceOf(address(vault)), depositAmount);
}
```

### Yield Distribution Test Example (Hardhat)

```typescript
it("should distribute yield and increase exchange rate", async () => {
  // Setup
  await vault.setYieldMode(YieldDistributionMode.TIME_WEIGHTED);
  const depositAmount = ethers.parseUnits("1000", 6);
  await vault.connect(alice).deposit(depositAmount, alice.address);

  // Record exchange rate before yield
  const exchangeRateBefore = await vault.convertToAssets(
    ethers.parseUnits("1", 6)
  );

  // Execute: Distribute 100 USDC yield
  const yieldAmount = ethers.parseUnits("100", 6);
  await asset.mint(await vault.getAddress(), yieldAmount);
  await vault.connect(yieldManager).distributeYield(yieldAmount);

  // Assert: Exchange rate increased
  const exchangeRateAfter = await vault.convertToAssets(
    ethers.parseUnits("1", 6)
  );
  expect(exchangeRateAfter).to.be.gt(exchangeRateBefore);
  expect(await vault.totalAssets()).to.equal(depositAmount + yieldAmount);
});
```

---

## Debugging Failed Tests

### Foundry Debugging

```bash
# Step-by-step trace with -vvv flag
forge test -vvv --match-test "test_Deposit_WithFee"

# See exact revert reason
forge test -vv --match-test "test_Deposit_WithFee"

# Debug in detail with traces
forge test --debug test/ERC4626VaultTest.sol::ERC4626VaultTest::test_Deposit_WithFee
```

### Hardhat Debugging

```bash
# See detailed failure info
npx hardhat test --verbose

# Debug with Node.js inspector
node --inspect-brk $(npm bin)/hardhat test

# Print gas usage per test
REPORT_GAS=true npx hardhat test
```

---

## Common Issues & Solutions

### Issue 1: "Insufficient allowance"
**Solution:** Mock tokens need approval before deposit
```solidity
// Foundry
asset.approve(address(vault), type(uint256).max);

// Hardhat
await asset.approve(await vault.getAddress(), ethers.MaxUint256);
```

### Issue 2: "Not a yield manager"
**Solution:** Add the test address as yield manager
```solidity
// Foundry
vault.addYieldManager(yieldManager);

// Hardhat
await vault.addYieldManager(yieldManager.address);
```

### Issue 3: Precision loss in conversions
**Solution:** Use `closeTo` for approximate comparisons
```typescript
// Hardhat - allow 1 USDC rounding error
expect(result).to.be.closeTo(expected, ethers.parseUnits("1", 6));
```

### Issue 4: "nonReentrant" errors in tests
**Solution:** Ensure you're testing in proper context
```solidity
// Foundry - use prank to simulate user call
vm.prank(alice);
vault.deposit(amount, alice);
```

---

## Performance Tips

### Foundry
- Use `--no-match` to skip slow tests during development
- Run gas reports only when needed: `forge test --match-test "specific"` then `--gas-report`
- Use forks for integration tests: add `fork_url` to `foundry.toml`

### Hardhat
- Use `test:watch` during development
- Disable gas reporting during fast iteration
- Run coverage separately (it's slower)

---

## Integration with CI/CD

### GitHub Actions Example

```yaml
name: Tests
on: [push, pull_request]

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v3
      - uses: foundry-rs/foundry-toolchain@v1
      - run: forge test --gas-report
      
      - uses: actions/setup-node@v3
        with:
          node-version: '18'
      - run: npm install && npm test
```

---

## Test Coverage Target

Aim for 100% line coverage:

```bash
# Foundry (via forge-coverage)
forge coverage

# Hardhat
npm run test:coverage
```

Current test suite covers:
- ✅ All public functions
- ✅ All three yield modes
- ✅ All fee configurations
- ✅ Access control flows
- ✅ Edge cases & reverts
- ✅ Multi-user interactions

---

## Next Steps After Testing

1. **Deploy to testnet** - Use Foundry or Hardhat scripts
2. **Audit** - Run static analyzers (Slither, Mythril)
3. **Integration testing** - Test with real protocols (Aave, Compound)
4. **Mainnet deployment** - Use verified contracts

---

For questions or issues, refer to:
- [Foundry Book](https://book.getfoundry.sh/)
- [Hardhat Docs](https://hardhat.org/)
- [OpenZeppelin Docs](https://docs.openzeppelin.com/)
