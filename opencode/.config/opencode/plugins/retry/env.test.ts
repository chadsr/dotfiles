import assert from "node:assert/strict";
import { test } from "node:test";
import { PLACEHOLDER_VARS, stripPlaceholders } from "./env.ts";

test("the shells' hook removes every placeholder and nothing else", () => {
  const env: Record<string, string | undefined> = {};
  for (const name of [...PLACEHOLDER_VARS, "PATH", "HOME"]) env[name] = "x";
  stripPlaceholders(env);
  assert.deepEqual(env, { HOME: "x", PATH: "x" });
});
