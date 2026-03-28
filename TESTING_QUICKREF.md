# Testing Quick Reference

## Side-by-Side Command Comparison

| Task | Foundry | Hardhat |
|------|---------|---------|
| **Run all tests** | `forge test` | `npm test` |
| **Run with output** | `forge test -vv` | `npm test` |
| **Run specific test** | `forge test --match-test "test_Deposit"` | `npx hardhat test --grep "Deposit"` |
| **Gas report** | `forge test --gas-report` | `npm run test:gas` |
| **Code coverage** | `forge coverage` | `npm run test:coverage` |
| **Watch mode** | N/A | `npm run test:watch` |
| **Compile** | `forge build` | `npx hardhat compile` |
| **Clean build** | `forge clean` | `npx hardhat clean` |
| **Trace execution** | `forge test -vvv` | N/A |
| **Deploy (dry)** | `forge create src/X.sol` | `npx hardhat run scripts/X.ts` |

---

## Foundry Quick Commands

```bash
# Basic testing
forge test                           # Run all tests
forge test -v                        # Verbose
forge test -vv                       # Very verbose
forge test -vvv                      # Very very verbose (trace)

# Filtering
forge test --match-test "Deposit"    # Run tests matching "Deposit"
forge test --match-contract "Token"  # Run tests in matching contract
forge test --skip-test "Emergency"   # Skip tests matching pattern

# Performance
forge test --gas-report              # Show gas usage
forge test --gas-report | head -50   # Show top consumers
forge test --isolate                 # Run each test in isolation

# Debugging
forge test -vvv --match-test "test_Deposit_Basic"  # Full trace
forge test --debug test/ERC4626VaultTest.sol::ERC4626VaultTest::test_Deposit_Basic  # Debug mode

# Building
forge build                          # Compile all contracts
forge build --force                  # Force recompile
forge clean                          # Remove build artifacts
```

---

## Hardhat Quick Commands

```bash
# Basic testing
npm test                             # Run all tests
npx hardhat test                     # Same as npm test
npx hardhat test --verbose           # Verbose output

# Filtering
npx hardhat test --grep "Deposit"    # Run tests matching "Deposit"
npx hardhat test test/ERC4626VaultTest.ts  # Run specific file

# Performance & Reports
npm run test:gas                     # Gas report with USD estimates
npm run test:coverage                # Code coverage analysis
npm run test:watch                   # Watch and auto-rerun

# Building
npx hardhat compile                  # Compile contracts
npx hardhat clean                    # Remove build artifacts
npx hardhat help                     # List all tasks

# Type Generation (TypeScript)
npx hardhat typechain                # Generate types from ABIs
```

---

## Test Structure Examples

### Foundry Test (Solidity)

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {ERC4626VaultWithFlexibleYield} from "../src/ERC4626Vault.sol";

contract ERC4626VaultTest is Test {
    ERC4626VaultWithFlexibleYield vault;
    address alice = address(0x1);

    function setUp() public {
        // Setup runs before each test
        vault = new ERC4626VaultWithFlexibleYield(asset, "Vault", "V", 6);
    }

    function test_DepositBasic() public {
        // Test function name must start with "test_"
        vault.deposit(1000e6, alice);
        assertEq(vault.balanceOf(alice), 1000e6);
    }

    function test_DepositReverts() public {
        // Expect revert
        vm.expectRevert("Deposit amount must be > 0");
        vault.deposit(0, alice);
    }

    function test_DepositAsOtherUser() public {
        // Use prank to simulate different caller
        vm.prank(alice);
        vault.deposit(1000e6, alice);
    }
}
```

### Hardhat Test (TypeScript)

```typescript
import { expect } from "chai";
import { ethers } from "hardhat";

