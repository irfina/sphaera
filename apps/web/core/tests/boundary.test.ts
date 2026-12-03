// ARCHITECTURE.md §2 boundary rule for the web core: nothing under core/src imports from
// outside core/. (core/tsconfig.json already keeps DOM and Node types out.)
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { dirname, join, resolve, sep } from "node:path";

const coreRoot = resolve(import.meta.dirname, "..");
const srcRoot = join(coreRoot, "src");
// `import … from "x"`, `export … from "x"`, a bare `import "x"`, and `import("x")`.
const importPattern =
  /\b(?:import|export)\b[^'"]*?\bfrom\s*["']([^"']+)["']|\bimport\s*\(?\s*["']([^"']+)["']/g;

test("core sources import only other core files", () => {
  const files = readdirSync(srcRoot, { recursive: true }).filter((f) => f.endsWith(".ts"));
  assert.ok(files.length > 0, "no core sources found");
  const outside: string[] = [];
  for (const file of files) {
    const path = join(srcRoot, file);
    for (const match of readFileSync(path, "utf8").matchAll(importPattern)) {
      const spec = match[1] ?? match[2] ?? "";
      const target = spec.startsWith(".") ? resolve(dirname(path), spec) : null;
      if (!target || !(target + sep).startsWith(coreRoot + sep)) outside.push(`${file}: ${spec}`);
    }
  }
  assert.deepEqual(outside, []);
});
