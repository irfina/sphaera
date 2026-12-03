// Scaffold check (phase-03 T2): the page's module loads in every engine, WebGL2 is there,
// and the dev server serves the shared fixtures.
import { test, expect } from "@playwright/test";

test("the app module loads and WebGL2 is available", async ({ page }) => {
  const errors: string[] = [];
  page.on("pageerror", (e) => errors.push(e.message));
  await page.goto("/app/");
  await expect(page.locator("html")).toHaveAttribute("data-ready", "yes");
  await expect(page.locator("html")).toHaveAttribute("data-webgl2", "yes");
  expect(errors).toEqual([]);
});

test("the shared fixtures are served", async ({ request }) => {
  const res = await request.get("/shared/fixtures/panoramas/manifest.json");
  expect(res.ok()).toBe(true);
  expect(await res.json()).toHaveProperty("schemaVersion");
});

test("the server refuses paths outside its roots", async ({ request }) => {
  // The encoded slash keeps ".." from being normalised away by the client; the server
  // decodes it to /shared/../CLAUDE.md, which is the repository's CLAUDE.md.
  const res = await request.get("/shared/..%2FCLAUDE.md");
  expect(res.status()).toBe(404);
});
