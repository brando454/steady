import test from "node:test";
import assert from "node:assert/strict";
import { recordedAt, replayId } from "../src/server/replay";
import { civilDate, weekStartCivil } from "../src/shared/time";

test("Sunday workout replayed after Monday midnight keeps its Boise week", () => {
  const synced = new Date("2026-12-21T08:00:00Z");
  const started = recordedAt("2026-12-21T06:59:59Z", synced);
  assert.equal(weekStartCivil(civilDate(started)), "2026-12-14");
  assert.equal(weekStartCivil(civilDate(recordedAt(undefined, synced))), "2026-12-21");
  assert.equal(recordedAt("2026-12-21T07:15:00.123Z", synced).toISOString(), "2026-12-21T07:15:00.123Z");
});

test("replay rejects invalid clocks and keeps IDs isolated by account and purpose", () => {
  const now = new Date("2026-12-21T08:00:00Z");
  for (const value of ["2026-02-30T00:00:00Z", "2026-12-21T08:06:00Z", "noon", 0]) {
    assert.throws(() => recordedAt(value, now));
  }
  const key = "5ccfc412-89a2-4b40-9941-7be05619ef09";
  assert.equal(replayId("workout", key), replayId("workout", key.toUpperCase()));
  assert.notEqual(replayId("meal:A", key), replayId("meal:B", key));
  assert.notEqual(replayId("workout", key), replayId("meal:A", key));
  assert.throws(() => replayId("workout", "abc"));
  assert.equal(replayId("meal:A", undefined), undefined);
});
