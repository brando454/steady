import { Router, type Request, type Response } from "express";
import { rateLimit } from "../auth";
import { HttpError, cleanText, readDate } from "../util";
import { isSteadyReadOnlyClient, steadyScopedHash, steadyOrigin } from "./oauth";
import { type ExerciseWrite, type GoalsUpdate, type SetWrite, type SteadyStore, type WorkoutWrite } from "./store";
import type { SteadyDeps } from "./oauth";
import { civilDate, weekStartCivil } from "../../shared/time";
import type { MobilityRepo } from "../mobility/repo";
import * as mobility from "../mobility/service";

const PROTOCOL = "2025-03-26";
const SUPPORTED = new Set(["2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"]);

const SET_SCHEMA = {
  type: "object",
  properties: {
    weightLb: { type: "number" },
    reps: { type: "number" },
    durationSec: { type: "number" },
    note: { type: "string", description: "Set note. Steady has no separate RPE column; put RPE here, or send rpe and it is stored as the note." },
    rpe: { type: "number" },
  },
};

const EXERCISE_SCHEMA = {
  type: "object",
  properties: {
    exerciseId: { type: "string" },
    notes: { type: "string" },
    sets: { type: "array", items: SET_SCHEMA },
  },
  required: ["exerciseId", "sets"],
};

