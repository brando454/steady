import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";

const isolated = process.env.DATABASE_URL === "postgres://postgres:test@127.0.0.1:5432/steady_ci";

test("automatic finish on a new Steady workout", { skip: !isolated }, async t => {
  const { pool } = await import("../src/server/db");
  const { startSession, startQuickWorkout, logSet, finishSession, skipSet, listHistory } = await import("../src/server/data");
  const { weekGoalSummary } = await import("../src/server/weekplan");
  const { PgSteadyStore } = await import("../src/server/steady/pg-store");
  const store = new PgSteadyStore();
  const started = (startedAt: string) => ({ requestId: randomUUID(), startedAt });
  const completion = async (id: string) => {
    const result = await pool.query<{ completed_at: Date | null }>("SELECT completed_at FROM sessions WHERE id=$1", [id]);
    assert.equal(result.rowCount, 1);
    return result.rows[0].completed_at?.toISOString() ?? null;
  };
  const log = (id: string, loggedAt: string) => logSet(id, { weightLb: 65, reps: 8, loggedAt });

  try {
    await t.test("only a new session closes the backlog, at each last actual set, in the original week", async () => {
      const first = await startSession("bs1", "gym", started("2024-12-23T15:00:00.000Z"));
      const secondReplay = started("2024-12-26T15:00:00.000Z");
      const second = await startSession("bs2", "gym", secondReplay);
      const firstEnd = "2024-12-23T15:38:00.000Z";
      const secondEnd = "2024-12-26T15:27:00.000Z";
      await log(first.exercises[0].sets[0].id, firstEnd);
      await log(first.exercises[0].sets[1].id, "2024-12-23T15:05:00.000Z");
      await log(second.exercises[0].sets[0].id, secondEnd);
      const original = await store.getWorkout(first.id);
      assert.ok(original);
      const sets = original.exercises.flatMap(e => e.sets);
      assert.equal(sets.filter(s => s.logged).length, 2);
      assert.ok(sets.some(s => !s.logged && s.reps != null), "prefilled targets are not logs");

      const retry = await startSession("bs2", "gym", secondReplay);
      const resume = await startSession("bs2", "gym", { startedAt: "2024-12-27T17:00:00.000Z" });
      assert.equal(retry.id, second.id);
      assert.equal(resume.id, second.id);
      await assert.rejects(startSession("missing-day", "gym", started("2024-12-29T16:00:00.000Z")), { status: 404 });
      assert.equal(await completion(first.id), null);
      assert.equal(await completion(second.id), null);
      const priorWeek = await weekGoalSummary("2024-12-29");
      const next = await startSession("bs1", "gym", { startedAt: "2024-12-30T15:00:00.000Z" });
      assert.notEqual(first.id, next.id);
      assert.equal(next.completedAt, null);
      assert.equal(await completion(first.id), firstEnd);
      assert.equal(await completion(second.id), secondEnd);
      assert.deepEqual(await store.getWorkout(first.id), { ...original, completedAt: firstEnd });
      assert.equal((await weekGoalSummary("2024-12-29")).done, priorWeek.done + 2);
      assert.equal((await listHistory()).find(x => x.id === first.id)?.durationLabel, "38 min");
      assert.equal((await finishSession(first.id)).completedAt, firstEnd);
      await assert.rejects(logSet(second.exercises[0].sets[1].id, { weightLb: 70, reps: 8 }), { status: 400 });
    });

    await t.test("protects empty, skipped, deleted, sample and previously finished sessions", async () => {
      const make = (day: string) => startSession("bs1", "gym", started("2025-03-" + day + "T15:00:00.000Z"));
      const empty = await make("03");
      const skipped = await make("04");
      const removed = await make("05");
      const sample = await make("06");
      const finished = await make("07");
      await skipSet(skipped.exercises[0].sets[0].id);
      await log(removed.exercises[0].sets[0].id, "2025-03-05T15:10:00.000Z");
      await log(sample.exercises[0].sets[0].id, "2025-03-06T15:10:00.000Z");
      await pool.query("UPDATE sessions SET deleted_at=now() WHERE id=$1", [removed.id]);
      await pool.query("UPDATE sessions SET sample=true WHERE id=$1", [sample.id]);
      await log(finished.exercises[0].sets[0].id, "2025-03-07T15:05:00.000Z");
      const end = "2025-03-07T15:35:00.000Z";
      await finishSession(finished.id, end);
      const home = await startSession("bs2", "home", started("2025-03-08T15:00:00.000Z"));
      assert.equal(home.completedAt, null);
      assert.equal(await completion(finished.id), end);
      for (const workout of [empty, skipped, removed, sample]) assert.equal(await completion(workout.id), null);
    });

    await t.test("a delayed start cannot close a newer workout or one with later activity", async () => {
      const prior = await startSession("bs1", "gym", started("2025-04-07T14:00:00.000Z"));
      const recent = await startSession("bs2", "gym", started("2025-04-07T17:00:00.000Z"));
      await log(prior.exercises[0].sets[0].id, "2025-04-07T14:10:00.000Z");
      await log(prior.exercises[0].sets[1].id, "2025-04-07T16:10:00.000Z");
      await log(recent.exercises[0].sets[0].id, "2025-04-07T17:05:00.000Z");
      await startSession("bs1", "gym", started("2025-04-07T15:00:00.000Z"));
      assert.equal(await completion(prior.id), null);
      assert.equal(await completion(recent.id), null);
      const [a, b] = await Promise.all([1, 2].map(() => startSession("bs1", "home", { startedAt: "2025-04-14T15:00:00.000Z" })));
      assert.equal(a.id, b.id);
      assert.equal(await completion(prior.id), "2025-04-07T16:10:00.000Z");
      assert.equal(await completion(recent.id), "2025-04-07T17:05:00.000Z");
    });

    await t.test("Quick starts close prior training and Quick workouts can themselves be closed", async () => {
      const before = await startSession("bs1", "gym", started("2025-05-05T14:00:00.000Z"));
      const end = "2025-05-05T14:23:00.000Z";
      await log(before.exercises[0].sets[0].id, end);
      const quick = await startQuickWorkout({ place: "gym" });
      assert.equal(await completion(before.id), end);
      assert.equal(quick.completedAt, null);
      const first = quick.exercises.find(ex => !ex.isCardio)!.sets[0];
      const logged = await logSet(first.id, { weightLb: 25, reps: 8 });
      const last = logged.exercises.flatMap(ex => ex.sets).find(s => s.id === first.id)?.loggedAt;
      assert.ok(last);
      const fresh = await startSession("bs1", "gym", { requestId: randomUUID() });
      assert.equal(await completion(quick.id), last);
      assert.equal(fresh.completedAt, null);
    });
  } finally {
    await pool.end();
  }
});
