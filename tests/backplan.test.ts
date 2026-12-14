import assert from "node:assert/strict";
import test from "node:test";
import { BACK_SAFE_DAYS, OLD_PROGRAM_DAY_IDS } from "../src/shared/backplan";
import { coverageFromSets, DEFAULT_MUSCLE_TARGETS } from "../src/shared/muscles";
import { progressionHint } from "../src/shared/progression";

test("the back-safe week is four sessions and leaves the old days to archive", () => {
  assert.deepEqual(BACK_SAFE_DAYS.map((day) => day.id), ["bs1", "bs2", "bs3", "bs4"]);
  assert.deepEqual(
    BACK_SAFE_DAYS.map((day) => day.name),
    ["Monday · Legs and chest", "Wednesday · Pull and shoulders", "Thursday · Single leg and arms", "Friday · Glutes and back"],
  );
  assert.equal(BACK_SAFE_DAYS[1].slots[0].id, "lat-pulldown");
  assert.deepEqual(OLD_PROGRAM_DAY_IDS, ["a", "b", "c", "d", "e"]);
  const monday = BACK_SAFE_DAYS[0].slots.map((slot) => slot.name);
  assert.ok(monday.includes("Leg press"));
  assert.ok(monday.includes("Hip thrust machine"));
  assert.equal(BACK_SAFE_DAYS[0].slots[0].home?.name, "Reverse lunge, 12 lb DBs");
});

test("double progression suggests five pounds only after the top of the range", () => {
  const hit = progressionHint({
    backHurting: false,
    repTop: 12,
    sessions: [{ weightLb: 140, reps: [12, 12, 12] }],
  });
  assert.equal(hit?.kind, "add_weight");
  assert.equal(hit?.weightLb, 145);
  const held = progressionHint({
    backHurting: true,
    repTop: 12,
    sessions: [{ weightLb: 140, reps: [12, 12, 12] }],
  });
  assert.equal(held?.kind, "hold");
  const stall = progressionHint({
    backHurting: false,
    repTop: 12,
    swapExerciseId: "assisted-pull-up",
    swapName: "Assisted pull-up",
    sessions: [
      { weightLb: 100, reps: [8, 8, 8] },
      { weightLb: 100, reps: [8, 8] },
      { weightLb: 100, reps: [8, 8, 7] },
    ],
  });
  assert.equal(stall?.kind, "swap");
});

test("coverage counts a secondary muscle as half a set", () => {
  const groups = coverageFromSets(
    [
      { exerciseId: "curl", at: "2026-12-14", primary: ["hamstrings"], secondary: ["glutes"] },
      { exerciseId: "curl", at: "2026-12-14", primary: ["hamstrings"], secondary: ["glutes"] },
    ],
    DEFAULT_MUSCLE_TARGETS,
    "2026-12-14",
  );
  const hamstrings = groups.find((group) => group.muscle === "hamstrings");
  const glutes = groups.find((group) => group.muscle === "glutes");
  assert.equal(hamstrings?.sets, 2);
  assert.equal(hamstrings?.behind, true);
  assert.equal(glutes?.sets, 1);
  assert.equal(hamstrings?.daysSince, 0);
});
