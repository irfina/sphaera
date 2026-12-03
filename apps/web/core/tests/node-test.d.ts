// The parts of Node's API the core tests use, declared here instead of depending on
// @types/node (only typescript and @playwright/test are dependencies, phase-03 D1).
declare module "node:test" {
  type Body = () => void | Promise<void>;
  export function test(name: string, body: Body): Promise<void>;
  export function describe(name: string, body: () => void): void;
}

declare module "node:assert/strict" {
  const assert: {
    (value: unknown, message?: string): asserts value;
    equal<T>(actual: unknown, expected: T, message?: string): asserts actual is T;
    deepEqual<T>(actual: unknown, expected: T, message?: string): asserts actual is T;
    ok(value: unknown, message?: string): asserts value;
    fail(message?: string): never;
    /** `expected` may be a validation object whose properties must match the thrown error's. */
    throws(block: () => unknown, expected?: object, message?: string): void;
  };
  export default assert;
}

declare module "node:fs" {
  export function readFileSync(path: string, encoding: "utf8"): string;
  export function readdirSync(path: string, options: { recursive: true }): string[];
}

declare module "node:path" {
  export function join(...parts: string[]): string;
  export function resolve(...parts: string[]): string;
  export function dirname(path: string): string;
  export const sep: string;
}

interface ImportMeta {
  /** The folder of the current module (Node 20.11+). */
  readonly dirname: string;
}