const TOOLS = [
  { name: "list_workouts", description: "Workouts on one date or an inclusive range. Soft-deleted workouts are omitted.", inputSchema: { type: "object", properties: { date: { type: "string" }, start: { type: "string" }, end: { type: "string" } } } },
  { name: "get_workout", description: "One workout with exercises and sets.", inputSchema: { type: "object", properties: { id: { type: "string" } }, required: ["id"] } },
  { name: "log_workout", description: "Log a finished workout. Sets use weightLb and reps. Cardio uses durationSec. Notes hold RPE when you have one.", inputSchema: { type: "object", properties: { date: { type: "string" }, time: { type: "string" }, name: { type: "string" }, dayId: { type: "string" }, exercises: { type: "array", items: EXERCISE_SCHEMA } }, required: ["date", "name", "exercises"] } },
  { name: "edit_workout", description: "Change a workout. Send exercises to replace the whole exercise and set list. Omit exercises to leave them.", inputSchema: { type: "object", properties: { id: { type: "string" }, date: { type: "string" }, time: { type: "string" }, name: { type: "string" }, dayId: { type: ["string", "null"] }, exercises: { type: "array", items: EXERCISE_SCHEMA } }, required: ["id"] } },
  { name: "delete_workout", description: "Soft-delete a workout for 30 days. It leaves lists until restored.", inputSchema: { type: "object", properties: { id: { type: "string" } }, required: ["id"] } },
  { name: "restore_workout", description: "Restore a soft-deleted workout.", inputSchema: { type: "object", properties: { id: { type: "string" } }, required: ["id"] } },
  { name: "list_deleted_workouts", description: "Workouts deleted in the last 30 days.", inputSchema: { type: "object", properties: {} } },
  { name: "list_exercises", description: "The exercise catalog.", inputSchema: { type: "object", properties: {} } },
  { name: "get_plan", description: "The planned program for the week of a date, plus workouts already logged that day. Each exercise includes the same target sets, weight, and reps a new session would prefill, and homeAlternate when a home version is stored.", inputSchema: { type: "object", properties: { date: { type: "string" } }, required: ["date"] } },
  { name: "update_home_alternates", description: "Set or clear the home version of planned exercises. Each update needs dayId and exerciseId. Send name, sets, repsLabel, repCount, perSide, and detail. clear: true removes that home version. Does not change the gym plan.", inputSchema: { type: "object", properties: { updates: { type: "array" } }, required: ["updates"] } },
  { name: "get_next_workout", description: "Targets for the next planned workout: sets, weight, and reps, matching the iOS session fields, plus last time. Optional date; defaults to today in America/Boise.", inputSchema: { type: "object", properties: { date: { type: "string" } } } },
  { name: "log_weight", description: "Log body weight in pounds for a date. A second log on the same date replaces it.", inputSchema: { type: "object", properties: { date: { type: "string" }, weightLb: { type: "number" }, unit: { type: "string" }, note: { type: "string" } }, required: ["date", "weightLb"] } },
  { name: "list_weights", description: "Weigh-ins in a date range, plus the 7-day average, change, and hint Steady already uses.", inputSchema: { type: "object", properties: { start: { type: "string" }, end: { type: "string" } }, required: ["start", "end"] } },
  { name: "edit_weight", description: "Change a weigh-in by id.", inputSchema: { type: "object", properties: { id: { type: "string" }, date: { type: "string" }, weightLb: { type: "number" }, note: { type: ["string", "null"] } }, required: ["id"] } },
  { name: "delete_weight", description: "Delete a weigh-in.", inputSchema: { type: "object", properties: { id: { type: "string" } }, required: ["id"] } },
  { name: "get_mobility_plan", description: "Today's Move menu. Each item has completion done or not_done, sessionId, completedAt, and loggedMoves when a break was logged. dayNote is that date's note.", inputSchema: { type: "object", properties: { date: { type: "string" } } } },
  { name: "list_mobility", description: "Logged mobility sessions in a date range.", inputSchema: { type: "object", properties: { date: { type: "string" }, start: { type: "string" }, end: { type: "string" } } } },
  { name: "log_mobility", description: "Log a mobility break or evening routine. routine is back_core, hips, swings, upper_back, evening_hips, or evening_upper. Omit moves for a quick log of the catalog targets.", inputSchema: { type: "object", properties: { date: { type: "string" }, routine: { type: "string" }, note: { type: "string" }, quick: { type: "boolean" }, moves: { type: "array" } }, required: ["routine"] } },
  { name: "edit_mobility", description: "Change a mobility session date, note, or moves.", inputSchema: { type: "object", properties: { id: { type: "string" }, date: { type: "string" }, note: { type: ["string", "null"] }, moves: { type: "array" } }, required: ["id"] } },
  { name: "delete_mobility", description: "Soft-delete a mobility session for 30 days. It leaves lists until restored.", inputSchema: { type: "object", properties: { id: { type: "string" } }, required: ["id"] } },
  { name: "restore_mobility", description: "Restore a soft-deleted mobility session.", inputSchema: { type: "object", properties: { id: { type: "string" } }, required: ["id"] } },
  { name: "list_deleted_mobility", description: "Mobility sessions deleted in the last 30 days.", inputSchema: { type: "object", properties: {} } },
  { name: "get_mobility_catalog", description: "The editable Move catalog: routines, moves, doses, midday order, and the evening schedule.", inputSchema: { type: "object", properties: {} } },
  { name: "update_mobility_routine", description: "Change a routine. Send moves to replace its move list, in order. Omit moves to leave them. Doses are sets, targetReps, durationSec, perSide, weightLb, restSec, and maxSets for swing progression.", inputSchema: { type: "object", properties: { id: { type: "string" }, title: { type: "string" }, kind: { type: "string" }, detail: { type: "string" }, midday: { type: "boolean" }, sortOrder: { type: "number" }, moves: { type: "array" } }, required: ["id"] } },
  { name: "set_mobility_schedule", description: "Set the evening schedule and the midday break menu. evening is seven entries, Sunday through Saturday, each a routine id or null. midday is routine ids in menu order.", inputSchema: { type: "object", properties: { evening: {}, midday: { type: "array", items: { type: "string" } } } } },
  { name: "get_goals", description: "Brandon's written fitness goals and the weight goal in pounds. nutritionTargets, when present, is a read-only copy of the single abbl target row and is not stored in Steady.", inputSchema: { type: "object", properties: {} } },
  { name: "update_goals", description: "Add, edit, or remove written goals, and set the weight goal in pounds. weightGoalLb updates the same goal the app uses. Send add, edit, and remove arrays. Omit a field to leave it.", inputSchema: { type: "object", properties: { weightGoalLb: { type: "number" }, add: { type: "array" }, edit: { type: "array" }, remove: { type: "array", items: { type: "string" } } } } },
  { name: "get_day", description: "One civil date: the day note, written goals, logged workouts with completion, and the mobility menu with each item done or not done, including the session id, time, and logged values.", inputSchema: { type: "object", properties: { date: { type: "string" } }, required: ["date"] } },
  { name: "get_day_notes", description: "Day notes for one date or an inclusive range. A missing day has no note.", inputSchema: { type: "object", properties: { date: { type: "string" }, start: { type: "string" }, end: { type: "string" } } } },
  { name: "set_day_note", description: "Write or replace the note for one date, such as how the back felt. Send an empty note to clear it. The note is not sent to Nightscout, Loop, or HealthKit.", inputSchema: { type: "object", properties: { date: { type: "string" }, note: { type: ["string", "null"] } }, required: ["date"] } },
  { name: "get_coverage", description: "Weekly working sets per muscle group. Primary muscles count as 1, secondary as 0.5. behind is true when sets are under the minimum target. daysSince is days since that group was last trained. Pass sessionId to include sessionSets logged in that workout. catchups are the open suggestions to add a set or two onto the next session.", inputSchema: { type: "object", properties: { date: { type: "string" }, sessionId: { type: "string" } } } },
  { name: "get_catchups", description: "Open catch-up suggestions for muscle groups behind their weekly target. Each one is 1 or 2 sets on the next scheduled workout. Nothing is added until it is accepted in the app.", inputSchema: { type: "object", properties: { date: { type: "string" } } } },
  { name: "update_muscle_tags", description: "Set the primary and secondary muscle groups on one exercise. Muscles are quads, glutes, hamstrings, chest, upper_back, shoulders, biceps, triceps, core, calves. Does not change logged history.", inputSchema: { type: "object", properties: { exerciseId: { type: "string" }, primary: { type: "array", items: { type: "string" } }, secondary: { type: "array", items: { type: "string" } } }, required: ["exerciseId", "primary"] } },
  { name: "update_muscle_target", description: "Set the weekly set target for one muscle group. minSets is the low end, maxSets the high end.", inputSchema: { type: "object", properties: { muscle: { type: "string" }, minSets: { type: "number" }, maxSets: { type: "number" } }, required: ["muscle", "minSets", "maxSets"] } },
  { name: "get_exercise_settings", description: "Machine setup notes for one exercise, or every exercise that has any. Fields are seat, pad, handle, pin, and note. They belong to the exercise, so a swap shows the new exercise's settings.", inputSchema: { type: "object", properties: { exerciseId: { type: "string" } } } },
  { name: "update_exercise_settings", description: "Set machine setup notes on one exercise. Send seat, pad, handle, pin, or note. Omit a field to leave it. Send null or an empty string to clear it. These are not tied to a session.", inputSchema: { type: "object", properties: { exerciseId: { type: "string" }, seat: { type: ["string", "null"] }, pad: { type: ["string", "null"] }, handle: { type: ["string", "null"] }, pin: { type: ["string", "null"] }, note: { type: ["string", "null"] } }, required: ["exerciseId"] } },
  { name: "set_weekly_goal", description: "Set how many completed workouts make the week a win. Default is 3 of the 4 planned days. Quick workouts and home workouts count. Move breaks do not.", inputSchema: { type: "object", properties: { target: { type: "number" } }, required: ["target"] } },
  { name: "get_back_trend", description: "Back feel (usual, tight, or hurting) for completed workouts over recent weeks, with the exercises in each session and the one before it. text is a plain summary.", inputSchema: { type: "object", properties: { weeks: { type: "number" } } } },
  { name: "get_deload_status", description: "Whether this week is a lighter week. Sets drop by about a third, weights hold, and catch-up offers are hidden. suggestion is present when several hurting sessions could start the lighter week early.", inputSchema: { type: "object", properties: { date: { type: "string" } } } },
  { name: "set_deload_schedule", description: "Set how often a lighter week happens. every is the week number, default 6. 0 turns lighter weeks off. postpone moves the current lighter week to next week. skip drops this lighter week without moving it.", inputSchema: { type: "object", properties: { every: { type: "number" }, postpone: { type: "boolean" }, skip: { type: "boolean" }, date: { type: "string" } } } },
];

