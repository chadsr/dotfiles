const ZONES: Record<string, string> = {
  "zai-coding-plan": "+08:00", // z.ai prints reset times in SGT (UTC+8).
};
// Clock skew: retrying early costs a retry.
const BUFFER = 15_000;

const UNITS: Record<string, number> = {
  day: 86_400_000,
  hour: 3_600_000,
  minute: 60_000,
  second: 1_000,
  week: 604_800_000,
};
const UNIT = `(${Object.keys(UNITS).join("|")})s?`;
const STAMP =
  /(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})(?:\s*(UTC|GMT|[+-]\d{2}:?\d{2})(?![+-]))?/;
const RELATIVE = new RegExp(
  `\\b(?:try again|retry|resets?)\\D{0,20}?\\b(?:in|after)\\s+(\\d+)\\s*${UNIT}\\b`,
  "i",
);
const WINDOW = new RegExp(`limit\\D*?(\\d+)\\s*${UNIT}\\b`, "i");

// Date.parse only guarantees "+08:00", not "+0800".
function suffix(zone: string): string {
  if (zone === "UTC" || zone === "GMT") return "Z";
  return zone.replace(/^([+-]\d{2})(\d{2})$/, "$1:$2");
}

/** Wait time in ms; undefined unless the message is a limit with a usable expiry. */
export function msUntilReset(
  message: string,
  providerID: string,
  now = Date.now(),
): number | undefined {
  // Only a limit's "try again in" or timestamp is a wait.
  if (!/limit|quota|too many requests/i.test(message)) return undefined;
  const relative = RELATIVE.exec(message);
  if (relative) return Number(relative[1]) * UNITS[relative[2]];

  const [, stamp, zone] = STAMP.exec(message) ?? [];
  if (!stamp) return undefined;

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
    if (delay > -BUFFER && (!max || delay <= max))
      return Math.max(delay, 0) + BUFFER;
  }
  return undefined;
}
