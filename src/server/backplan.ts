import { BACK_SAFE_DAYS, GENTLE_EXERCISES, OLD_PROGRAM_DAY_IDS, type PlanExerciseSeed } from "../shared/backplan";
import { LESS_BACK_FRIENDLY_IDS, SPINE_LOAD_IDS } from "../shared/flare";
import { DEFAULT_MUSCLE_TARGETS } from "../shared/muscles";
import { homeExerciseId } from "../shared/home";

type Db = { query: (text: string, params?: unknown[]) => Promise<unknown> };

function uniqueExercises(): PlanExerciseSeed[] {
  const byId = new Map<string, PlanExerciseSeed>();
  for (const day of BACK_SAFE_DAYS) {
    for (const slot of day.slots) if (!byId.has(slot.id)) byId.set(slot.id, slot);
  }
  for (const extra of GENTLE_EXERCISES) if (!byId.has(extra.id)) byId.set(extra.id, extra);
  return [...byId.values()];
}

export async function installBackSafePlan(client: Db): Promise<void> {
  const catalog = uniqueExercises();
  for (const exercise of catalog) {
    await client.query(
      `INSERT INTO exercises (id, name, pattern_key, pattern_label, muscles, is_cardio, measure, primary_muscles, secondary_muscles)
       VALUES ($1,$2,$3,$4,$5,false,$6,$7::text[],$8::text[])
       ON CONFLICT (id) DO UPDATE SET
         primary_muscles = EXCLUDED.primary_muscles,
         secondary_muscles = EXCLUDED.secondary_muscles`,
      [
        exercise.id,
        exercise.name,
        exercise.patternKey,
        exercise.patternLabel,
        exercise.muscles,
        exercise.measure ?? "reps",
        exercise.primary,
        exercise.secondary,
      ],
    );
  }
  for (const exercise of catalog) {
    if (!exercise.gentleId) continue;
    await client.query("UPDATE exercises SET gentle_exercise_id = $1 WHERE id = $2", [exercise.gentleId, exercise.id]);
  }
  for (const [index, day] of BACK_SAFE_DAYS.entries()) {
    await client.query(
      `INSERT INTO program_days (id, name, summary, sort_order, archived)
       VALUES ($1,$2,$3,$4,false)
       ON CONFLICT (id) DO UPDATE SET
         name = CASE
           WHEN program_days.id = 'bs2' AND program_days.name = 'Tuesday · Pull and shoulders' THEN EXCLUDED.name
           WHEN program_days.id = 'bs2' THEN program_days.name
           ELSE EXCLUDED.name
         END,
         summary = EXCLUDED.summary,
         archived = false`,
      [day.id, day.name, day.summary, index],
    );
    const existing = await client.query("SELECT COUNT(*)::int AS n FROM program_exercises WHERE day_id = $1", [day.id]);
    const count = Number((existing as { rows?: { n?: number }[] }).rows?.[0]?.n ?? 0);
    if (count > 0) continue;
    for (let slotIndex = 0; slotIndex < day.slots.length; slotIndex += 1) {
      const slot = day.slots[slotIndex];
      const homeId = slot.home ? homeExerciseId(day.id, slot.id) : null;
      if (slot.home && homeId) {
        await client.query(
          `INSERT INTO exercises (id, name, pattern_key, pattern_label, muscles, is_cardio, measure, primary_muscles, secondary_muscles)
           VALUES ($1,$2,$3,$4,$5,false,$6,$7::text[],$8::text[])
           ON CONFLICT (id) DO NOTHING`,
          [homeId, slot.home.name, slot.patternKey, slot.patternLabel, slot.muscles, slot.home.measure ?? "reps", slot.primary, slot.secondary],
        );
      }
      await client.query(
        `INSERT INTO program_exercises (
           day_id, exercise_id, sort_order, sets, reps_label, rep_count, rep_top, measure, per_side, notes, is_cardio,
           superset_group, superset_order, home_exercise_id, home_sets, home_reps_label, home_rep_count, home_per_side, home_notes, home_measure, home_is_cardio
         ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,false,$11,$12,$13,$14,$15,$16,$17,$18,$19,false)`,
        [
          day.id,
          slot.id,
          slotIndex,
          slot.sets,
          slot.repsLabel,
          slot.repCount,
          slot.repTop,
          slot.measure ?? "reps",
          Boolean(slot.perSide),
          slot.notes ?? null,
          slot.supersetGroup ?? null,
          slot.supersetOrder ?? null,
          homeId,
          slot.home?.sets ?? null,
          slot.home?.repsLabel ?? null,
          slot.home?.repCount ?? null,
          slot.home ? Boolean(slot.home.perSide) : null,
          slot.home?.detail ?? null,
          slot.home?.measure ?? null,
        ],
      );
    }
  }
  await client.query("UPDATE exercises SET spine_load = true WHERE id = ANY($1::text[])", [SPINE_LOAD_IDS]);
  await client.query("UPDATE exercises SET back_friendly = false WHERE id = ANY($1::text[])", [LESS_BACK_FRIENDLY_IDS]);
  await client.query(
    "UPDATE exercises SET gentle_exercise_id = 'bird-dog' WHERE id = 'suitcase-carry' AND gentle_exercise_id IS NULL",
  );
  await client.query("UPDATE program_days SET archived = true WHERE id = ANY($1::text[])", [OLD_PROGRAM_DAY_IDS]);
  for (const target of DEFAULT_MUSCLE_TARGETS) {
    await client.query(
      `INSERT INTO muscle_targets (muscle, min_sets, max_sets) VALUES ($1,$2,$3)
       ON CONFLICT (muscle) DO NOTHING`,
      [target.muscle, target.minSets, target.maxSets],
    );
  }
}