describe("ERC4626VaultWithFlexibleYield", () => {
  let vault: ERC4626VaultWithFlexibleYield;
  let alice: SignerWithAddress;

  beforeEach(async () => {
    // beforeEach runs before each test
    [alice] = await ethers.getSigners();
    
    const VaultFactory = await ethers.getContractFactory("ERC4626VaultWithFlexibleYield");
    vault = await VaultFactory.deploy(asset, "Vault", "V", 6);
  });

  it("should deposit basic amount", async () => {
    // Test starts with "it"
    await vault.connect(alice).deposit(ethers.parseUnits("1000", 6), alice.address);
    expect(await vault.balanceOf(alice.address)).to.equal(ethers.parseUnits("1000", 6));
  });

  it("should revert on zero deposit", async () => {
    // Expect revert
    await expect(
      vault.connect(alice).deposit(0, alice.address)
    ).to.be.revertedWith("Deposit amount must be > 0");
  });
});
```

---

## Common Patterns

### Foundry Patterns

```solidity
// Setup mock assets
asset = new ERC20Mock();
asset.mint(alice, 1000e6);

// Approve spending
vm.prank(alice);
asset.approve(address(vault), type(uint256).max);

// Simulate calls as different user
vm.prank(alice);
vault.deposit(100e6, alice);

// Check storage changes
assertEq(vault.balanceOf(alice), 100e6);

// Expect specific error
vm.expectRevert("Error message");
vault.deposit(0, alice);

// Emit events
vm.expectEmit(true, true, false, true);
emit Transfer(address(0), alice, 100e6);
vault.deposit(100e6, alice);

// Skip tests temporarily
function test_TBD() public {
    // This test will be skipped
}
```

### Hardhat Patterns

```typescript
// Setup mock assets
const AssetFactory = await ethers.getContractFactory("ERC20Mock");
const asset = await AssetFactory.deploy();
await asset.mint(alice.address, ethers.parseUnits("1000", 6));

// Approve spending
await asset.connect(alice).approve(
  await vault.getAddress(),
  ethers.MaxUint256
);

// Call as different user
await vault.connect(alice).deposit(
  ethers.parseUnits("100", 6),
  alice.address
);

// Check storage changes
expect(await vault.balanceOf(alice.address))
  .to.equal(ethers.parseUnits("100", 6));

// Expect specific error
await expect(
  vault.connect(alice).deposit(0, alice.address)
).to.be.revertedWith("Deposit amount must be > 0");

// Check events
await expect(tx).to.emit(vault, "Transfer");

// Static call (read-only)
const result = await vault.deposit.staticCall(
  ethers.parseUnits("100", 6),
  alice.address
);

// Skip test (use .skip)
it.skip("should test something", async () => {
  // This test will be skipped
});
```

---

## Debugging Tips

### Foundry Debugging

```bash
# See state at each step
forge test -vvv --match-test "test_Deposit_WithFee"

# Save trace for analysis
forge test --match-test "test_Deposit_WithFee" > trace.txt

# Check specific variable
forge test -vv --match-test "test_Deposit_WithFee" --verbosity 2

# Debug storage layout
forge inspect src/ERC4626Vault.sol:ERC4626VaultWithFlexibleYield storage
```

### Hardhat Debugging

```bash
# Detailed error output
npx hardhat test --verbose

# Print variables in test
console.log("Balance:", balance.toString());

// In contract
import "@openzeppelin/contracts/utils/console.sol";
console.log("State:", state);

# Use node debugger
node --inspect-brk ./node_modules/.bin/hardhat test

# Check revert reason
try {
  await vault.deposit(0, alice.address);
} catch (e) {
  console.log("Error:", e.message);
}
```

---

## Performance Tips

### Foundry
- **Fastest setup** - Pure Solidity tests
- **No compilation** - Direct bytecode generation
- **Parallel testing** - Runs tests in parallel by default
- **Gas profiling** - Built-in gas reporting

### Hardhat
- **Familiar JS/TS** - Easier for web2 developers
- **More flexible mocking** - Complex setup scenarios
- **Type safety** - TypeScript support
- **Integrated tooling** - Plugins for everything

---

## When to Use Each

### Use Foundry If:
- ✅ You want fastest test execution
- ✅ You're comfortable with Solidity
- ✅ You need advanced gas profiling
- ✅ You're testing low-level contract behavior

### Use Hardhat If:
- ✅ You prefer JavaScript/TypeScript
- ✅ Your team knows ethers.js
- ✅ You need complex mock scenarios
- ✅ You want type-safe tests

### Pro Tip:
Use **both** - Foundry for unit tests, Hardhat for integration tests!
