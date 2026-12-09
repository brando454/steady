import assert from "node:assert/strict";
import test from "node:test";
import { HOME_ALTERNATES, homeExerciseId } from "../src/shared/home";
import { nearDuplicate, rankNames, scoreName } from "../src/shared/match";
import { MemorySteadyStore } from "../src/server/steady/store";

test("a near-duplicate reuses the existing exercise and a different lift does not", () => {
  const catalog = [
    { id: "machine-chest-press", name: "Machine chest press" },
    { id: "machine-incline", name: "Machine incline press" },
  ];
  assert.equal(scoreName("Machine Chest Press", "Machine chest press"), 100);
  const typed = rankNames("machine chest pres", catalog);
  const reuse = nearDuplicate(typed);
  assert.equal(reuse && reuse !== "tie" ? reuse.id : null, "machine-chest-press");
  const different = rankNames("incline machine press", catalog);
  const pick = nearDuplicate(different);
  assert.notEqual(pick && pick !== "tie" ? pick.id : null, "machine-chest-press");
  const tie = nearDuplicate([
    { id: "a", name: "A", score: 90 },
    { id: "b", name: "B", score: 88 },
  ]);
  assert.equal(tie, "tie");
});

test("home alternates are one per planned slot and can be edited in memory", async () => {
  const keys = new Set(HOME_ALTERNATES.map((item) => `${item.dayId}:${item.exerciseId}`));
  assert.equal(keys.size, HOME_ALTERNATES.length);
  assert.equal(homeExerciseId("a", "back-squat"), "home-a-back-squat");
  assert.equal(HOME_ALTERNATES.find((item) => item.dayId === "b" && item.exerciseId === "farmer-carry")?.name, "KB suitcase carry");
  assert.equal(HOME_ALTERNATES.find((item) => item.dayId === "e" && item.exerciseId === "farmer-carry")?.name, "KB front-rack carry");

  const store = new MemorySteadyStore();
  store.days.push({
    id: "a",
    name: "Full Body A",
    summary: "Heavy",
    exercises: [{ exerciseId: "back-squat", name: "Back squat", sets: 4, repsLabel: "5", notes: null }],
  });
  const updated = await store.updateHomeAlternates([
    { dayId: "a", exerciseId: "back-squat", name: "KB goblet squat", sets: 4, repsLabel: "10", repCount: 10, perSide: false, detail: "Pause at the bottom" },
  ]);
  assert.equal(updated[0].exercises[0].homeAlternate?.name, "KB goblet squat");
  assert.equal(updated[0].exercises[0].sets, 4);
  const cleared = await store.updateHomeAlternates([{ dayId: "a", exerciseId: "back-squat", clear: true }]);
  assert.equal(cleared[0].exercises[0].homeAlternate, null);
});
