import { createHash } from "node:crypto";
import { HttpError } from "./util";

// Accept the UTC clocks written by the app. Older clients omit these fields.
export function recordedAt(raw: unknown, now = new Date()): Date {
  if (raw == null) return now;
  if (typeof raw !== "string" || !/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{3})?Z$/.test(raw)) {
    throw new HttpError(400, "Invalid recording time");
  }
  const time = new Date(raw);
  if (!Number.isFinite(+time) || time.toISOString().slice(0, 19) !== raw.slice(0, 19)
      || +time > +now + 300_000 || time.getUTCFullYear() < 2000) {
    throw new HttpError(400, "Check the recording time");
  }
  return time;
}

// A retry must address the same row, even after a process restart.
// Scope the UUID by account and operation without storing a separate key table.
export function replayId(scope: string, key: unknown): string | undefined {
  if (key == null) return undefined;
  if (typeof key !== "string" || !/^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i.test(key)) {
    throw new HttpError(400, "Invalid request ID");
  }
  const bytes = createHash("sha256").update(scope + ":" + key.toLowerCase()).digest().subarray(0, 16);
  bytes[6] = (bytes[6] & 15) | 0x80;
  bytes[8] = (bytes[8] & 63) | 0x80;
  const hex = bytes.toString("hex");
  return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join("-");
}
