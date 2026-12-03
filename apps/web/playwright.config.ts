import { defineConfig, devices } from "@playwright/test";

// Renderer, decoder and UI tests run in all three engines (phase-03 PLAN.md). WebKit stands
// in for Safari; the owner's manual checks in real Safari are what count for it.
const port = 4361;

// Headless Chromium renders WebGL with SwiftShader, a CPU rasteriser, unless told otherwise.
// On macOS, ANGLE's Metal backend puts it on the GPU, as desktop Chrome is, so the golden
// renders compare like for like (phase-03 T5). No Node types here (D1), hence the cast.
const platform = (globalThis as unknown as { process: { platform: string } }).process.platform;
const chromiumArgs = platform === "darwin" ? ["--use-angle=metal"] : [];

export default defineConfig({
  testDir: "tests",
  fullyParallel: true,
  forbidOnly: true,
  reporter: [["list"]],
  use: { baseURL: `http://127.0.0.1:${port}` },
  projects: [
    { name: "chromium", use: { ...devices["Desktop Chrome"], launchOptions: { args: chromiumArgs } } },
    { name: "firefox", use: { ...devices["Desktop Firefox"] } },
    { name: "webkit", use: { ...devices["Desktop Safari"] } },
  ],
  webServer: {
    command: `npm run build && node tools/serve.mjs ${port}`,
    url: `http://127.0.0.1:${port}/app/`,
    reuseExistingServer: false,
  },
});