function sendRpc(req: Request, res: Response, body: unknown, status = 200) {
  const accept = req.get("accept") ?? "";
  if (accept.includes("text/event-stream") && !accept.includes("application/json")) {
    res.status(status).set("Content-Type", "text/event-stream").set("Cache-Control", "no-cache");
    res.write(`event: message\ndata: ${JSON.stringify(body)}\n\n`);
    res.end();
    return;
  }
  res.status(status).json(body);
}

function rangeOf(args: Record<string, unknown>): { start: string; end: string } {
  const hasDate = typeof args.date === "string" && args.date !== "";
  const hasRange = (typeof args.start === "string" && args.start !== "") || (typeof args.end === "string" && args.end !== "");
  if (hasDate === hasRange) throw new HttpError(400, "Send a date or a start and end");
  const start = readDate(hasDate ? args.date : args.start);
  const end = readDate(hasDate ? args.date : args.end);
  if (start > end) throw new HttpError(400, "Pick a date");
  const days = Math.round((Date.parse(`${end}T00:00:00Z`) - Date.parse(`${start}T00:00:00Z`)) / 86_400_000);
  if (days > 366) throw new HttpError(400, "Pick a shorter range");
  return { start, end };
}

function optionalText(value: unknown, field: string, max: number): string | null {
  if (value == null || value === "") return null;
  const text = cleanText(value, field, max, false);
  return text || null;
}

function numberOrNull(value: unknown, field: string, max: number): number | null {
  if (value == null || value === "") return null;
  const number = typeof value === "number" ? value : Number(value);
  if (!Number.isFinite(number) || number < 0 || number > max) throw new HttpError(400, `${field} looks off`);
  return Math.round(number * 10) / 10;
}

function readSet(value: unknown, isCardio: boolean): SetWrite {
  if (!value || typeof value !== "object") throw new HttpError(400, "Set looks off");
  const row = value as Record<string, unknown>;
  let note = optionalText(row.note, "Note", 500);
  if (row.rpe != null && row.rpe !== "") {
    const rpe = numberOrNull(row.rpe, "RPE", 10);
    if (rpe != null && rpe < 1) throw new HttpError(400, "RPE looks off");
    if (!note && rpe != null) note = `RPE ${rpe}`;
  }
  const set = {
    weightLb: numberOrNull(row.weightLb, "Weight", 2000),
    reps: numberOrNull(row.reps, "Reps", 500),
    durationSec: numberOrNull(row.durationSec, "Duration", 8 * 60 * 60),
    note,
  };
  if (isCardio) {
    if (set.durationSec == null || set.durationSec <= 0) throw new HttpError(400, "Enter the minutes as durationSec");
  } else if (set.weightLb == null || set.reps == null || set.reps <= 0) {
    throw new HttpError(400, "Enter the weight and reps");
  }
  return set;
}

