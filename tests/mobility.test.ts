import assert from "node:assert/strict";
import { test } from "node:test";
import {
  breakItems,
  eveningItems,
  nextSidePhase,
  nextSwingSets,
  ROUTINES,
  scheduledEvening,
  SWITCH_SIDES_SEC,
} from "../src/shared/mobility";

test("evening schedule is hips Mon Wed Fri and upper body Tue and Thu", () => {
  assert.equal(scheduledEvening("2026-11-16"), "evening_hips");
  assert.equal(scheduledEvening("2026-11-17"), "evening_upper");
  assert.equal(scheduledEvening("2026-11-18"), "evening_hips");
  assert.equal(scheduledEvening("2026-11-19"), "evening_upper");
  assert.equal(scheduledEvening("2026-11-20"), "evening_hips");
  assert.equal(scheduledEvening("2026-11-21"), null);
  assert.equal(scheduledEvening("2026-11-22"), null);
});

test("suggested break is the next one not done today, in menu order", () => {
  const open = breakItems(new Set());
  assert.equal(open[0]?.state, "next");
  assert.equal(open[1]?.state, "todo");
  const afterBack = breakItems(new Set(["back_core"]));
  assert.equal(afterBack.find((item) => item.routineId === "back_core")?.state, "done");
  assert.equal(afterBack.find((item) => item.routineId === "hips")?.state, "next");
});

test("a missed evening surfaces on a free day without stacking today's routine", () => {
  const friday = eveningItems({ date: "2026-11-20", doneToday: new Set(), missed: "evening_upper" });
  assert.equal(friday.length, 1);
  assert.equal(friday[0]?.routineId, "evening_hips");
  const saturday = eveningItems({ date: "2026-11-21", doneToday: new Set(), missed: "evening_upper" });
  assert.equal(saturday.length, 1);
  assert.equal(saturday[0]?.routineId, "evening_upper");
  assert.equal(saturday[0]?.state, "next");
  const clear = eveningItems({ date: "2026-11-21", doneToday: new Set(), missed: null });
  assert.deepEqual(clear, []);
});

test("swings add one set after a finished target session, and stop at five", () => {
  assert.equal(nextSwingSets(null, null), 3);
  assert.equal(nextSwingSets(3, 10), 4);
  assert.equal(nextSwingSets(4, 8), 4);
  assert.equal(nextSwingSets(5, 10), 5);
});

test("per-side holds switch for three seconds, and a tap skips the switch", () => {
  assert.equal(SWITCH_SIDES_SEC, 3);
  assert.equal(nextSidePhase("first", "complete"), "switch");
  assert.equal(nextSidePhase("switch", "complete"), "second");
  assert.equal(nextSidePhase("switch", "skipSwitch"), "second");
  assert.equal(nextSidePhase("second", "complete"), "done");
  const timed = ROUTINES.flatMap((routine) => routine.moves).filter((move) => move.kind === "timed" && move.perSide);
  assert.ok(timed.some((move) => move.id === "couch-stretch-break"));
  assert.ok(timed.some((move) => move.id === "evening-couch"));
  assert.ok(timed.some((move) => move.id === "doorway-stretch"));
  assert.equal(ROUTINES.find((routine) => routine.id === "hips")?.moves.find((move) => move.id === "goblet-squat-hold")?.perSide, false);
});
