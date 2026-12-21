import test from "node:test";
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import type { NewMeal } from "../src/server/abbl/records";
import { replayId } from "../src/server/replay";

const isolated = process.env.DATABASE_URL === "postgres://postgres:test@127.0.0.1:5432/steady_ci";
test("Postgres preserves workout clocks and serializes competing retries", { skip: !isolated }, async () => {
  const { pool } = await import("../src/server/db");
  try {
    const { startSession, logSet, correctSets, finishSession } = await import("../src/server/data");
    const { PgAbblStore } = await import("../src/server/abbl/pg");
    const replay = { requestId: randomUUID(), startedAt: "2025-01-06T06:25:00.000Z" };
    const [session, retry] = await Promise.all([startSession("bs1", "gym", replay), startSession("bs1", "gym", replay)]);
    assert.equal(session.id, retry.id);
    assert.equal(session.startedAt, replay.startedAt);
    assert.equal(session.weekStart, "2024-12-30");
    const set = session.exercises[0].sets[0];
    const loggedAt = "2025-01-06T06:35:00.000Z";
    const saved = await logSet(set.id, { weightLb: 60, reps: 8, loggedAt });
    assert.equal(saved.exercises[0].sets[0].loggedAt, loggedAt);
    const target = { id: set.id, loggedAt };
    const edit = { action: "edit", sets: [target], weightLb: 72.5, reps: 10 };
    const revised = (await correctSets(session.id, edit)).exercises[0].sets[0];
    assert.equal(revised.loggedAt, loggedAt);
    assert.equal(revised.weightLb, 72.5);
    assert.equal(revised.reps, 10);
    await assert.rejects(correctSets(session.id, { ...edit, reps: 0 }));
    await assert.rejects(correctSets(session.id, { action: "undo", sets: [target, target] }));
    const undone = (await correctSets(session.id, { action: "undo", sets: [target] })).exercises[0].sets[0];
    assert.equal(undone.loggedAt, null);
    assert.equal(undone.isPr, false);
    await logSet(set.id, { weightLb: 60, reps: 8, loggedAt: "2025-01-06T06:36:00.000Z" });
    await assert.rejects(correctSets(session.id, edit));
    const end = "2025-01-06T06:55:00.000Z";
    assert.equal((await finishSession(session.id, end)).completedAt, end);
    assert.equal((await startSession("bs1", "gym", replay)).id, session.id);

    await assert.rejects(correctSets(session.id, { ...edit, sets: [{ ...target, loggedAt: "2025-01-06T06:36:00.000Z" }] }));
    const later = await startSession("bs1", "gym", { requestId: randomUUID(), startedAt: "2025-01-13T06:25:00.000Z" });
    assert.deepEqual(Reflect.get(later.exercises[0], "previous")[0], { index: set.setIndex, weight: 60, reps: 8 });
    const store = new PgAbblStore();
    const user = await store.createUser({ name: "Fixture", email: null, admin: false });
    const meal: NewMeal = {
      date: "2025-01-05", time: "18:43", meal: "dinner", name: null, note: null,
      source: { kind: "app", client: null }, deletedAt: null,
      items: [{ name: "Rice", quantity: null, unit: null, grams: 100, source: "manual", edited: false,
        foodRef: null, nutrients: { kcal: 130, protein_g: 3, fat_g: 0, carbs_g: 29, fiber_g: null } }],
    };
    const id = replayId("meal:" + user.id, randomUUID())!;
    const results = await Promise.all([store.insertMeal(user.id, meal, id), store.insertMeal(user.id, meal, id)]);
    assert.deepEqual(results.map(row => row.id), [id, id]);
    const meals = await store.listMeals(user.id, meal.date);
    assert.equal(meals.length, 1);
    assert.equal(meals[0].items.length, 1);
    await store.deleteMeal(user.id, id, new Date());
    assert.equal(await store.updateMeal(user.id, id, meal), null);
    await assert.rejects(store.insertMeal(user.id, meal, id), { status: 409 });
  } finally {
    await pool.end();
  }
});
