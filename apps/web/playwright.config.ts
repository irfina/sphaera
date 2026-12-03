import { defineConfig, devices } from "@playwright/test";

// Renderer, decoder and UI tests run in all three engines (phase-03 PLAN.md). WebKit stands
// in for Safari; the owner's manual checks in real Safari are what count for it.
const port = 4361;

export default defineConfig({
  testDir: "tests",
  fullyParallel: true,
  forbidOnly: true,
  reporter: [["list"]],
  use: { baseURL: `http://127.0.0.1:${port}` },
  projects: [
    { name: "chromium", use: { ...devices["Desktop Chrome"] } },
    { name: "firefox", use: { ...devices["Desktop Firefox"] } },
    { name: "webkit", use: { ...devices["Desktop Safari"] } },
  ],
  webServer: {
    command: `npm run build && node tools/serve.mjs ${port}`,
    url: `http://127.0.0.1:${port}/app/`,
    reuseExistingServer: false,
  },
});
