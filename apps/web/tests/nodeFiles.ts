// Reads shared fixtures from disk in the Playwright (Node) process. Only typescript and
// @playwright/test are dependencies (phase-03 D1), so there are no Node types: this reaches
// node:fs through process.getBuiltinModule (Node 22.3+) with the one signature it needs.
const fs = (globalThis as unknown as {
  process: { getBuiltinModule(id: "node:fs"): { readFileSync(path: URL, encoding?: "utf8"): string | Uint8Array } };
}).process.getBuiltinModule("node:fs");

const fixturesRoot = new URL("../../../shared/fixtures/", import.meta.url);

export function readFixtureBytes(path: string): Uint8Array {
  return new Uint8Array(fs.readFileSync(new URL(path, fixturesRoot)) as Uint8Array);
}

export function readFixtureJSON<T>(path: string): T {
  return JSON.parse(fs.readFileSync(new URL(path, fixturesRoot), "utf8") as string) as T;
}
