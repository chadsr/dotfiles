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
  // The cue and the units are read without regard to case.
  assert.equal(
    msUntilReset(
      "Rate limit reached. Please try again in 20 Minutes",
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

// OpenAI prints the wait the way Go does: 20ms, 3.141s, 1m26.4s, 5h51m12.96s.
const OPENAI =
  "Rate limit reached for gpt-5-nano in organization org-X on tokens per min (TPM): " +
  "Limit 2000000, Used 1833491, Requested 271242. Please try again in 3.141s. " +
  "Visit https://platform.openai.com/account/rate-limits to learn more.";
const DAY = 86_400_000;

test("OpenAI: a compact, compound or fractional duration", () => {
  const wait = (duration: string) =>
    msUntilReset(OPENAI.replace("3.141s", duration), "openai", AT);
  assert.equal(wait("3.141s"), 3_141);
  assert.equal(wait("564ms"), 564);
  assert.equal(wait("1m0s"), 60_000);
  assert.equal(wait("1m26.4s"), 86_400);
  assert.equal(wait("5h51m12.96s"), 21_072_960);
  // A number without a unit is not a duration.
  assert.equal(wait("2 something"), undefined);
});

// OpenCode parses Retry-After onto the error; these two state the reset nowhere else.
const FREE =
  "Free usage limit reached. Connect a provider or subscribe to OpenCode Go to keep going, or switch models.";
const GO =
  "OpenCode Go 5 hour usage limit reached. Switch to a free model, " +
  "or turn on Extra Usage on the Go page in OpenCode Console to keep going.";
const ANTHROPIC =
  "This request would exceed your account's rate limit. Please try again later.";

test("Anthropic and OpenCode Go: the wait is the Retry-After on the error", () => {
  assert.equal(
    msUntilReset(ANTHROPIC, "anthropic", AT, { retryAfterMs: 344_000 }),
    344_000,
  );
  assert.equal(
    msUntilReset(FREE, "opencode-go", AT, { retryAfterMs: 63_717_000 }),
    63_717_000,
  );
  assert.equal(
    msUntilReset(GO, "opencode-go", AT, { retryAfterMs: 120_000 }),
    120_000,
  );
  // Without the header there is nothing to go on.
  assert.equal(msUntilReset(GO, "opencode-go", AT), undefined);
  // A time the message states itself wins over the header.
  assert.equal(
    msUntilReset(ZAI, "zai-coding-plan", AT, { retryAfterMs: 60_000 }),
    RESET,
  );
  // Unless that time cannot be placed.
  assert.equal(
    msUntilReset(ZAI, "other", AT, { retryAfterMs: 60_000 }),
    60_000,
  );
});

test("a Retry-After on a message that is not a limit is left to OpenCode", () => {
  assert.equal(
    msUntilReset("Server overloaded, please retry shortly", "other", AT, {
      retryAfterMs: 5_000,
    }),
    undefined,
  );
});

// A ChatGPT plan keeps the wait in the body, next to a message that never changes.
const CHATGPT = "The usage limit has been reached";
const plan = (seconds: number) => ({
  response: {
    body: `{"error":{"type":"usage_limit_reached","resets_in_seconds":${seconds}}}`,
  },
});

test("ChatGPT plan: resets_in_seconds from the body", () => {
  assert.equal(
    msUntilReset(CHATGPT, "openai-chatgpt", AT, plan(1234)),
    1_234_000,
  );
  assert.equal(msUntilReset(CHATGPT, "openai-chatgpt", AT), undefined);
  // The body outranks a time the message states.
  assert.equal(msUntilReset(ZAI, "zai-coding-plan", AT, plan(1234)), 1_234_000);
});

test("a limit that lifts within a day is waited for; a longer one is not", () => {
  // A daily limit, as Azure states it.
  assert.equal(
    msUntilReset(
      "Rate limit is exceeded. Try again in 86400 seconds",
      "other",
      AT,
    ),
    DAY,
  );
  for (const duration of ["25h", "2 days", "1 week"]) {
    assert.equal(
      msUntilReset(
        `Rate limit reached. Please try again in ${duration}`,
        "other",
        AT,
      ),
      undefined,
    );
  }
  assert.equal(msUntilReset(GO, "opencode-go", AT, { retryAfterMs: DAY }), DAY);
  assert.equal(
    msUntilReset(GO, "opencode-go", AT, { retryAfterMs: DAY + 1 }),
    undefined,
  );
  assert.equal(
    msUntilReset(CHATGPT, "openai-chatgpt", AT, plan(86_401)),
    undefined,
  );
  // Two days before the reset: beyond the day the plugin waits.
  assert.equal(
    msUntilReset(
      "Usage limit reached for 1 week. Your limit will reset at 2026-12-02 21:08:20",
      "zai-coding-plan",
      AT - 2 * DAY,
    ),
    undefined,
  );
  // Exactly a day away is still waited for, plus the buffer; a second more is not.
  const daily = (reset: string) =>
    msUntilReset(
      `Usage limit reached for 1 day. Your limit will reset at ${reset}`,
      "zai-coding-plan",
      Date.parse("2026-12-02T13:08:20Z"),
    );
  assert.equal(daily("2026-12-03 21:08:20"), DAY + 15_000);
  assert.equal(daily("2026-12-03 21:08:21"), undefined);
});

test("a limit that says when it lifts in a form the plugin does not read is left to OpenCode", () => {
  // z.ai's short-term limit and Ollama Cloud's plan limit carry no time at all.
  assert.equal(
    msUntilReset("Rate limit reached for requests", "zai-coding-plan", AT),
    undefined,
  );
  assert.equal(
    msUntilReset(
      "you (ae2055838) have reached your session usage limit, upgrade for higher limits: https://ollama.com/upgrade",
      "ollama-cloud",
      AT,
    ),
    undefined,
  );
  // Anthropic's monthly spend cap: a date, not a time of day.
  assert.equal(
    msUntilReset(
      "You have reached your API usage limits: your organization has crossed its " +
        "monthly API usage threshold, set based on your organization's API tier. " +
        "You will regain access on 2026-09-01 at 00:00 UTC.",
      "anthropic",
      Date.parse("2026-08-15T00:00:00Z"),
    ),
    undefined,
  );
});