function readExercises(value: unknown, cardio: Set<string>): ExerciseWrite[] {
  if (!Array.isArray(value) || value.length < 1 || value.length > 40) throw new HttpError(400, "Add at least one exercise");
  return value.map((item) => {
    if (!item || typeof item !== "object") throw new HttpError(400, "Exercise looks off");
    const row = item as Record<string, unknown>;
    const exerciseId = typeof row.exerciseId === "string" ? row.exerciseId.trim() : "";
    if (!exerciseId || exerciseId.length > 80) throw new HttpError(400, "Exercise looks off");
    const sets = Array.isArray(row.sets) ? row.sets : null;
    if (!sets || sets.length < 1 || sets.length > 30) throw new HttpError(400, "Add at least one set");
    return { exerciseId, notes: optionalText(row.notes, "Notes", 500), sets: sets.map((set) => readSet(set, cardio.has(exerciseId))) };
  });
}

function readTime(value: unknown): string {
  if (value == null || value === "") return "12:00";
  if (typeof value !== "string" || !/^([01]\d|2[0-3]):[0-5]\d$/.test(value)) throw new HttpError(400, "Pick a time");
  return value;
}

async function loggedWorkouts(store: SteadyStore, date: string) {
  const summaries = await store.listWorkouts(date, date);
  const full = await Promise.all(summaries.map((item) => store.getWorkout(item.id)));
  return full.flatMap((workout) =>
    workout
      ? [{
          id: workout.id,
          name: workout.name,
          dayId: workout.dayId,
          status: workout.completedAt ? ("done" as const) : ("in_progress" as const),
          startedAt: workout.startedAt,
          completedAt: workout.completedAt,
          exercises: workout.exercises.map((exercise) => ({
            name: exercise.name,
            sets: exercise.sets.map((set) => ({ weightLb: set.weightLb, reps: set.reps, durationSec: set.durationSec })),
          })),
        }]
      : [],
  );
}

function goalsUpdate(args: Record<string, unknown>): GoalsUpdate {
  const update: GoalsUpdate = {};
  if (args.weightGoalLb != null && args.weightGoalLb !== "") {
    const weight = numberOrNull(args.weightGoalLb, "Weight goal", 600);
    if (weight == null || weight < 50) throw new HttpError(400, "Weight goal looks off");
    update.weightGoalLb = weight;
  }
  if (args.add != null) {
    if (!Array.isArray(args.add)) throw new HttpError(400, "Add a list of goals");
    update.add = args.add.map((item) => {
      const goal = item as Record<string, unknown>;
      return {
        text: cleanText(goal.text, "Goal", 500),
        category: optionalText(goal.category, "Category", 40),
        target: optionalText(goal.target, "Target", 80),
      };
    });
  }
  if (args.edit != null) {
    if (!Array.isArray(args.edit)) throw new HttpError(400, "Edit a list of goals");
    update.edit = args.edit.map((item) => {
      const goal = item as Record<string, unknown>;
      const id = typeof goal.id === "string" ? goal.id : "";
      if (!id) throw new HttpError(400, "Goal not found");
      const patch: NonNullable<GoalsUpdate["edit"]>[number] = { id };
      if (goal.text != null) patch.text = cleanText(goal.text, "Goal", 500);
      if (goal.category !== undefined) patch.category = optionalText(goal.category, "Category", 40);
      if (goal.target !== undefined) patch.target = optionalText(goal.target, "Target", 80);
      return patch;
    });
  }
  if (args.remove != null) {
    if (!Array.isArray(args.remove)) throw new HttpError(400, "Remove a list of goal ids");
    update.remove = args.remove.map((id) => {
      if (typeof id !== "string" || !id) throw new HttpError(400, "Goal not found");
      return id;
    });
  }
  if (update.weightGoalLb == null && !update.add && !update.edit && !update.remove) throw new HttpError(400, "Send a weight goal or a goal change");
  return update;
}

