#!/usr/bin/env bash

# ERC-4626 Vault - Quick Start Setup
# Run this script to set up the project for development

set -e

echo "=========================================="
echo "ERC-4626 Vault - Quick Start"
echo "=========================================="
echo ""

# Detect which system to set up
if command -v forge &> /dev/null; then
    echo "✓ Foundry detected"
    FOUNDRY=true
fi

if command -v node &> /dev/null; then
    echo "✓ Node.js detected: $(node --version)"
    NODE=true
fi

echo ""

if [ "$FOUNDRY" = true ]; then
    echo "Setting up Foundry..."
    echo "  Installing dependencies..."
    forge install --no-commit 2>/dev/null || true
    
    echo "  Building contracts..."
    forge build
    
    echo "  Running tests..."
    forge test
    
    echo ""
    echo "✅ Foundry setup complete!"
    echo ""
    echo "Next: Run 'forge test' or 'forge test --gas-report'"
fi

if [ "$NODE" = true ]; then
    echo ""
    echo "Setting up Hardhat..."
    echo "  Installing dependencies..."
    npm install
    
    echo "  Compiling contracts..."
    npx hardhat compile
    
    echo "  Running tests..."
    npm test
    
    echo ""
    echo "✅ Hardhat setup complete!"
    echo ""
    echo "Next: Run 'npm test' or 'npm run test:gas'"
fi

if [ "$FOUNDRY" != true ] && [ "$NODE" != true ]; then
    echo "⚠️  Neither Foundry nor Node.js detected"
    echo ""
    echo "To set up Foundry:"
    echo "  curl -L https://foundry.paradigm.xyz | bash"
    echo "  foundryup"
    echo ""
    echo "To set up Node.js:"
    echo "  Visit https://nodejs.org"
    exit 1
fi

echo ""
echo "=========================================="
echo "Setup Complete! 🎉"
echo "=========================================="
echo ""
echo "Documentation:"
echo "  - README.md           - Project overview"
echo "  - DEVELOPMENT.md      - Development guide"
echo "  - TESTING_GUIDE.md    - Testing walkthrough"
echo "  - TESTING_QUICKREF.md - Command reference"
echo ""
echo "Common commands:"
echo "  Foundry: forge test -vv"
echo "  Hardhat: npm test"
echo ""
