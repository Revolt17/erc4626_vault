# Development Guide

## Getting Started

### Prerequisites

- **Foundry**: `curl -L https://foundry.paradigm.xyz | bash && foundryup`
- **Node.js**: 16+ from [nodejs.org](https://nodejs.org)
- **Git**: For version control

### Setup

**Option A: Foundry**
```bash
forge install OpenZeppelin/openzeppelin-contracts@v5.0.0
forge build
forge test
```

**Option B: Hardhat**
```bash
npm install
npx hardhat compile
npm test
```

## Project Architecture

### Smart Contract (`src/ERC4626Vault.sol`)

The main vault contract implementing ERC-4626 with:
- Core deposit/withdraw/mint/redeem functions
- Three yield distribution modes
- Fee management system
- Access control (owner + yield managers)

### Storage Variables

```solidity
// Yield distribution mode
YieldDistributionMode public yieldMode;

// Time-weighted: tracks total assets
uint256 public totalAssets_;

// Pro-rata: user rewards
mapping(address => uint256) public claimableRewards;
uint256 public totalClaimableRewards;

// Fee-based: accumulated fees
uint256 public accumulatedFees;
uint256 public depositFeePercent;
uint256 public withdrawFeePercent;
uint256 public feeYieldRate;
```

## Adding Features

### Adding a New Yield Mode

1. **Add enum variant** (if not TIME_WEIGHTED, PRO_RATA_CLAIM, or FEE_BASED)
2. **Add distribution function**:
   ```solidity
   function _distributeYieldNewMode(uint256 yieldAmount) internal {
       // Implementation
   }
   ```
3. **Update `distributeYield()`** to handle the new mode
4. **Add tests** in both `test/ERC4626VaultTest.sol` and `test/ERC4626VaultTest.ts`

### Adding a New Function

1. **Write the function** in `src/ERC4626Vault.sol`
2. **Add tests**:
   - Foundry: `function test_NewFunction() public { ... }`
   - Hardhat: `it("should handle new function", async () => { ... })`
3. **Update documentation** in README.md if user-facing
4. **Run full test suite** to ensure no regressions

## Testing

### Test Organization

```
test/
├── ERC4626VaultTest.sol      # Foundry tests
└── ERC4626VaultTest.ts       # Hardhat tests
```

Each test file covers:
- Core ERC-4626 functions
- All three yield modes
- Fee management
- Access control
- Edge cases & security

### Running Tests

```bash
# Foundry - all tests
forge test

# Foundry - specific test
forge test --match-test "test_Deposit"

# Hardhat - all tests
npm test

# Hardhat - specific test file
npx hardhat test test/ERC4626VaultTest.ts

# Hardhat - specific test
npx hardhat test --grep "Deposit"
```

### Test Coverage

Aim for 100% line and branch coverage:

```bash
# Foundry
forge coverage

# Hardhat
npm run test:coverage
```

## Code Standards

### Solidity Style

- **Pragma**: `^0.8.20`
- **Naming**: camelCase for variables/functions, PascalCase for contracts
- **Comments**: NatSpec for public functions
- **Safety**: Always use SafeERC20, Check-Effects-Interactions pattern

Example:
```solidity
/// @notice Deposits assets and mints shares
/// @param assets Amount of underlying asset to deposit
/// @param receiver Address to receive vault shares
/// @return shares Amount of vault shares minted
function deposit(uint256 assets, address receiver) 
    public 
    nonReentrant 
    returns (uint256) {
    require(assets > 0, "Deposit amount must be > 0");
    // Implementation...
}
```

### TypeScript Style

- **Types**: Always type-annotate function parameters and returns
- **Errors**: Use descriptive error messages
- **Formatting**: Use Prettier (configured in package.json)

Example:
```typescript
it("should deposit assets and mint shares", async () => {
    const depositAmount = ethers.parseUnits("1000", 6);
    const sharesBefore = await vault.balanceOf(alice.address);
    
    await vault.connect(alice).deposit(depositAmount, alice.address);
    
    const sharesAfter = await vault.balanceOf(alice.address);
    expect(sharesAfter).to.be.gt(sharesBefore);
});
```

## Git Workflow

### Branch Naming

- `feature/description` - New features
- `fix/description` - Bug fixes
- `docs/description` - Documentation
- `test/description` - Test additions

### Commit Messages

Follow conventional commits:
```
feat: Add time-weighted yield distribution
fix: Handle zero-amount deposit edge case
test: Add coverage for fee deduction
docs: Update README with yield mode examples
```

### Pull Request Process

1. Create feature branch from `develop`
2. Make changes and write tests
3. Ensure all tests pass: `forge test && npm test`
4. Ensure coverage is maintained: `npm run test:coverage`
5. Push to GitHub and create PR
6. CI/CD workflow runs automatically
7. Request review from team members
8. Merge to `develop` after approval
9. Merge `develop` to `main` for releases

## Performance Optimization

### Gas Optimization

Check gas usage:
```bash
# Foundry
forge test --gas-report

# Hardhat
npm run test:gas
```

Focus on expensive operations:
- Storage writes (SSTORE)
- External calls (CALL, STATICCALL)
- Complex math operations

### Tips

- Use `unchecked` for safe arithmetic
- Minimize storage reads/writes
- Cache storage values in memory
- Use efficient data types

## Security Checklist

- ✅ All external calls wrapped in SafeERC20
- ✅ Reentrancy guards on state-changing functions
- ✅ Input validation (non-zero amounts, valid addresses)
- ✅ Proper access control (onlyOwner, onlyYieldManager)
- ✅ Safe math (Math.mulDiv from OpenZeppelin)
- ✅ No delegatecall or selfdestruct
- ✅ Event emission for state changes
- ✅ Emergency withdrawal functions

## Debugging Tips

### Foundry Debugging

```bash
# Verbose output
forge test -vv

# Full trace (step-by-step)
forge test -vvv --match-test "test_name"

# Debug in debugger
forge test --debug test/ERC4626VaultTest.sol::ERC4626VaultTest::test_name
```

### Hardhat Debugging

```bash
# Verbose output
npx hardhat test --verbose

# Add console.log in test
console.log("Value:", value.toString());

# Node debugger
node --inspect-brk $(npm bin)/hardhat test
```

## Documentation

### Code Comments

Use NatSpec format for public functions:
```solidity
/// @notice Brief description
/// @dev Implementation details
/// @param paramName Parameter description
/// @return returnName Return value description
function myFunction(uint256 paramName) public returns (uint256) {
    // Implementation
}
```

### Updating Docs

- Update README.md for user-facing changes
- Update TESTING_GUIDE.md for test changes
- Add comments for complex logic
- Keep DEVELOPMENT.md (this file) current

## Common Tasks

### Bump Solidity Version

1. Update in `foundry.toml`: `solc_version = "0.8.21"`
2. Update in `hardhat.config.ts`: `version: "0.8.21"`
3. Test thoroughly: `forge test && npm test`

### Add OpenZeppelin Contract

```bash
# Foundry
forge install OpenZeppelin/openzeppelin-contracts@v5.0.1

# Hardhat (already in package.json)
npm install @openzeppelin/contracts@5.0.1
```

### Deploy to Testnet

```bash
# Create deployment script
cat > scripts/deploy.ts << 'EOF'
import { ethers } from "hardhat";

async function main() {
  const Vault = await ethers.getContractFactory("ERC4626VaultWithFlexibleYield");
  const vault = await Vault.deploy(assetAddress, "Vault", "V", 6);
  await vault.deployed();
  console.log("Vault deployed to:", vault.address);
}

main().catch(console.error);
EOF

# Deploy
npx hardhat run scripts/deploy.ts --network sepolia
```

## Resources

- [ERC-4626 Spec](https://eips.ethereum.org/EIPS/eip-4626)
- [Foundry Book](https://book.getfoundry.sh/)
- [Hardhat Docs](https://hardhat.org/)
- [OpenZeppelin Docs](https://docs.openzeppelin.com/)
- [Solidity Docs](https://docs.soliditylang.org/)

## Support

For questions:
1. Check existing issues
2. Review test examples
3. Ask in discussions
4. Create an issue with detailed info

---

Happy developing! 🚀