const READ_ONLY_NAMES = new Set(["list_workouts", "get_workout", "list_exercises", "list_weights", "list_mobility"]);
const READ_ONLY_TOOLS = TOOLS.filter(tool => READ_ONLY_NAMES.has(tool.name)).map(tool => ({
  ...tool, annotations: { readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false },
}));
async function callTool(store: SteadyStore, plan: MobilityRepo, client: string, name: string, args: Record<string, unknown>, now: Date, readOnly: boolean) {
  if (readOnly && !READ_ONLY_NAMES.has(name)) throw new HttpError(403, "This connection is read-only");
  if (!readOnly) { await store.purgeDeletedWorkouts(now); await plan.purgeDeleted(now); }
  if (name === "list_exercises") return { exercises: await store.listExercises() };
  if (name === "list_workouts") {
    const range = rangeOf(args);
    return { ...range, workouts: await store.listWorkouts(range.start, range.end) };
  }
  if (name === "get_workout") {
    const id = typeof args.id === "string" ? args.id : "";
    const workout = id ? await store.getWorkout(id) : null;
    if (!workout) throw new HttpError(404, "Workout not found");
    return { workout };
  }
  if (name === "get_plan") {
    const date = readDate(args.date);
    const [days, workouts, goals, notes] = await Promise.all([
      store.plan(),
      loggedWorkouts(store, date),
      store.getGoals(),
      store.dayNotes(date, date),
    ]);
    return {
      date,
      weekStart: weekStartCivil(date),
      dayNote: notes[0]?.note ?? null,
      goals,
      days: days.map((day) => {
        const match = workouts.find((workout) => workout.dayId === day.id);
        return {
          ...day,
          completion: match
            ? { status: match.status, sessionId: match.id, startedAt: match.startedAt, completedAt: match.completedAt, exercises: match.exercises }
            : { status: "not_done" as const, sessionId: null, startedAt: null, completedAt: null, exercises: [] },
        };
      }),
      workouts,
    };
  }
  if (name === "get_coverage" || name === "get_catchups") {
    const { getCoverage } = await import("../data");
    const coverage = await getCoverage(
      typeof args.date === "string" && args.date ? args.date : civilDate(now),
      name === "get_coverage" && typeof args.sessionId === "string" ? args.sessionId : undefined,
    );
    if (name === "get_catchups") return { weekStart: coverage.weekStart, catchups: coverage.catchups };
    return coverage;
  }
  if (name === "update_muscle_tags") {
    const { updateMuscleTags } = await import("../data");
    const updated = await updateMuscleTags(cleanText(args.exerciseId, "Exercise", 80), args.primary, args.secondary);
    await store.insertAudit({ action: "update_muscle_tags", targetKind: "plan", targetId: updated.id, clientName: client }, now);
    return updated;
  }
  if (name === "get_exercise_settings" || name === "update_exercise_settings" || name === "set_weekly_goal" || name === "get_back_trend" || name === "get_deload_status" || name === "set_deload_schedule") {
    const plan = await import("../weekplan");
    const date = typeof args.date === "string" && args.date ? args.date : undefined;
    if (name === "get_exercise_settings") return plan.getExerciseSettings(typeof args.exerciseId === "string" && args.exerciseId ? args.exerciseId : undefined);
    if (name === "update_exercise_settings") {
      const exerciseId = cleanText(args.exerciseId, "Exercise", 80);
      const settings = await plan.updateExerciseSettings(exerciseId, args);
      await store.insertAudit({ action: "update_exercise_settings", targetKind: "plan", targetId: exerciseId, clientName: client }, now);
      return { settings };
    }
    if (name === "set_weekly_goal") {
      const target = numberOrNull(args.target, "Goal", 7);
      if (target == null) throw new HttpError(400, "Send a weekly goal");
      const saved = await plan.setWeeklyGoal(target);
      await store.insertAudit({ action: "set_weekly_goal", targetKind: "plan", targetId: null, clientName: client }, now);
      return saved;
    }
    if (name === "get_back_trend") return plan.backTrend(typeof args.weeks === "number" ? args.weeks : 12);
    if (name === "get_deload_status") return plan.deloadStatus(date);
    if (args.postpone === true && args.skip === true) throw new HttpError(400, "Postpone or skip, not both");
    if (typeof args.every === "number") await plan.setDeloadEvery(args.every);
    let status = await plan.deloadStatus(date);
    if (args.postpone === true) status = await plan.postponeDeload(date);
    if (args.skip === true) status = await plan.skipDeload(date);
    if (typeof args.every === "number" || args.postpone === true || args.skip === true) {
      await store.insertAudit({ action: "set_deload_schedule", targetKind: "plan", targetId: null, clientName: client }, now);
    }
    return status;
  }
  if (name === "update_muscle_target") {
    const { updateMuscleTarget } = await import("../data");
    const minSets = numberOrNull(args.minSets, "Minimum", 40);
    const maxSets = numberOrNull(args.maxSets, "Maximum", 40);
    if (minSets == null || maxSets == null) throw new HttpError(400, "Those targets look off");
    const updated = await updateMuscleTarget(cleanText(args.muscle, "Muscle", 40), minSets, maxSets);
    await store.insertAudit({ action: "update_muscle_target", targetKind: "plan", targetId: updated.muscle, clientName: client }, now);
    return updated;
  }
  if (name === "update_home_alternates") {
    const raw = Array.isArray(args.updates) ? args.updates : [];
    const updates = raw.map((item) => {
      if (!item || typeof item !== "object") throw new HttpError(400, "Send a home alternate");
      const row = item as Record<string, unknown>;
      const dayId = cleanText(row.dayId, "Day", 80);
      const exerciseId = cleanText(row.exerciseId, "Exercise", 80);
      if (row.clear === true) return { dayId, exerciseId, clear: true };
      const sets = row.sets == null ? undefined : numberOrNull(row.sets, "Sets", 20);
      const repCount = row.repCount == null ? undefined : numberOrNull(row.repCount, "Reps", 500);
      return {
        dayId,
        exerciseId,
        name: cleanText(row.name, "Name", 80),
        sets: sets ?? undefined,
        repsLabel: row.repsLabel == null ? undefined : cleanText(row.repsLabel, "Reps", 40),
        repCount: repCount ?? undefined,
        perSide: row.perSide === true,
        detail: optionalText(row.detail, "Detail", 500),
      };
    });
    const days = await store.updateHomeAlternates(updates);
    await store.insertAudit({ action: "update_home_alternates", targetKind: "plan", targetId: null, clientName: client }, now);
    return { days };
  }
  if (name === "get_next_workout") {
    const date = args.date == null || args.date === "" ? civilDate(now) : readDate(args.date);
    const workout = await store.nextWorkout(date);
    if (!workout) throw new HttpError(404, "No workout is planned");
    const loggedToday = await loggedWorkouts(store, date);
    return { workout, loggedToday };
  }
  if (name === "log_workout" || name === "edit_workout") {
    const catalog = await store.listExercises();
    const cardio = new Set(catalog.filter((exercise) => exercise.isCardio).map((exercise) => exercise.id));
    const exercises = args.exercises == null ? undefined : readExercises(args.exercises, cardio);
    if (name === "log_workout") {
      if (!exercises) throw new HttpError(400, "Add at least one exercise");
      const workout = await store.logWorkout(
        {
          name: cleanText(args.name, "Name", 80),
          date: readDate(args.date),
          time: readTime(args.time),
          dayId: args.dayId == null || args.dayId === "" ? null : cleanText(args.dayId, "Day", 80),
          exercises,
        },
        client,
        now,
      );
      await store.insertAudit({ action: "log_workout", targetKind: "workout", targetId: workout.id, clientName: client }, now);
      return { workout };
    }
    const id = typeof args.id === "string" ? args.id : "";
    const patch: Partial<WorkoutWrite> = {};
    if (args.name != null) patch.name = cleanText(args.name, "Name", 80);
    if (args.date != null && args.date !== "") patch.date = readDate(args.date);
    if (args.time != null && args.time !== "") patch.time = readTime(args.time);
    if (args.dayId === null) patch.dayId = null;
    else if (typeof args.dayId === "string" && args.dayId) patch.dayId = cleanText(args.dayId, "Day", 80);
    if (exercises) patch.exercises = exercises;
    const workout = id ? await store.editWorkout(id, patch, client, now) : null;
    if (!workout) throw new HttpError(404, "Workout not found");
    await store.insertAudit({ action: "edit_workout", targetKind: "workout", targetId: workout.id, clientName: client }, now);
    return { workout };
  }
  if (name === "delete_workout") {
    const id = typeof args.id === "string" ? args.id : "";
    if (!id || !(await store.deleteWorkout(id, now))) throw new HttpError(404, "Workout not found");
    await store.insertAudit({ action: "delete_workout", targetKind: "workout", targetId: id, clientName: client }, now);
    return { ok: true, id };
  }
  if (name === "restore_workout") {
    const id = typeof args.id === "string" ? args.id : "";
    const workout = id ? await store.restoreWorkout(id) : null;
    if (!workout) throw new HttpError(404, "Workout not found");
    await store.insertAudit({ action: "restore_workout", targetKind: "workout", targetId: id, clientName: client }, now);
    return { workout };
  }
  if (name === "list_deleted_workouts") return { workouts: await store.listDeletedWorkouts() };
  if (name === "log_weight") {
    if (args.unit != null && args.unit !== "" && args.unit !== "lb") throw new HttpError(400, "Weight is stored in lb");
    const weightLb = numberOrNull(args.weightLb, "Weight", 600);
    if (weightLb == null || weightLb < 50) throw new HttpError(400, "Weight looks off");
    const entry = await store.logWeight({ date: readDate(args.date), weightLb, note: optionalText(args.note, "Note", 500) }, client, now);
    await store.insertAudit({ action: "log_weight", targetKind: "weight", targetId: entry.id, clientName: client }, now);
    return { weight: entry };
  }
  if (name === "list_weights") {
    const range = rangeOf(args);
    return store.listWeights(range.start, range.end);
  }
  if (name === "edit_weight") {
    const id = typeof args.id === "string" ? args.id : "";
    const patch: { date?: string; weightLb?: number; note?: string | null } = {};
    if (args.date != null && args.date !== "") patch.date = readDate(args.date);
    if (args.weightLb != null) {
      const weightLb = numberOrNull(args.weightLb, "Weight", 600);
      if (weightLb == null || weightLb < 50) throw new HttpError(400, "Weight looks off");
      patch.weightLb = weightLb;
    }
    if (args.note !== undefined) patch.note = optionalText(args.note, "Note", 500);
    const weight = id ? await store.editWeight(id, patch, client) : null;
    if (!weight) throw new HttpError(404, "Weigh-in not found");
    await store.insertAudit({ action: "edit_weight", targetKind: "weight", targetId: weight.id, clientName: client }, now);
    return { weight };
  }
  if (name === "delete_weight") {
    const id = typeof args.id === "string" ? args.id : "";
    if (!id || !(await store.deleteWeight(id))) throw new HttpError(404, "Weigh-in not found");
    await store.insertAudit({ action: "delete_weight", targetKind: "weight", targetId: id, clientName: client }, now);
    return { ok: true, id };
  }
  if (name === "get_mobility_plan") {
    const date = args.date == null || args.date === "" ? civilDate(now) : readDate(args.date);
    const menu = await mobility.day(plan, date);
    const notes = await store.dayNotes(date, date);
    return { ...menu, dayNote: notes[0]?.note ?? null };
  }
  if (name === "get_goals") return store.getGoals();
  if (name === "update_goals") {
    const goals = await store.updateGoals(goalsUpdate(args), now);
    await store.insertAudit({ action: "update_goals", targetKind: "goal", targetId: null, clientName: client }, now);
    return goals;
  }
  if (name === "get_day") {
    const date = readDate(args.date);
    const [menu, workouts, goals, notes] = await Promise.all([
      mobility.day(plan, date),
      loggedWorkouts(store, date),
      store.getGoals(),
      store.dayNotes(date, date),
    ]);
    return { date, dayNote: notes[0]?.note ?? null, goals, mobility: menu, workouts };
  }
  if (name === "get_day_notes") {
    const range = rangeOf(args);
    return { ...range, notes: await store.dayNotes(range.start, range.end) };
  }
  if (name === "set_day_note") {
    const date = readDate(args.date);
    const note = args.note == null || args.note === "" ? null : cleanText(args.note, "Note", 500);
    const saved = await store.setDayNote(date, note, now);
    await store.insertAudit({ action: "set_day_note", targetKind: "note", targetId: null, clientName: client }, now);
    return saved;
  }
  if (name === "list_mobility") {
    const range = rangeOf(args);
    return { sessions: await mobility.list(plan, range.start, range.end) };
  }
  if (name === "log_mobility") {
    const routine = typeof args.routine === "string" ? args.routine : "";
    if (!routine) throw new HttpError(400, "Unknown routine");
    const session = await mobility.log(plan, { ...args, routine, date: args.date == null || args.date === "" ? civilDate(now) : readDate(args.date) }, { kind: "ai", client });
    await store.insertAudit({ action: "log_mobility", targetKind: "mobility", targetId: session.id, clientName: client }, now);
    return { session };
  }
  if (name === "edit_mobility") {
    const id = typeof args.id === "string" ? args.id : "";
    if (!id) throw new HttpError(404, "Session not found");
    const session = await mobility.edit(plan, id, args);
    await store.insertAudit({ action: "edit_mobility", targetKind: "mobility", targetId: id, clientName: client }, now);
    return { session };
  }
  if (name === "delete_mobility") {
    const id = typeof args.id === "string" ? args.id : "";
    if (!id) throw new HttpError(404, "Session not found");
    await mobility.remove(plan, id, now);
    await store.insertAudit({ action: "delete_mobility", targetKind: "mobility", targetId: id, clientName: client }, now);
    return { ok: true, id };
  }
  if (name === "restore_mobility") {
    const id = typeof args.id === "string" ? args.id : "";
    if (!id) throw new HttpError(404, "Session not found");
    const session = await mobility.restore(plan, id, now);
    await store.insertAudit({ action: "restore_mobility", targetKind: "mobility", targetId: id, clientName: client }, now);
    return { session };
  }
  if (name === "list_deleted_mobility") return { sessions: await mobility.listDeleted(plan, now) };
  if (name === "get_mobility_catalog") return mobility.catalog(plan);
  if (name === "update_mobility_routine") {
    const id = typeof args.id === "string" ? args.id : "";
    if (!id) throw new HttpError(400, "Unknown routine");
    const routine = await mobility.updateRoutine(plan, id, args);
    await store.insertAudit({ action: "update_mobility_routine", targetKind: "mobility", targetId: null, clientName: client }, now);
    return { routine };
  }
  if (name === "set_mobility_schedule") {
    const saved = await mobility.setSchedule(plan, args);
    await store.insertAudit({ action: "set_mobility_schedule", targetKind: "mobility", targetId: null, clientName: client }, now);
    return { evening: saved.evening, midday: saved.midday };
  }
  throw new HttpError(400, "Unknown tool");
}

