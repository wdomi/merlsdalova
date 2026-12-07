import { timingSafeEqual } from "crypto";

// Shared team code (Vercel env var RINGING_TEAM_CODE), sent by the forms as "x-team-code".
// Surrounding spaces or line breaks (e.g. from pasting into Vercel) are ignored.
// Files starting with "_" are not deployed as endpoints by Vercel.
export function hasValidCode(req) {
  const expected = Buffer.from((process.env.RINGING_TEAM_CODE || "").trim());
  const given = Buffer.from(String(req.headers["x-team-code"] || "").trim());
  if (!expected.length) {
    console.error("RINGING_TEAM_CODE is not set");
    return false;
  }
  if (given.length !== expected.length) return false;
  return timingSafeEqual(given, expected);
}
