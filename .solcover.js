module.exports = {
  skipFiles: ['test', 'mocks'],
  configureYulOptimizer: true,
  solcOptimizerDetails: {
    peephole: true,
    inliner: true,
    jumpdestRemover: true,
    orderLiterals: true,
    deduplicate: true,
    cse: true,
    constantOptimizer: true,
    yul: true,
    yulDetails: {
      stackAllocation: true,
      optimizerSteps: 'dhfoDgvulfnTOE+bump=f-g'
    }
  },
  measureStatementCoverage: true,
  measureFunctionCoverage: true,
  measureLineCoverage: true,
  measureBranchCoverage: true
};