// Shared with the combined gateway; every call still traverses the read-only allowlist.
export const steadyReadOnlyTools = READ_ONLY_TOOLS;
export function callSteadyReadOnlyTool(deps: SteadyDeps, client: string, name: string, args: Record<string, unknown>, now: Date) {
  return callTool(deps.store, deps.mobility, client, name, args, now, true);
}

export function createSteadyMcpRouter(deps: SteadyDeps, readOnly = false): Router {
  const store = deps.store;
  const plan = deps.mobility;
  const now = deps.now ?? (() => new Date());
  const router = Router();
  router.use((req, res, next) => {
    res.set("Access-Control-Allow-Origin", "*");
    res.set("Access-Control-Allow-Headers", "Authorization, Content-Type, Accept, MCP-Protocol-Version, Mcp-Session-Id");
    res.set("Access-Control-Expose-Headers", "WWW-Authenticate");
    if (req.method === "OPTIONS") {
      res.set("Access-Control-Allow-Methods", "POST, OPTIONS");
      res.status(204).end();
      return;
    }
    next();
  });
  router.post("/", (req, res, next) => {
    void (async () => {
      const clock = now();
      const origin = steadyOrigin(req);
      if (readOnly) res.set("Cache-Control", "no-store");
      const unauthorized = () => {
        res.set("WWW-Authenticate", `Bearer resource_metadata="${origin}/.well-known/oauth-protected-resource/api/steady/${readOnly ? "mcp-readonly" : "mcp"}` + `"`);
        res.status(401).json({ error: "Sign in required" });
      };
      const version = req.get("mcp-protocol-version");
      if (version && !SUPPORTED.has(version)) {
        res.status(400).json({ error: "Unsupported MCP protocol version" });
        return;
      }
      const match = /^Bearer\s+(\S+)$/i.exec((req.get("authorization") ?? "").trim());
      const secret = match?.[1] ?? "";
      const api = secret ? await store.apiTokenForHash(steadyScopedHash(secret, readOnly), clock) : null;
      if (!api || isSteadyReadOnlyClient(api.clientId) !== readOnly || (readOnly && (api.kind !== "oauth" || !api.connectionId))) {
        if (!rateLimit(`steady-mcp-ip:${req.ip || "unknown"}`, 30, 60_000, clock.getTime())) {
          res.set("Retry-After", "60");
          res.status(429).json({ error: "Too many requests" });
          return;
        }
        unauthorized();
        return;
      }
      if (!rateLimit(`steady-mcp:${api.id}`, 60, 60_000, clock.getTime())) {
        res.set("Retry-After", "60");
        res.status(429).json({ error: "Too many requests" });
        return;
      }
      const body = req.body;
      if (!body || typeof body !== "object" || Array.isArray(body)) {
        sendRpc(req, res, { jsonrpc: "2.0", id: null, error: { code: -32600, message: "Invalid request" } }, 400);
        return;
      }
      const message = body as { jsonrpc?: unknown; id?: unknown; method?: unknown; params?: unknown };
      const id = message.id ?? null;
      if (message.jsonrpc !== "2.0" || typeof message.method !== "string") {
        sendRpc(req, res, { jsonrpc: "2.0", id, error: { code: -32600, message: "Invalid request" } }, 400);
        return;
      }
      if (id == null || message.method.startsWith("notifications/")) {
        res.status(202).end();
        return;
      }
      const protocol = version && SUPPORTED.has(version) ? version : PROTOCOL;
      if (message.method === "initialize") {
        const requested = (message.params as { protocolVersion?: string } | undefined)?.protocolVersion;
        sendRpc(req, res, {
          jsonrpc: "2.0",
          id,
          result: {
            protocolVersion: requested && SUPPORTED.has(requested) ? requested : protocol,
            capabilities: { tools: { listChanged: false } },
            serverInfo: { name: readOnly ? "steady-readonly" : "steady", version: "1.0.0" },
          },
        });
        return;
      }
      if (message.method === "ping") {
        sendRpc(req, res, { jsonrpc: "2.0", id, result: {} });
        return;
      }
      if (message.method === "tools/list") {
        sendRpc(req, res, { jsonrpc: "2.0", id, result: { tools: readOnly ? READ_ONLY_TOOLS : TOOLS } });
        return;
      }
      if (message.method === "tools/call") {
        const params = (message.params ?? {}) as { name?: unknown; arguments?: unknown };
        const tool = typeof params.name === "string" ? params.name : "";
        const args = params.arguments && typeof params.arguments === "object" && !Array.isArray(params.arguments) ? (params.arguments as Record<string, unknown>) : {};
        try {
          const structured = await callTool(store, plan, api.name.slice(0, 80), tool, args, clock, readOnly);
          sendRpc(req, res, {
            jsonrpc: "2.0",
            id,
            result: { content: [{ type: "text", text: JSON.stringify(structured) }], structuredContent: structured, isError: false },
          });
        } catch (error) {
          if (!(error instanceof HttpError)) throw error;
          sendRpc(req, res, { jsonrpc: "2.0", id, result: { content: [{ type: "text", text: error.message }], isError: true } });
        }
        return;
      }
      sendRpc(req, res, { jsonrpc: "2.0", id, error: { code: -32601, message: "Method not found" } });
    })().catch(next);
  });
  router.all("/", (_req, res) => {
    res.set("Allow", "POST");
    res.status(405).json({ error: "Method not allowed" });
  });
  return router;
}
