import assert from "node:assert/strict";
import test from "node:test";
import { addDays } from "../src/shared/time";
import {
  deloadSetCount,
  earlyDeloadSuggestion,
  isDeloadWeek,
  machineLine,
  settingsForExercise,
  weeklyGoal,
  type DeloadConfig,
} from "../src/shared/weekplan";

const anchor = "2026-11-02";

function config(partial: Partial<DeloadConfig> = {}): DeloadConfig {
  return {
    every: 6,
    anchor,
    postponeFrom: null,
    pullWeek: null,
    pullReplaces: null,
    skipWeek: null,
    suggestDismissed: null,
    ...partial,
  };
}

test("a week is a win at the configured count, and quick sessions are just sessions", () => {
  assert.deepEqual(weeklyGoal(2, 3), { done: 2, target: 3, hit: false });
  assert.deepEqual(weeklyGoal(3, 3), { done: 3, target: 3, hit: true });
  assert.deepEqual(weeklyGoal(4, 3), { done: 4, target: 3, hit: true });
  assert.equal(weeklyGoal(1, 3).hit, false);
});

test("a lighter week drops about a third and keeps at least one or two sets", () => {
  assert.equal(deloadSetCount(1), 1);
  assert.equal(deloadSetCount(2), 1);
  assert.equal(deloadSetCount(3), 2);
  assert.equal(deloadSetCount(4), 3);
  assert.equal(deloadSetCount(6), 4);
  assert.equal(deloadSetCount(9), 6);
});

test("the sixth week is lighter, a postpone moves it one week, and a skip does not", () => {
  const sixth = addDays(anchor, 5 * 7);
  const seventh = addDays(sixth, 7);
  assert.equal(isDeloadWeek(anchor, config()), false);
  assert.equal(isDeloadWeek(sixth, config()), true);
  assert.equal(isDeloadWeek(sixth, config({ postponeFrom: sixth })), false);
  assert.equal(isDeloadWeek(seventh, config({ postponeFrom: sixth })), true);
  assert.equal(isDeloadWeek(sixth, config({ skipWeek: sixth })), false);
  assert.equal(isDeloadWeek(seventh, config({ skipWeek: sixth })), false);
});

test("two hurting sessions can pull a nearby lighter week earlier", () => {
  const sixth = addDays(anchor, 5 * 7);
  const fourth = addDays(anchor, 3 * 7);
  assert.deepEqual(earlyDeloadSuggestion({ weekStart: fourth, hurtingSessions: 2, config: config() }), { replaceWeek: sixth });
  assert.equal(earlyDeloadSuggestion({ weekStart: fourth, hurtingSessions: 1, config: config() }), null);
  assert.equal(isDeloadWeek(fourth, config({ pullWeek: fourth, pullReplaces: sixth })), true);
  assert.equal(isDeloadWeek(sixth, config({ pullWeek: fourth, pullReplaces: sixth })), false);
});

test("machine settings follow the exercise id after a swap", () => {
  const byId = new Map([
    ["leg-press", { seat: "4", pad: "2", handle: null, pin: null, note: null }],
    ["glute-bridge", { seat: null, pad: null, handle: null, pin: null, note: "On the floor" }],
  ]);
  assert.equal(machineLine(settingsForExercise(byId, "leg-press")), "Seat 4 · Pad 2");
  assert.equal(machineLine(settingsForExercise(byId, "glute-bridge")), "On the floor");
  assert.equal(settingsForExercise(byId, "leg-press")?.seat, "4");
  assert.notEqual(settingsForExercise(byId, "glute-bridge")?.seat, "4");
});
