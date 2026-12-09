const ZONES: Record<string, string> = {
  "zai-coding-plan": "+08:00", // z.ai prints reset times in SGT (UTC+8).
};
// Clock skew: retrying early costs a retry.
const BUFFER = 15_000;
// Only a limit that lifts within a day is worth holding a session for.
const MAX = 86_400_000;

const UNITS: Record<string, number> = {
  day: 86_400_000,
  h: 3_600_000,
  hour: 3_600_000,
  m: 60_000,
  minute: 60_000,
  ms: 1,
  s: 1_000,
  second: 1_000,
  week: 604_800_000,
};
// Longest first: "ms" must not be read as "m", nor "minutes" as "m".
const UNIT = `(${Object.keys(UNITS)
  .sort((a, b) => b.length - a.length)
  .join("|")})s?`;
const STAMP =
  /(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})(?:\s*(UTC|GMT|[+-]\d{2}:?\d{2})(?![+-]))?/;
// One number and its unit, spelled out ("20 minutes") or as OpenAI prints it ("20ms", "1m26.4s").
const PIECE = `(\\d+(?:\\.\\d+)?)\\s*${UNIT}`;
const SEGMENT = new RegExp(PIECE, "g");
const RELATIVE = new RegExp(
  `\\b(?:try again|retry|resets?)\\D{0,20}?\\b(?:in|after)\\s+((?:${PIECE})+)\\b`,
  "i",
);
const WINDOW = new RegExp(`limit\\D*?(\\d+)\\s*${UNIT}\\b`, "i");

// Date.parse only guarantees "+08:00", not "+0800".
function suffix(zone: string): string {
  if (zone === "UTC" || zone === "GMT") return "Z";
  return zone.replace(/^([+-]\d{2})(\d{2})$/, "$1:$2");
}

function total(duration: string): number {
  let ms = 0;
  // RELATIVE ignores case; the unit table does not.
  for (const [, n, unit] of duration.toLowerCase().matchAll(SEGMENT))
    ms += Number(n) * UNITS[unit];
  return Math.round(ms);
}
const withinDay = (wait: number): number | undefined =>
  wait > MAX ? undefined : wait;

/** Wait time in ms; undefined unless the message is a limit with a usable expiry under a day. */
export function msUntilReset(
  message: string,
  providerID: string,
  now = Date.now(),
  error: { retryAfterMs?: number; response?: { body?: string } } = {},
): number | undefined {
  // Only a limit's "try again in" or timestamp is a wait.
  if (!/limit|quota|too many requests/i.test(message)) return undefined;
  const relative = RELATIVE.exec(message);
  if (relative) return withinDay(total(relative[1]));
  // A ChatGPT plan keeps the reset in the body next to a static message.
  const body = /"resets_in_seconds"\s*:\s*(\d+)/.exec(
    error.response?.body ?? "",
  );
  if (body) return withinDay(Number(body[1]) * 1000);
  // Anthropic and OpenCode Go state the reset only in Retry-After, which OpenCode parses onto the error.
  const header =
    error.retryAfterMs === undefined
      ? undefined
      : withinDay(error.retryAfterMs);

  const [, stamp, zone] = STAMP.exec(message) ?? [];
  if (!stamp) return header;

  const window = WINDOW.exec(message);
  const max = window ? Number(window[1]) * UNITS[window[2]] : undefined;
  // A zone counts only when the message states it, the table documents it, or the window proves it.
  let zones: string[];
  if (zone) zones = [zone];
  else if (ZONES[providerID]) zones = [ZONES[providerID]];
  else zones = max ? ["", "Z"] : [];
  for (const z of zones) {
    const delay = Date.parse(stamp.replace(" ", "T") + suffix(z)) - now;
    // Just past is clock skew, not a stale message.
    if (delay > -BUFFER && delay <= MAX && (!max || delay <= max))
      return Math.max(delay, 0) + BUFFER;
  }
  return header;
}
