import assert from "node:assert/strict";
import { test } from "node:test";
import { msUntilReset } from "./reset.ts";

// The "local" candidate depends on the machine's zone: read it as UTC everywhere.
process.env.TZ = "UTC";

const ZAI =
  "Usage limit reached for 5 hour. Your limit will reset at 2026-12-02 21:08:20";
// The reset in SGT is 13:08:20Z: 4h10m11s after AT, plus the buffer.
const AT = Date.parse("2026-12-02T08:58:09Z");
const RESET = 4 * 3_600_000 + 10 * 60_000 + 11_000 + 15_000;

test("z.ai: the documented zone, checked against the window", () => {
  assert.equal(msUntilReset(ZAI, "zai-coding-plan", AT), RESET);
});

test("the message may state the zone, in either offset form", () => {
  assert.equal(
    msUntilReset("Limit resets at: 2026-12-02 21:08:20 +0800", "other", AT),
    RESET,
  );
  assert.equal(
    msUntilReset("Limit resets at: 2026-12-02 21:08:20 +08:00", "other", AT),
    RESET,
  );
  assert.equal(
    msUntilReset(
      "Too Many Requests. Resets at 2026-12-02 13:08:20 UTC",
      "other",
      AT,
    ),
    RESET,
  );
});

test("a zone the window cannot prove is not guessed", () => {
  // UTC reads the reset as 12h10m away: more than the 5 hour window allows.
  assert.equal(msUntilReset(ZAI, "other", AT), undefined);
  assert.equal(
    msUntilReset("Your limit will reset at 2026-12-02 21:08:20", "other", AT),
    undefined,
  );
});

test("a window does prove a zone, in any unit", () => {
  const far = 12 * 3_600_000 + 10 * 60_000 + 11_000 + 15_000;
  assert.equal(msUntilReset(ZAI.replace("5 hour", "1 day"), "other", AT), far);
  assert.equal(msUntilReset(ZAI.replace("5 hour", "1 week"), "other", AT), far);
});

test("just before the reset waits the buffer; a reset long past is not ours", () => {
  assert.equal(
    msUntilReset(ZAI, "zai-coding-plan", Date.parse("2026-12-02T13:08:10Z")),
    25_000,
  );
  assert.equal(
    msUntilReset(ZAI, "zai-coding-plan", Date.parse("2026-12-02T13:09:00Z")),
    undefined,
  );
});

test("a relative expiry needs no zone", () => {
  assert.equal(
    msUntilReset(
      "Rate limit reached. Please try again in 20 minutes",
      "other",
      AT,
    ),
    20 * 60_000,
  );
});

test("a duration or a timestamp that is not a wait is not one", () => {
  assert.equal(
    msUntilReset("Request timed out after 600 seconds", "other", AT),
    undefined,
  );
  assert.equal(
    msUntilReset("Timeout waiting for response after 30 seconds", "other", AT),
    undefined,
  );
  assert.equal(
    msUntilReset(
      "Limit: 1000 requests in 24 hours. Rate limit exceeded, try again later",
      "other",
      AT,
    ),
    undefined,
  );
  assert.equal(
    msUntilReset(
      "Request at 2026-12-02 08:58:30 UTC rejected: invalid API key",
      "other",
      AT,
    ),
    undefined,
  );
});

test("anything else is left to OpenCode", () => {
  assert.equal(msUntilReset("Connection error", "other", AT), undefined);
  assert.equal(
    msUntilReset("You have exceeded your quota", "other", AT),
    undefined,
  );
});

test("GMT+0800 is not read as GMT", () => {
  assert.equal(
    msUntilReset(
      "Limit resets at: 2026-12-02 21:08:20 GMT+0800",
      "zai-coding-plan",
      AT,
    ),
    RESET,
  );
});
