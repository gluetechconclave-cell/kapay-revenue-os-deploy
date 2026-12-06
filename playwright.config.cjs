module.exports = {
  testDir: "./tests",
  testMatch: "**/*.spec.cjs",
  timeout: 45000,
  expect: { timeout: 10000 },
  retries: 1,
  workers: 1,
  reporter: "list",
  use: {
    headless: true,
    actionTimeout: 10000,
    navigationTimeout: 30000
  }
};
