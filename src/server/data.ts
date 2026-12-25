import { recordedAt, replayId } from "./replay";
import { randomUUID } from "crypto";
import { aiConfigured } from "./ai";
import { pool, rows, tx, type Queryable } from "./db";
import { dayGlucose, glucoseForMeals } from "./mealGlucose";
import { mobilityDay } from "./mobility";
import { removeMealNote, retryNightscoutNotes, syncMealNote } from "./mealNotes";
import { glucoseForSession, glucoseForSessions } from "./workoutGlucose";
import { formatPerformance, prescriptionLine } from "../shared/format";
import { latestLoggedWeight, nextPlannedDay, prefillTarget } from "../shared/targets";
import { programPreview, type Groupable } from "../shared/superset";
import {
  annotatePrs,
  averageChange,
  bestSet,
  dailyTotals,
  greetingFor,
  macrosLeft,
  widgetToday,
  rampForDate,
  round1,
  sevenDayAverage,
  dayDoneLine,
  suggestedDayId,
  todayFocus,
  weekDayStatuses,
  weightHint,
  type Macros,
  type Perf,
  type Ramp,
} from "../shared/logic";
import { nearDuplicate, normalizeName, rankNames } from "../shared/match";
import { progressionHint, type ProgressionHint } from "../shared/progression";
import { coverageFromSets, DEFAULT_MUSCLE_TARGETS, isMuscleId, MUSCLE_LABELS, type CoverageGroup, type MuscleTarget } from "../shared/muscles";
import { QUICK_MENU } from "../shared/backplan";
import { planCatchups } from "../shared/catchup";
import { flareAdjustment, readBackFeel, type BackFeel } from "../shared/flare";
import { deloadSetCount } from "../shared/weekplan";
import { deloadStatus, lighterWeek, machineSettingsFor, weekGoalSummary } from "./weekplan";
import { homeExerciseId } from "../shared/home";
import {
  addDays,
  civilDate,
  eachDate,
  hourInZone,
  longCivil,
  shortCivil,
  timeLabel,
  timeValue,
  wallTimeToUtc,
  weekdayShort,
  weekStartCivil,
} from "../shared/time";
import type {
  DayDTO,
  ExerciseHistoryDTO,
  FavoriteDTO,
  FoodDayDTO,
  HomeAlternateDTO,
  HistoryItem,
  MealDTO,
  CatchupOfferDTO,
  SessionDTO,
  SessionExerciseDTO,
  SetDTO,
  SettingsDTO,
  TodayDTO,
  WidgetTodayDTO,
  ProgramDTO,
  WeekDTO,
  WeightDTO,
} from "../shared/types";
import type { WorkoutGlucose } from "../shared/workoutGlucose";
import {
  cleanText,
  cleanThumb,
  HttpError,
  optionalNumber,
  readDate,
  readNumber,
  readTime,
} from "./util";

type SettingsRow = {
  display_name: string;
  kcal_target: number;
  protein_target: number;
  carb_target: number;
  fat_target: number;
  weight_target: number;
  ramp: Ramp | string;
};

type SlotRow = {
  id: number;
  day_id: string;
  exercise_id: string;
  name: string;
  sort_order: number;
  sets: number;
  reps_label: string;
  rep_count: number;
  measure: string;
  per_side: boolean;
  notes: string | null;
  is_cardio: boolean;
  cardio_min: number | null;
  pattern_key: string;
  pattern_label: string;
  muscles: string;
  superset_group: string | null;
  superset_order: number | null;
  home_exercise_id?: string | null;
  home_name?: string | null;
  home_sets?: number | null;
  home_reps_label?: string | null;
  home_rep_count?: number | null;
  home_per_side?: boolean | null;
  home_notes?: string | null;
  home_measure?: string | null;
  home_is_cardio?: boolean | null;
  home_cardio_min?: number | null;
};

const SLOT_SQL = `SELECT pe.*, e.name, e.pattern_key, e.pattern_label, e.muscles, h.name AS home_name
  FROM program_exercises pe
  JOIN exercises e ON e.id = pe.exercise_id
  LEFT JOIN exercises h ON h.id = pe.home_exercise_id`;

function homeOf(slot: SlotRow): HomeAlternateDTO | null {
  if (!slot.home_exercise_id || !slot.home_name) return null;
  return {
    exerciseId: slot.home_exercise_id,
    name: slot.home_name,
    sets: slot.home_sets ?? slot.sets,
    repsLabel: slot.home_reps_label ?? slot.reps_label,
    repCount: slot.home_rep_count ?? slot.rep_count,
    perSide: Boolean(slot.home_per_side),
    detail: slot.home_notes ?? null,
    measure: slot.home_measure ?? slot.measure,
    isCardio: Boolean(slot.home_is_cardio),
    cardioMin: slot.home_cardio_min ?? null,
  };
}

function slotPreview(slots: SlotRow[]): Groupable[] {
  return slots.map((slot) => {
    const home = homeOf(slot);
    return {
      id: slot.id,
      name: slot.name,
      sets: slot.sets,
      repsLabel: slot.reps_label,
      isCardio: slot.is_cardio,
      notes: slot.notes,
      supersetGroup: slot.superset_group,
      supersetOrder: slot.superset_order,
      sortOrder: slot.sort_order,
      homeName: home?.name ?? null,
      homeSets: home?.sets ?? null,
      homeRepsLabel: home?.repsLabel ?? null,
      homeNotes: home?.detail ?? null,
      homeIsCardio: home?.isCardio ?? null,
    };
  });
}

function asRamp(value: Ramp | string): Ramp {
  return typeof value === "string" ? (JSON.parse(value) as Ramp) : value;
}

function num(value: unknown): number | null {
  if (value == null || value === "") return null;
  const parsed = Number(value);
  return Number.isFinite(parsed) ? parsed : null;
}

function stamp(value: Date | string | null): string | null {
  if (!value) return null;
  return value instanceof Date ? value.toISOString() : new Date(value).toISOString();
}

function dateOnly(value: string | Date): string {
  if (value instanceof Date) return value.toISOString().slice(0, 10);
  return String(value).slice(0, 10);
}

async function sampleCount(client: Queryable = pool): Promise<number> {
  const found = await rows<{ n: number }>(
    client,
    `SELECT
      (SELECT COUNT(*) FROM sessions WHERE sample) +
      (SELECT COUNT(*) FROM meals WHERE sample) +
      (SELECT COUNT(*) FROM weights WHERE sample) AS n`,
  );
  return Number(found[0]?.n ?? 0);
}

export async function getSettings(): Promise<SettingsDTO> {
  const found = await rows<SettingsRow>(pool, "SELECT * FROM settings WHERE id = 1");
  if (!found[0]) throw new Error("Settings are missing");
  const ramp = asRamp(found[0].ramp);
  const today = civilDate(new Date());
  return {
    displayName: found[0].display_name,
    calories: Number(found[0].kcal_target),
    protein: Number(found[0].protein_target),
    carbs: Number(found[0].carb_target),
    fat: Number(found[0].fat_target),
    weightLb: Number(found[0].weight_target),
    ramp,
    rampNote: rampForDate(ramp, today)?.note ?? null,
    aiConfigured: aiConfigured(),
    samples: (await sampleCount()) > 0,
  };
}

export async function saveSettings(body: Record<string, unknown>): Promise<SettingsDTO> {
  const current = await getSettings();
  const displayName = cleanText(body.displayName, "Name", 40);
  const calories = body.calories == null || body.calories === "" ? current.calories : Math.round(readNumber(body.calories, "Calories", 8000));
  const protein = body.protein == null || body.protein === "" ? current.protein : Math.round(readNumber(body.protein, "Protein", 500));
  const carbs = body.carbs == null || body.carbs === "" ? current.carbs : Math.round(readNumber(body.carbs, "Carbs", 1000));
  const fat = body.fat == null || body.fat === "" ? current.fat : Math.round(readNumber(body.fat, "Fat", 400));
  const weightLb = readNumber(body.weightLb, "Weight", 500);
  if (calories < 1000 || protein < 20 || weightLb < 80) throw new HttpError(400, "Those targets look off");
  const rampStart = weekStartCivil(readDate(body.rampStart));
  const week1 = Math.round(readNumber(body.rampWeek1, "First ramp week", 150));
  const week2 = Math.round(readNumber(body.rampWeek2, "Second ramp week", 150));
  if (week1 < 10 || week2 < 10) throw new HttpError(400, "Ramp percents should be at least 10");
  const ramp: Ramp = {
    startDate: rampStart,
    weeks: [
      { offset: 0, percent: week1 },
      { offset: 1, percent: week2 },
    ],
  };
  await pool.query(
    `UPDATE settings
     SET display_name = $1, kcal_target = $2, protein_target = $3, carb_target = $4, fat_target = $5, weight_target = $6, ramp = $7::jsonb
     WHERE id = 1`,
    [displayName, calories, protein, carbs, fat, weightLb, JSON.stringify(ramp)],
  );
  return getSettings();
}

export async function clearSamples(): Promise<void> {
  const exerciseIds = await tx(async (client) => {
    const ids = await rows<{ exercise_id: string }>(
      client,
      `SELECT DISTINCT s.exercise_id
       FROM sets s
       JOIN session_exercises sx ON sx.id = s.session_exercise_id
       JOIN sessions sess ON sess.id = sx.session_id
       WHERE sess.sample = false AND s.logged_at IS NOT NULL`,
    );
    await client.query("DELETE FROM sessions WHERE sample = true");
    await client.query("DELETE FROM meals WHERE sample = true");
    await client.query("DELETE FROM weights WHERE sample = true");
    return ids.map((row) => row.exercise_id);
  });
  for (const exerciseId of exerciseIds) await recomputePrs(pool, exerciseId);
}

function targetsOf(settings: SettingsDTO): Macros & { weightLb: number } {
  return {
    calories: settings.calories,
    protein: settings.protein,
    carbs: settings.carbs,
    fat: settings.fat,
    weightLb: settings.weightLb,
  };
}

type MealRow = {
  id: string;
  name: string;
  calories: number;
  protein: number;
  carbs: number;
  fat: number;
  note: string | null;
  photo: string | null;
  logged_at: Date;
  glucose_summary?: unknown;
};

function mealDTO(row: MealRow, withPhoto = true): MealDTO {
  const loggedAt = row.logged_at instanceof Date ? row.logged_at : new Date(row.logged_at);
  return {
    id: row.id,
    name: row.name,
    calories: Number(row.calories),
    protein: Number(row.protein),
    carbs: Number(row.carbs),
    fat: Number(row.fat),
    note: row.note,
    photo: withPhoto ? row.photo : null,
    loggedAt: loggedAt.toISOString(),
    timeLabel: timeLabel(loggedAt),
    date: civilDate(loggedAt),
  };
}

async function mealRowsOn(date: string): Promise<MealRow[]> {
  return rows<MealRow>(
    pool,
    `SELECT * FROM meals
     WHERE (logged_at AT TIME ZONE 'America/Boise')::date = $1::date
     ORDER BY logged_at`,
    [date],
  );
}

async function mealsOn(date: string, withPhoto = true): Promise<MealDTO[]> {
  const found = await mealRowsOn(date);
  return found.map((row) => mealDTO(row, withPhoto));
}

async function mealsWithGlucose(date: string, withPhoto = true): Promise<MealDTO[]> {
  const found = await mealRowsOn(date);
  const glucose = await glucoseForMeals(
    found.map((row) => ({
      id: row.id,
      loggedAt: row.logged_at instanceof Date ? row.logged_at : new Date(row.logged_at),
      stored: row.glucose_summary,
    })),
  );
  return found.map((row) => ({ ...mealDTO(row, withPhoto), glucose: glucose.get(row.id) ?? null }));
}

type DayRow = { id: string; name: string; summary: string; sort_order: number };
type SessionMarkRow = { id: string; day_id: string; week_start: string; completed_at: Date | null; started_at: Date; place?: string | null };

export async function getWeek(): Promise<WeekDTO> {
  const today = civilDate(new Date());
  const weekStart = weekStartCivil(today);
  const weekEnd = addDays(weekStart, 6);
  const settings = await getSettings();
  const days = await rows<DayRow>(pool, "SELECT id, name, summary, sort_order FROM program_days WHERE archived = false ORDER BY sort_order");
  const slots = await rows<SlotRow>(
    pool,
    `${SLOT_SQL} ORDER BY pe.sort_order`,
  );
  const sessions = await rows<SessionMarkRow>(
    pool,
    "SELECT id, day_id, week_start, completed_at, started_at, place FROM sessions WHERE week_start = $1 AND deleted_at IS NULL",
    [weekStart],
  );
  const statuses = weekDayStatuses(
    days.map((day) => day.id),
    sessions.map((session) => ({
      dayId: session.day_id,
      weekStart: dateOnly(session.week_start),
      completed: Boolean(session.completed_at),
    })),
    weekStart,
  );
  const suggested = suggestedDayId(statuses);
  const dto: DayDTO[] = days.map((day) => {
    const status = statuses.find((item) => item.dayId === day.id)?.status ?? "todo";
    const mine = sessions.filter((session) => session.day_id === day.id);
    const active = mine.find((session) => !session.completed_at);
    const finished = mine
      .filter((session) => session.completed_at)
      .sort((a, b) => (b.completed_at?.getTime() ?? 0) - (a.completed_at?.getTime() ?? 0))[0];
    return {
      id: day.id,
      name: day.name,
      summary: day.summary,
      status,
      suggested: day.id === suggested,
      doneWeekday: finished?.completed_at ? weekdayShort(civilDate(finished.completed_at)) : null,
      sessionId: active?.id ?? null,
      place: active?.place === "home" ? "home" : active ? "gym" : null,
      exercises: programPreview(slotPreview(slots.filter((slot) => slot.day_id === day.id))),
    };
  });
  return {
    weekStart,
    weekEnd,
    rangeLabel: `${shortCivil(weekStart)} – ${shortCivil(weekEnd)}`,
    doneCount: dto.filter((day) => day.status === "done").length,
    total: dto.length,
    rampNote: rampForDate(settings.ramp, today)?.note ?? null,
    days: dto,
  };
}

export async function getProgram(): Promise<ProgramDTO> {
  const days = await rows<DayRow>(pool, "SELECT id, name, summary, sort_order FROM program_days WHERE archived = false ORDER BY sort_order");
  const slots = await rows<SlotRow>(
    pool,
    `${SLOT_SQL} ORDER BY pe.day_id, pe.sort_order`,
  );
  const exerciseIds = [...new Set(slots.map((slot) => slot.exercise_id))];
  const history = await loggedSets(pool, exerciseIds);
  const weightByExercise = new Map(exerciseIds.map((id) => [id, latestLoggedWeight(stampHistory(history), id)]));
  const subRows = exerciseIds.length
    ? await rows<{ exercise_id: string; substitute_id: string; name: string }>(
        pool,
        `SELECT s.exercise_id, s.substitute_id, e.name
         FROM exercise_substitutes s
         JOIN exercises e ON e.id = s.substitute_id
         WHERE s.exercise_id = ANY($1::text[])
         ORDER BY s.sort_order`,
        [exerciseIds],
      )
    : [];
  const catalog = await rows<ExerciseInfo>(pool, "SELECT id, name, pattern_key, is_cardio FROM exercises");
  const explicit = new Map<string, { id: string; name: string }[]>();
  for (const row of subRows) {
    const list = explicit.get(row.exercise_id) ?? [];
    list.push({ id: row.substitute_id, name: row.name });
    explicit.set(row.exercise_id, list);
  }
  return {
    days: days.map((day) => ({
      id: day.id,
      name: day.name,
      summary: day.summary,
      sortOrder: day.sort_order,
      exercises: slots
        .filter((slot) => slot.day_id === day.id)
        .map((slot) => {
          const copy = historyCopy(history, slot.exercise_id, slot.measure, slot.per_side, "");
          return {
            programExerciseId: slot.id,
            exerciseId: slot.exercise_id,
            name: slot.name,
            patternLabel: slot.pattern_label,
            muscles: slot.muscles,
            sortOrder: slot.sort_order,
            sets: slot.sets,
            repsLabel: slot.reps_label,
            repCount: slot.rep_count,
            measure: slot.measure,
            perSide: slot.per_side,
            notes: slot.notes,
            isCardio: slot.is_cardio,
            cardioMin: slot.cardio_min,
            supersetGroup: slot.superset_group,
            supersetOrder: slot.superset_order,
            swaps: swapsFor(slot.exercise_id, slot.pattern_key, explicit, catalog),
            lastWeightLb: weightByExercise.get(slot.exercise_id) ?? null,
            lastTime: copy.lastTime === "—" ? null : copy.lastTime,
            lastReps: copy.lastReps,
            lastSessionWeightLb: copy.lastSessionWeightLb,
            homeAlternate: homeOf(slot),
          };
        }),
    })),
  };
}

export type NextWorkoutTarget = {
  date: string;
  weekStart: string;
  dayId: string;
  name: string;
  summary: string;
  sessionId: string | null;
  wrapped: boolean;
  exercises: {
    exerciseId: string;
    name: string;
    targetSets: number;
    targetWeightLb: number | null;
    targetReps: number | null;
    repsLabel: string;
    measure: string;
    perSide: boolean;
    isCardio: boolean;
    cardioMin: number | null;
    notes: string | null;
    lastTime: string | null;
    lastWeightLb: number | null;
    lastReps: number | null;
  }[];
};

/** Targets for the next planned day, using the same prefill a new session would write. */
export async function nextWorkoutTargets(asOf: string): Promise<NextWorkoutTarget | null> {
  const weekStart = weekStartCivil(asOf);
  const days = await rows<DayRow>(pool, "SELECT id, name, summary, sort_order FROM program_days WHERE archived = false ORDER BY sort_order");
  if (!days.length) return null;
  const sessions = await rows<{ id: string; day_id: string; week_start: string | Date; completed_at: Date | null }>(
    pool,
    "SELECT id, day_id, week_start, completed_at FROM sessions WHERE week_start = $1 AND deleted_at IS NULL AND day_id IS NOT NULL",
    [weekStart],
  );
  const choice = nextPlannedDay(
    days.map((day) => day.id),
    weekDayStatuses(
      days.map((day) => day.id),
      sessions.map((session) => ({
        dayId: session.day_id,
        weekStart: dateOnly(session.week_start),
        completed: Boolean(session.completed_at),
      })),
      weekStart,
    ),
  );
  if (!choice) return null;
  const day = days.find((item) => item.id === choice.dayId) ?? days[0];
  const open = choice.wrapped ? undefined : sessions.find((session) => session.day_id === day.id && !session.completed_at);
  const slots = await rows<SlotRow>(
    pool,
    `${SLOT_SQL} WHERE pe.day_id = $1 ORDER BY pe.sort_order`,
    [day.id],
  );
  const history = await loggedSets(pool, slots.map((slot) => slot.exercise_id));
  const stamped = stampHistory(history);
  const session = open ? await getSession(open.id) : null;
  return {
    date: asOf,
    weekStart: choice.wrapped ? addDays(weekStart, 7) : weekStart,
    dayId: day.id,
    name: day.name,
    summary: day.summary,
    sessionId: open?.id ?? null,
    wrapped: choice.wrapped,
    exercises: slots.map((slot) => {
      const copy = historyCopy(history, slot.exercise_id, slot.measure, slot.per_side, open?.id ?? "");
      const live = session?.exercises.find((exercise) => exercise.exerciseId === slot.exercise_id);
      const openSet = live?.sets.find((set) => set.loggedAt == null && !set.skipped) ?? live?.sets[0];
      const filled = prefillTarget({
        isCardio: slot.is_cardio,
        sets: live?.setsPlanned ?? slot.sets,
        repCount: slot.rep_count,
        repsLabel: slot.reps_label,
        measure: slot.measure,
        perSide: slot.per_side,
        latestWeightLb: latestLoggedWeight(stamped, slot.exercise_id),
        last: copy.lastTime === "—" ? null : { weightLb: copy.lastSessionWeightLb, reps: copy.lastReps },
      });
      return {
        exerciseId: slot.exercise_id,
        name: slot.name,
        ...filled,
        targetWeightLb: live && !slot.is_cardio ? (openSet?.weightLb ?? null) : filled.targetWeightLb,
        targetReps: live && !slot.is_cardio ? (openSet?.reps ?? slot.rep_count) : filled.targetReps,
        measure: slot.measure,
        perSide: slot.per_side,
        isCardio: slot.is_cardio,
        cardioMin: slot.cardio_min,
        notes: slot.notes,
        lastTime: copy.lastTime === "—" ? null : copy.lastTime,
        lastWeightLb: copy.lastSessionWeightLb,
        lastReps: copy.lastReps,
      };
    }),
  };
}

export async function getWidgetToday(now = new Date()): Promise<WidgetTodayDTO> {
  const date = civilDate(now);
  const move = await mobilityDay(date);
  const week = await weekCountsLine(move);
  return { date, updatedAt: now.toISOString(), line: move.moveLine, breaks: week.breaks, evenings: week.evenings };
}

function weekCountsLine(move: { weekLine: string }): { breaks: number; evenings: number } {
  const breaks = Number(move.weekLine.match(/(\d+) break/)?.[1] ?? 0);
  const evenings = Number(move.weekLine.match(/(\d+) evening/)?.[1] ?? 0);
  return { breaks, evenings };
}

async function glucoseForDate(date: string, now: Date) {
  const start = wallTimeToUtc(date, "00:00");
  const dayEnd = wallTimeToUtc(addDays(date, 1), "00:00");
  const cap = new Date(Math.min(now.getTime(), dayEnd.getTime() - 1));
  const workouts = await rows<{ id: string; name: string; started_at: Date }>(
    pool,
    `SELECT id, name, started_at FROM sessions
     WHERE deleted_at IS NULL AND (started_at AT TIME ZONE 'America/Boise')::date = $1::date
     ORDER BY started_at`,
    [date],
  );
  return dayGlucose({
    start,
    now: cap,
    meals: [],
    workouts: workouts.map((workout) => ({ id: workout.id, name: workout.name, startedAt: workout.started_at })),
  });
}

export async function getToday(): Promise<TodayDTO> {
  const now = new Date();
  const today = civilDate(now);
  const week = await getWeek();
  const move = await mobilityDay(today);
  const glucoseDay = await glucoseForDate(today, now);
  const finishedToday = await rows<{ id: string; day_id: string }>(
    pool,
    `SELECT id, day_id
     FROM sessions
     WHERE completed_at IS NOT NULL
       AND deleted_at IS NULL
       AND (completed_at AT TIME ZONE 'America/Boise')::date = $1::date
     ORDER BY completed_at DESC`,
    [today],
  );
  const focus = todayFocus(
    week.days.map((day) => ({ dayId: day.id, status: day.status })),
    finishedToday.map((session) => ({ dayId: session.day_id, sessionId: session.id })),
  );
  const selected = focus ? (week.days.find((day) => day.id === focus.dayId) ?? null) : null;
  const slots =
    selected && focus && !focus.completedToday
      ? await rows<SlotRow>(
          pool,
          `${SLOT_SQL} WHERE pe.day_id = $1 ORDER BY pe.sort_order`,
          [selected.id],
        )
      : [];
  let prCount = 0;
  let setCount = 0;
  let glucose: WorkoutGlucose | null = null;
  if (focus?.completedToday && focus.sessionId) {
    const tally = await rows<{ sets: number; prs: number }>(
      pool,
      `SELECT COUNT(*) FILTER (WHERE st.logged_at IS NOT NULL)::int AS sets,
              COUNT(*) FILTER (WHERE st.is_pr)::int AS prs
       FROM sets st
       JOIN session_exercises sx ON sx.id = st.session_exercise_id
       WHERE sx.session_id = $1`,
      [focus.sessionId],
    );
    setCount = Number(tally[0]?.sets ?? 0);
    prCount = Number(tally[0]?.prs ?? 0);
    const clocks = await rows<{ id: string; started_at: Date; completed_at: Date | null; glucose_summary: unknown }>(
      pool,
      "SELECT id, started_at, completed_at, glucose_summary FROM sessions WHERE id = $1",
      [focus.sessionId],
    );
    if (clocks[0]) {
      glucose = await glucoseForSession({
        id: clocks[0].id,
        startedAt: clocks[0].started_at,
        completedAt: clocks[0].completed_at,
        stored: clocks[0].glucose_summary,
      });
    }
  }
  const settings = await getSettings();
  return {
    date: today,
    dateLabel: longCivil(today),
    greeting: greetingFor(hourInZone(now), settings.displayName),
    glucoseDay,
    move: { line: move.moveLine, weekLine: move.weekLine },
    suggestion: selected && focus
      ? {
          dayId: selected.id,
          name: selected.name,
          status: focus.completedToday ? "done" : selected.status,
          sessionId: focus.completedToday ? focus.sessionId : selected.sessionId,
          rampNote: focus.completedToday ? null : week.rampNote,
          summary: selected.summary,
          place: selected.place ?? "gym",
          lines: programPreview(slotPreview(slots)).map((line) =>
            line.isCardio ? prescriptionLine(line.name, 1, line.detail, true, line.detail) : `${line.name} · ${line.detail}`,
          ),
          completedToday: focus.completedToday,
          prCount,
          setCount,
          resultLine: focus.completedToday ? dayDoneLine(setCount, prCount) : "",
          glucose: focus.completedToday ? glucose : null,
        }
      : null,
    weekDone: week.doneCount,
    weekTotal: week.total,
    dayNote: (await rows<{ note: string }>(pool, "SELECT note FROM steady_day_notes WHERE session_date = $1::date", [today]))[0]?.note ?? null,
    weekGoal: await weekGoalSummary(today),
    deload: await deloadStatus(today),
  };
}

export async function saveDayNote(dateInput: unknown, noteInput: unknown): Promise<{ date: string; note: string | null }> {
  const date = dateInput == null || dateInput === "" ? civilDate(new Date()) : readDate(dateInput);
  const note = noteInput == null || String(noteInput).trim() === "" ? null : String(noteInput).trim().slice(0, 500);
  if (note == null) await pool.query("DELETE FROM steady_day_notes WHERE session_date = $1::date", [date]);
  else {
    await pool.query(
      `INSERT INTO steady_day_notes (session_date, note, updated_at) VALUES ($1::date, $2, now())
       ON CONFLICT (session_date) DO UPDATE SET note = EXCLUDED.note, updated_at = now()`,
      [date, note],
    );
  }
  return { date, note };
}

type ExerciseInfo = { id: string; name: string; pattern_key: string; is_cardio: boolean };
type HistRow = { exercise_id: string; session_id: string; logged_at: Date; weight_lb: number | null; reps: number | null };
type SetRow = {
  id: string;
  session_exercise_id: string;
  exercise_id: string;
  set_index: number;
  weight_lb: number | null;
  reps: number | null;
  duration_sec: number | null;
  note: string | null;
  is_pr: boolean;
  pr_kind: string | null;
  logged_at: Date | null;
  migrated?: boolean;
  skipped?: boolean;
  skip_source?: string | null;
  place?: string | null;
};
type SxRow = Omit<SlotRow, "id" | "day_id"> & {
  id: string;
  session_id: string;
  program_exercise_id: number | null;
  skipped?: boolean;
};

function setLabel(set: SetRow, exercise: { is_cardio: boolean; measure: string; per_side: boolean }): string {
  if (!set.logged_at) return "";
  if (exercise.is_cardio) {
    return set.duration_sec != null ? `${Math.round(Number(set.duration_sec) / 60)} min` : "Cardio";
  }
  return formatPerformance(num(set.weight_lb), num(set.reps), exercise.measure, exercise.per_side);
}

function historyCopy(
  history: HistRow[],
  exerciseId: string,
  measure: string,
  perSide: boolean,
  currentSessionId: string,
): { lastTime: string; prLine: string; lastWeightLb: number | null; lastReps: number | null; lastSessionWeightLb: number | null } {
  const mine = history.filter((row) => row.exercise_id === exerciseId);
  if (mine.length === 0) return { lastTime: "—", prLine: "—", lastWeightLb: null, lastReps: null, lastSessionWeightLb: null };
  const previous = mine.filter((row) => row.session_id !== currentSessionId);
  const bySession = new Map<string, Perf[]>();
  let latestSession = "";
  let latestAt = -1;
  for (const row of previous) {
    const perf = { weightLb: num(row.weight_lb), reps: num(row.reps) };
    const list = bySession.get(row.session_id) ?? [];
    list.push(perf);
    bySession.set(row.session_id, list);
    const at = row.logged_at.getTime();
    if (at > latestAt) {
      latestAt = at;
      latestSession = row.session_id;
    }
  }
  const last = latestSession ? bestSet(bySession.get(latestSession) ?? []) : null;
  const best = bestSet(mine.map((row) => ({ weightLb: num(row.weight_lb), reps: num(row.reps) })));
  let lastWeightLb: number | null = null;
  let lastWeightAt = -1;
  for (const row of mine) {
    const weight = num(row.weight_lb);
    const at = row.logged_at.getTime();
    if (weight == null || at < lastWeightAt) continue;
    lastWeightAt = at;
    lastWeightLb = weight;
  }
  return {
    lastTime: last ? formatPerformance(last.weightLb, last.reps, measure, perSide) : "—",
    prLine: best ? formatPerformance(best.weightLb, best.reps, measure, perSide) : "—",
    lastWeightLb,
    lastReps: last?.reps ?? null,
    lastSessionWeightLb: last?.weightLb ?? null,
  };
}

async function loggedSets(db: Queryable, exerciseIds: string[]): Promise<HistRow[]> {
  if (!exerciseIds.length) return [];
  return rows<HistRow>(
    db,
    `SELECT s.exercise_id, sx.session_id, s.logged_at, s.weight_lb, s.reps
     FROM sets s
     JOIN session_exercises sx ON sx.id = s.session_exercise_id
     JOIN sessions sess ON sess.id = sx.session_id
     WHERE s.logged_at IS NOT NULL AND sess.deleted_at IS NULL AND s.exercise_id = ANY($1::text[])`,
    [exerciseIds],
  );
}

function stampHistory(history: HistRow[]): { exerciseId: string; loggedAt: number; weightLb: number | null }[] {
  return history.map((row) => ({ exerciseId: row.exercise_id, loggedAt: row.logged_at.getTime(), weightLb: num(row.weight_lb) }));
}

function swapsFor(exerciseId: string, patternKey: string, explicit: Map<string, { id: string; name: string }[]>, catalog: ExerciseInfo[]) {
  const chosen = [...(explicit.get(exerciseId) ?? [])];
  if (chosen.length >= 3) return chosen.slice(0, 4);
  for (const exercise of catalog) {
    if (chosen.length >= 4) break;
    if (exercise.pattern_key !== patternKey || exercise.id === exerciseId || exercise.is_cardio) continue;
    if (!chosen.some((item) => item.id === exercise.id)) chosen.push({ id: exercise.id, name: exercise.name });
  }
  return chosen.slice(0, 4);
}

async function progressionForSession(
  sessionId: string,
  exercises: { id: string; exercise_id: string; program_exercise_id: number | null; rep_count: number; is_cardio: boolean }[],
  feel: BackFeel,
  lighter = false,
): Promise<Map<string, ProgressionHint>> {
  const hints = new Map<string, ProgressionHint>();
  const lifting = exercises.filter((exercise) => !exercise.is_cardio);
  if (!lifting.length) return hints;
  const ids = [...new Set(lifting.map((exercise) => exercise.exercise_id))];
  const programIds = lifting.map((exercise) => exercise.program_exercise_id).filter((id): id is number => id != null);
  const ranges = programIds.length
    ? await rows<{ id: number; rep_top: number | null; rep_count: number }>(
        pool,
        "SELECT id, rep_top, rep_count FROM program_exercises WHERE id = ANY($1::int[])",
        [programIds],
      )
    : [];
  const rangeById = new Map(ranges.map((row) => [row.id, row.rep_top ?? row.rep_count]));
  const gentle = await rows<{ id: string; gentle_exercise_id: string | null; gentle_name: string | null }>(
    pool,
    `SELECT e.id, e.gentle_exercise_id, g.name AS gentle_name
     FROM exercises e
     LEFT JOIN exercises g ON g.id = e.gentle_exercise_id
     WHERE e.id = ANY($1::text[])`,
    [ids],
  );
  const gentleById = new Map(gentle.map((row) => [row.id, row]));
  const logged = await rows<{ exercise_id: string; session_id: string; weight_lb: number | null; reps: number | null; started_at: Date }>(
    pool,
    `SELECT s.exercise_id, sx.session_id, s.weight_lb, s.reps, sess.started_at
     FROM sets s
     JOIN session_exercises sx ON sx.id = s.session_exercise_id
     JOIN sessions sess ON sess.id = sx.session_id
     WHERE s.logged_at IS NOT NULL AND sess.deleted_at IS NULL AND sess.id <> $2
       AND s.exercise_id = ANY($1::text[])
     ORDER BY sess.started_at DESC`,
    [ids, sessionId],
  );
  const byExercise = new Map<string, Map<string, { at: number; weightLb: number | null; reps: number[] }>>();
  for (const row of logged) {
    const sessions = byExercise.get(row.exercise_id) ?? new Map();
    const bucket = sessions.get(row.session_id) ?? { at: row.started_at.getTime(), weightLb: num(row.weight_lb), reps: [] };
    if (row.reps != null) bucket.reps.push(Number(row.reps));
    if (bucket.weightLb == null) bucket.weightLb = num(row.weight_lb);
    sessions.set(row.session_id, bucket);
    byExercise.set(row.exercise_id, sessions);
  }
  for (const exercise of lifting) {
    const sessions = [...(byExercise.get(exercise.exercise_id)?.values() ?? [])].sort((a, b) => b.at - a.at).slice(0, 4);
    const gentleRow = gentleById.get(exercise.exercise_id);
    const hint = progressionHint({
      backHurting: feel === "hurting",
      feel,
      lighterWeek: lighter,
      repTop: (exercise.program_exercise_id != null ? rangeById.get(exercise.program_exercise_id) : null) ?? exercise.rep_count,
      sessions: sessions.map((session) => ({ weightLb: session.weightLb, reps: session.reps })),
      swapExerciseId: gentleRow?.gentle_exercise_id ?? null,
      swapName: gentleRow?.gentle_name ?? null,
    });
    if (hint) hints.set(exercise.id, hint);
  }
  return hints;
}

export async function getSession(id: string): Promise<SessionDTO | null> {
  const sessions = await rows<{
    id: string;
    day_id: string | null;
    name: string;
    started_at: Date;
    completed_at: Date | null;
    week_start: string;
    glucose_summary: unknown;
    place: string | null;
    back_hurting: boolean | null;
    back_feel: string | null;
    quick: boolean | null;
  }>(pool, "SELECT id, day_id, name, started_at, completed_at, week_start, glucose_summary, place, back_hurting, back_feel, quick FROM sessions WHERE id = $1 AND deleted_at IS NULL", [id]);
  const session = sessions[0];
  if (!session) return null;
  const exercises = await rows<SxRow>(
    pool,
    `SELECT sx.id, sx.session_id, sx.program_exercise_id, sx.exercise_id, sx.name, sx.sort_order, sx.sets,
            sx.reps_label, sx.rep_count, sx.measure, sx.per_side, sx.notes, sx.is_cardio, sx.cardio_min,
            sx.superset_group, sx.superset_order, sx.skipped,
            e.pattern_key, e.pattern_label, e.muscles
     FROM session_exercises sx
     JOIN exercises e ON e.id = sx.exercise_id
     WHERE sx.session_id = $1
     ORDER BY sx.sort_order, sx.superset_order, sx.name`,
    [id],
  );
  const ids = exercises.map((exercise) => exercise.id);
  const exerciseIds = [...new Set(exercises.map((exercise) => exercise.exercise_id))];
  const setRows = ids.length
    ? await rows<SetRow>(
        pool,
        "SELECT * FROM sets WHERE session_exercise_id = ANY($1::uuid[]) ORDER BY set_index",
        [ids],
      )
    : [];
  const history = exerciseIds.length
    ? await rows<HistRow>(
        pool,
        `SELECT s.exercise_id, sx.session_id, s.logged_at, s.weight_lb, s.reps
         FROM sets s
         JOIN session_exercises sx ON sx.id = s.session_exercise_id
         WHERE s.logged_at IS NOT NULL AND s.exercise_id = ANY($1::text[])`,
        [exerciseIds],
      )
    : [];
  const subRows = exerciseIds.length
    ? await rows<{ exercise_id: string; substitute_id: string; name: string }>(
        pool,
        `SELECT s.exercise_id, s.substitute_id, e.name
         FROM exercise_substitutes s
         JOIN exercises e ON e.id = s.substitute_id
         WHERE s.exercise_id = ANY($1::text[])
         ORDER BY s.sort_order`,
        [exerciseIds],
      )
    : [];
  const catalog = await rows<ExerciseInfo>(pool, "SELECT id, name, pattern_key, is_cardio FROM exercises");
  const explicit = new Map<string, { id: string; name: string }[]>();
  for (const row of subRows) {
    const list = explicit.get(row.exercise_id) ?? [];
    list.push({ id: row.substitute_id, name: row.name });
    explicit.set(row.exercise_id, list);
  }
  const settings = await getSettings();
  const backFeel: BackFeel = session.back_hurting ? "hurting" : readBackFeel(session.back_feel);
  const lighter = session.completed_at ? false : await lighterWeek(dateOnly(session.week_start));
  const hints = session.completed_at ? new Map<string, ProgressionHint>() : await progressionForSession(id, exercises, backFeel, lighter);
  const machines = await machineSettingsFor(exerciseIds);
  // Compare against one earlier completed workout per movement at the same location.
  const previous = await rows<{exercise_id: string; set_index: number; weight_lb: number; reps: number}>(
    pool,
    `WITH prior AS (
       SELECT DISTINCT ON (s.exercise_id) s.exercise_id, sx.session_id
       FROM sets s JOIN session_exercises sx ON sx.id = s.session_exercise_id
       JOIN sessions w ON w.id = sx.session_id
       WHERE s.exercise_id = ANY($1::text[]) AND s.logged_at IS NOT NULL
         AND w.deleted_at IS NULL AND w.completed_at <= $2 AND w.id <> $3
         AND COALESCE(s.place, w.place, 'gym') = $4
       ORDER BY s.exercise_id, w.completed_at DESC, w.id
     )
     SELECT s.exercise_id, s.set_index, s.weight_lb, s.reps FROM prior p
     JOIN session_exercises sx ON sx.session_id = p.session_id
     JOIN sets s ON s.session_exercise_id = sx.id AND s.exercise_id = p.exercise_id
     WHERE s.logged_at IS NOT NULL AND s.weight_lb IS NOT NULL AND s.reps IS NOT NULL
       AND COALESCE(s.place, (SELECT place FROM sessions WHERE id = p.session_id), 'gym') = $4
     ORDER BY s.set_index`, [exerciseIds, session.started_at, id, session.place ?? "gym"]);
  const dtoExercises: SessionExerciseDTO[] = exercises.map((exercise) => {
    const copy = historyCopy(history, exercise.exercise_id, exercise.measure, exercise.per_side, id);
    const sets: SetDTO[] = setRows
      .filter((set) => set.session_exercise_id === exercise.id)
      .map((set) => ({
        id: set.id,
        setIndex: set.set_index,
        weightLb: num(set.weight_lb),
        reps: num(set.reps),
        durationSec: set.duration_sec == null ? null : Number(set.duration_sec),
        note: set.note,
        isPr: set.is_pr,
        prKind: set.pr_kind === "weight" || set.pr_kind === "e1rm" ? set.pr_kind : null,
        loggedAt: stamp(set.logged_at),
        label: setLabel(set, exercise),
        migrated: Boolean(set.migrated),
        skipped: Boolean(set.skipped),
        place: set.place === "home" || set.place === "gym" ? set.place : null,
      }));
    return {
      id: exercise.id,
      exerciseId: exercise.exercise_id,
      name: exercise.name,
      patternLabel: exercise.pattern_label,
      muscles: exercise.muscles,
      sortOrder: exercise.sort_order,
      isCardio: exercise.is_cardio,
      setsPlanned: exercise.sets,
      repsLabel: exercise.reps_label,
      repCount: exercise.rep_count,
      measure: exercise.measure,
      perSide: exercise.per_side,
      notes: exercise.notes,
      cardioMin: exercise.cardio_min,
      previous: previous.filter(row => row.exercise_id === exercise.exercise_id)
        .map(row => ({ index: row.set_index, weight: Number(row.weight_lb), reps: Number(row.reps) })),
      lastTime: copy.lastTime,
      lastWeightLb: copy.lastWeightLb,
      prLine: copy.prLine,
      supersetGroup: exercise.superset_group,
      supersetOrder: exercise.superset_order,
      skipped: Boolean(exercise.skipped),
      swaps: exercise.is_cardio ? [] : swapsFor(exercise.exercise_id, exercise.pattern_key, explicit, catalog),
      sets,
      hint: hints.get(exercise.id) ?? null,
      machine: machines.get(exercise.exercise_id) ?? null,
    };
  });
  return {
    id: session.id,
    dayId: session.day_id,
    name: session.name,
    startedAt: session.started_at.toISOString(),
    completedAt: stamp(session.completed_at),
    weekStart: dateOnly(session.week_start),
    rampNote: rampForDate(settings.ramp, civilDate(session.started_at))?.note ?? null,
    exercises: dtoExercises,
    place: session.place === "home" ? "home" : "gym",
    backHurting: backFeel === "hurting" || Boolean(session.back_hurting),
    backFeel,
    quick: Boolean(session.quick),
    glucose: await glucoseForSession({
      id: session.id,
      startedAt: session.started_at,
      completedAt: session.completed_at,
      stored: session.glucose_summary,
    }),
  };
}

async function requireSession(id: string): Promise<SessionDTO> {
  const session = await getSession(id);
  if (!session) throw new HttpError(404, "Workout not found");
  return session;
}

export async function refreshPrs(exerciseIds: string[]): Promise<void> {
  const unique = [...new Set(exerciseIds)];
  if (!unique.length) return;
  await tx(async (client) => {
    for (const exerciseId of unique) await recomputePrs(client, exerciseId);
  });
}

async function recomputePrs(client: Queryable, exerciseId: string): Promise<void> {
  const logged = await rows<{ id: string; weight_lb: number | null; reps: number | null }>(
    client,
    `SELECT s.id, s.weight_lb, s.reps
     FROM sets s
     JOIN session_exercises sx ON sx.id = s.session_exercise_id
     JOIN sessions sess ON sess.id = sx.session_id
     WHERE s.exercise_id = $1 AND s.logged_at IS NOT NULL AND sess.deleted_at IS NULL
     ORDER BY s.logged_at, s.set_index`,
    [exerciseId],
  );
  const annotated = annotatePrs(
    logged.map((row) => ({ id: row.id, weightLb: num(row.weight_lb), reps: num(row.reps) })),
  );
  for (const set of annotated) {
    await client.query("UPDATE sets SET is_pr = $1, pr_kind = $2 WHERE id = $3", [set.isPr, set.kind, set.id]);
  }
}

// Steady has one training account. A new workout is the boundary, not a
// resume, a retry, or a call that only reads a workout. Use the new row's
// recorded clock (including backdated starts), never the time of the sync.
async function finishEarlierWorkouts(client: Queryable, newSessionId: string): Promise<void> {
  // Serialize with set logging/undo and manual Finish. Read the last set in
  // a second statement so it includes changes committed while waiting.
  const candidates = await rows<{ id: string }>(
    client,
    `SELECT older.id
     FROM sessions older JOIN sessions fresh ON fresh.id = $1
     WHERE older.started_at < fresh.started_at AND older.completed_at IS NULL
       AND older.deleted_at IS NULL AND NOT older.sample
       AND COALESCE(older.source_kind, 'app') = 'app'
     ORDER BY older.id FOR UPDATE OF older`,
    [newSessionId],
  );
  if (!candidates.length) return;

  // Prefilled and skipped-only plans have no recorded sets. Leave a workout
  // open if its last recorded activity is later than this incoming start.
  await client.query(
    `WITH activity AS (
       SELECT sx.session_id, MAX(st.logged_at) AS last_log
       FROM session_exercises sx JOIN sets st ON st.session_exercise_id = sx.id
       WHERE sx.session_id = ANY($2::uuid[]) AND st.logged_at IS NOT NULL
       GROUP BY sx.session_id
     )
     UPDATE sessions older
        SET completed_at = GREATEST(older.started_at, activity.last_log)
     FROM activity, sessions fresh
     WHERE fresh.id = $1 AND older.id = activity.session_id
       AND activity.last_log <= fresh.started_at AND older.completed_at IS NULL`,
    [newSessionId, candidates.map(row => row.id)],
  );
}

export async function startSession(dayId: string, place: "gym" | "home" = "gym", replay: Record<string, unknown> = {}): Promise<SessionDTO> {
  const startedAt = recordedAt(replay.startedAt);
  const weekStart = weekStartCivil(civilDate(startedAt));
  const localId = replayId("workout", replay.requestId);
  const id = await tx(async (client) => {
    // The app uses one shared training account. Serialize starts so two
    // simultaneous taps cannot both pass the same-week resume check.
    await client.query("SELECT pg_advisory_xact_lock(hashtext('steady:workout-start'))");
    if (localId) {
      const [prior] = await rows<{ day_id: string; deleted_at: unknown }>(client,
        "SELECT day_id, deleted_at FROM sessions WHERE id = $1", [localId]);
      if (prior) {
        if (prior.deleted_at || prior.day_id !== dayId) throw new HttpError(409, "Workout replay conflict");
        return localId;
      }
    }
    if (!localId) {
      const existing = await rows<{ id: string }>(
        client,
        `SELECT id FROM sessions
         WHERE day_id = $1 AND week_start = $2 AND completed_at IS NULL AND deleted_at IS NULL
         ORDER BY started_at DESC LIMIT 1`,
        [dayId, weekStart],
      );
      if (existing[0]) {
        await applySessionPlace(client, existing[0].id, place);
        await applyAcceptedCatchups(client, existing[0].id, dayId, weekStart);
        return existing[0].id;
      }
    }
    const day = await rows<{ name: string }>(client, "SELECT name FROM program_days WHERE id = $1", [dayId]);
    if (!day[0]) throw new HttpError(404, "That day isn't in the program");
    const slots = await rows<SlotRow>(
      client,
      `${SLOT_SQL} WHERE pe.day_id = $1 ORDER BY pe.sort_order`,
      [dayId],
    );
    const sessionId = localId ?? randomUUID();
    const lighter = await lighterWeek(weekStart, client);
    const history = await loggedSets(client, slots.map((slot) => slot.exercise_id));
    const stamped = stampHistory(history);
    await client.query(
      "INSERT INTO sessions (id, day_id, name, started_at, week_start, sample, place) VALUES ($1, $2, $3, $5, $4, false, 'gym')",
      [sessionId, dayId, day[0].name, weekStart, startedAt],
    );
    for (const slot of slots) {
      const sxId = randomUUID();
      await client.query(
        `INSERT INTO session_exercises (
           id, session_id, program_exercise_id, exercise_id, name, sort_order, sets, reps_label, rep_count,
           measure, per_side, notes, is_cardio, cardio_min, superset_group, superset_order
         ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16)`,
        [
          sxId,
          sessionId,
          slot.id,
          slot.exercise_id,
          slot.name,
          slot.sort_order,
          lighter ? deloadSetCount(slot.sets) : slot.sets,
          slot.reps_label,
          slot.rep_count,
          slot.measure,
          slot.per_side,
          slot.notes,
          slot.is_cardio,
          slot.cardio_min,
          slot.superset_group,
          slot.superset_order,
        ],
      );
      const weight = latestLoggedWeight(stamped, slot.exercise_id);
      const setCount = lighter ? deloadSetCount(slot.sets) : slot.sets;
      for (let index = 1; index <= setCount; index += 1) {
        await client.query(
          `INSERT INTO sets (id, session_exercise_id, exercise_id, set_index, weight_lb, reps, note, is_pr)
           VALUES ($1,$2,$3,$4,$5,$6,$7,false)`,
          [
            randomUUID(),
            sxId,
            slot.exercise_id,
            index,
            slot.is_cardio ? null : weight,
            slot.is_cardio ? null : slot.rep_count,
            slot.is_cardio ? slot.notes : null,
          ],
        );
      }
    }
    if (place === "home") await applySessionPlace(client, sessionId, "home");
    await applyAcceptedCatchups(client, sessionId, dayId, weekStart);
    await finishEarlierWorkouts(client, sessionId);
    return sessionId;
  });
  return requireSession(id);
}

type GymSnap = {
  exerciseId: string;
  name: string;
  sets: number;
  repsLabel: string;
  repCount: number;
  perSide: boolean;
  notes: string | null;
  measure: string;
  isCardio: boolean;
  cardioMin: number | null;
};

function asSnap(value: unknown): GymSnap | null {
  const raw = typeof value === "string" ? (JSON.parse(value) as unknown) : value;
  if (!raw || typeof raw !== "object") return null;
  const snap = raw as GymSnap;
  if (!snap.exerciseId || !snap.name) return null;
  return snap;
}

async function rewriteOpenExercise(client: Queryable, sxId: string, next: GymSnap): Promise<void> {
  const logged = await rows<{ n: number }>(
    client,
    "SELECT COUNT(*)::int AS n FROM sets WHERE session_exercise_id = $1 AND logged_at IS NOT NULL",
    [sxId],
  );
  if (Number(logged[0]?.n ?? 0) > 0) return;
  await client.query(
    `UPDATE session_exercises
     SET exercise_id = $1, name = $2, sets = $3, reps_label = $4, rep_count = $5, per_side = $6, notes = $7,
         measure = $8, is_cardio = $9, cardio_min = $10
     WHERE id = $11`,
    [next.exerciseId, next.name, next.sets, next.repsLabel, next.repCount, next.perSide, next.notes, next.measure, next.isCardio, next.cardioMin, sxId],
  );
  await client.query("DELETE FROM sets WHERE session_exercise_id = $1 AND logged_at IS NULL", [sxId]);
  const history = await loggedSets(client, [next.exerciseId]);
  const weight = next.isCardio ? null : latestLoggedWeight(stampHistory(history), next.exerciseId);
  for (let index = 1; index <= next.sets; index += 1) {
    await client.query(
      `INSERT INTO sets (id, session_exercise_id, exercise_id, set_index, weight_lb, reps, note, is_pr)
       VALUES ($1,$2,$3,$4,$5,$6,$7,false)`,
      [randomUUID(), sxId, next.exerciseId, index, next.isCardio ? null : weight, next.isCardio ? null : next.repCount, next.isCardio ? next.notes : null],
    );
  }
}

async function applySessionPlace(client: Queryable, sessionId: string, place: "gym" | "home"): Promise<void> {
  const open = await rows<{ completed_at: Date | null; place: string | null }>(
    client,
    "SELECT completed_at, place FROM sessions WHERE id = $1 AND deleted_at IS NULL",
    [sessionId],
  );
  if (!open[0]) throw new HttpError(404, "Workout not found");
  if (open[0].completed_at) throw new HttpError(400, "This workout is already finished");
  if ((open[0].place === "home" ? "home" : "gym") === place) return;
  await restoreOpenFeel(client, sessionId);
  await client.query("UPDATE sessions SET place = $1 WHERE id = $2", [place, sessionId]);
  const exercises = await rows<{
    id: string;
    exercise_id: string;
    name: string;
    sets: number;
    reps_label: string;
    rep_count: number;
    per_side: boolean;
    notes: string | null;
    measure: string;
    is_cardio: boolean;
    cardio_min: number | null;
    program_exercise_id: number | null;
    gym_snapshot: GymSnap | string | null;
  }>(
    client,
    `SELECT id, exercise_id, name, sets, reps_label, rep_count, per_side, notes, measure, is_cardio, cardio_min,
            program_exercise_id, gym_snapshot
     FROM session_exercises WHERE session_id = $1`,
    [sessionId],
  );
  const placeWeek = await rows<{ week_start: string | Date }>(client, "SELECT week_start FROM sessions WHERE id = $1", [sessionId]);
  const lighterPlace = placeWeek[0] ? await lighterWeek(dateOnly(placeWeek[0].week_start), client) : false;
  for (const exercise of exercises) {
    const logged = await rows<{ n: number }>(
      client,
      "SELECT COUNT(*)::int AS n FROM sets WHERE session_exercise_id = $1 AND logged_at IS NOT NULL",
      [exercise.id],
    );
    if (Number(logged[0]?.n ?? 0) > 0) continue;
    const snap = asSnap(exercise.gym_snapshot);
    if (place === "gym") {
      if (!snap) continue;
      await rewriteOpenExercise(client, exercise.id, snap);
      await client.query("UPDATE session_exercises SET gym_snapshot = NULL WHERE id = $1", [exercise.id]);
      continue;
    }
    if (!exercise.program_exercise_id) continue;
    const home = await rows<{
      home_exercise_id: string;
      name: string;
      home_sets: number | null;
      home_reps_label: string | null;
      home_rep_count: number | null;
      home_per_side: boolean | null;
      home_notes: string | null;
      home_measure: string | null;
      home_is_cardio: boolean | null;
      home_cardio_min: number | null;
    }>(
      client,
      `SELECT pe.home_exercise_id, h.name, pe.home_sets, pe.home_reps_label, pe.home_rep_count, pe.home_per_side,
              pe.home_notes, pe.home_measure, pe.home_is_cardio, pe.home_cardio_min
       FROM program_exercises pe
       JOIN exercises h ON h.id = pe.home_exercise_id
       WHERE pe.id = $1`,
      [exercise.program_exercise_id],
    );
    const alt = home[0];
    if (!alt?.home_exercise_id) continue;
    if (!snap) {
      await client.query("UPDATE session_exercises SET gym_snapshot = $1::jsonb WHERE id = $2", [
        JSON.stringify({
          exerciseId: exercise.exercise_id,
          name: exercise.name,
          sets: exercise.sets,
          repsLabel: exercise.reps_label,
          repCount: exercise.rep_count,
          perSide: exercise.per_side,
          notes: exercise.notes,
          measure: exercise.measure,
          isCardio: exercise.is_cardio,
          cardioMin: exercise.cardio_min,
        }),
        exercise.id,
      ]);
    }
    await rewriteOpenExercise(client, exercise.id, {
      exerciseId: alt.home_exercise_id,
      name: alt.name,
      sets: alt.home_sets != null && lighterPlace ? deloadSetCount(alt.home_sets) : (alt.home_sets ?? exercise.sets),
      repsLabel: alt.home_reps_label ?? exercise.reps_label,
      repCount: alt.home_rep_count ?? exercise.rep_count,
      perSide: Boolean(alt.home_per_side),
      notes: alt.home_notes,
      measure: alt.home_measure ?? exercise.measure,
      isCardio: Boolean(alt.home_is_cardio),
      cardioMin: alt.home_cardio_min,
    });
  }
  const feelRow = await rows<{ back_feel: string | null; back_hurting: boolean | null }>(
    client,
    "SELECT back_feel, back_hurting FROM sessions WHERE id = $1",
    [sessionId],
  );
  const feel: BackFeel = feelRow[0]?.back_hurting ? "hurting" : readBackFeel(feelRow[0]?.back_feel);
  if (feel !== "ok") await applyBackFeel(client, sessionId, feel);
}

export async function setSessionPlace(sessionId: string, place: unknown): Promise<SessionDTO> {
  if (place !== "gym" && place !== "home") throw new HttpError(400, "Choose gym or home");
  await tx(async (client) => {
    await applySessionPlace(client, sessionId, place);
  });
  return requireSession(sessionId);
}

async function openSet(client: Queryable, setId: string) {
  const found = await rows<{
    id: string;
    logged_at: Date | null;
    session_id: string;
    exercise_id: string;
    is_cardio: boolean;
    completed_at: Date | null;
    session_exercise_id: string;
    skipped: boolean;
    exercise_skipped: boolean;
  }>(
    client,
    `SELECT s.id, s.logged_at, s.session_exercise_id, s.skipped, sx.session_id, sx.exercise_id, sx.is_cardio,
            sx.skipped AS exercise_skipped, sess.completed_at
     FROM sets s
     JOIN session_exercises sx ON sx.id = s.session_exercise_id
     JOIN sessions sess ON sess.id = sx.session_id
     WHERE s.id = $1 AND sess.deleted_at IS NULL FOR UPDATE OF sess`,
    [setId],
  );
  if (!found[0]) throw new HttpError(404, "Set not found");
  if (found[0].completed_at) throw new HttpError(400, "This workout is already finished");
  return found[0];
}

export async function updatePlannedSet(setId: string, body: Record<string, unknown>): Promise<SessionDTO> {
  const sessionId = await tx(async (client) => {
    const set = await openSet(client, setId);
    if (set.logged_at) throw new HttpError(409, "That set is already logged");
    if (set.is_cardio) {
      const minutes = optionalNumber(body.minutes, "Minutes", 300);
      const note = cleanText(typeof body.note === "string" ? body.note : "", "Note", 2000, false);
      await client.query("UPDATE sets SET duration_sec = $1, note = $2 WHERE id = $3", [
        minutes == null ? null : Math.round(minutes * 60),
        note || null,
        setId,
      ]);
    } else {
      const weight = optionalNumber(body.weightLb, "Weight", 2000);
      const reps = optionalNumber(body.reps, "Reps", 500);
      await client.query("UPDATE sets SET weight_lb = $1, reps = $2 WHERE id = $3", [weight, reps, setId]);
    }
    return set.session_id;
  });
  return requireSession(sessionId);
}

// A round undo is atomic. Require the original timestamp so stale undo cannot erase a re-log.
export async function correctSets(sessionId: string, body: Record<string, unknown>): Promise<SessionDTO> {
  const items = body.sets;
  const undo = body.action === "undo";
  if ((!undo && body.action !== "edit") || !Array.isArray(items) || !items.length || items.length > 20 || (!undo && items.length !== 1))
    throw new HttpError(400, "Choose a logged set");
  await tx(async client => {
    await client.query("SELECT id FROM sessions WHERE id = $1 FOR UPDATE", [sessionId]);
    const changed = new Set<string>();
    for (const item of items) {
      const id = cleanText(item?.id, "Set", 80);
      const [row] = await rows<{exercise_id: string; logged_at: Date | null; is_cardio: boolean}>(client,
        `SELECT s.exercise_id, s.logged_at, sx.is_cardio FROM sets s
         JOIN session_exercises sx ON sx.id = s.session_exercise_id JOIN sessions w ON w.id = sx.session_id
         WHERE s.id = $1 AND w.id = $2 AND w.deleted_at IS NULL AND w.completed_at IS NULL FOR UPDATE OF s`, [id, sessionId]);
      if (!row?.logged_at || stamp(row.logged_at) !== item.loggedAt)
        throw new HttpError(409, "Set changed or workout finished. Reopen the workout.");
      if (undo) {
        await client.query("UPDATE sets SET logged_at = NULL, is_pr = false, pr_kind = NULL WHERE id = $1", [id]);
      } else if (row.is_cardio) {
        const minutes = readNumber(body.minutes, "Minutes", 300);
        if (minutes <= 0) throw new HttpError(400, "Enter the minutes");
        await client.query("UPDATE sets SET duration_sec = $2 WHERE id = $1", [id, Math.round(minutes * 60)]);
      } else {
        const weight = optionalNumber(body.weightLb, "Weight", 2000);
        const reps = readNumber(body.reps, "Reps", 500);
        if (weight == null || reps <= 0) throw new HttpError(400, "Enter weight and reps");
        await client.query("UPDATE sets SET weight_lb = $2, reps = $3 WHERE id = $1", [id, weight, reps]);
      }
      if (!row.is_cardio) changed.add(row.exercise_id);
    }
    for (const exercise of changed) await recomputePrs(client, exercise);
  });
  return requireSession(sessionId);
}

export async function logSet(setId: string, body: Record<string, unknown>): Promise<SessionDTO> {
  const sessionId = await tx(async (client) => {
    const set = await openSet(client, setId);
    if (set.logged_at) throw new HttpError(409, "That set is already logged");
    if (set.skipped || set.exercise_skipped) throw new HttpError(409, "That set is skipped");
    if (set.is_cardio) {
      const minutes = readNumber(body.minutes, "Minutes", 300);
      if (minutes <= 0) throw new HttpError(400, "Enter the minutes");
      const note = cleanText(typeof body.note === "string" ? body.note : "", "Note", 2000, false);
      await client.query(
        `UPDATE sets SET duration_sec = $1, note = $2, exercise_id = $3, logged_at = $6, is_pr = false, pr_kind = NULL,
         place = (SELECT place FROM sessions WHERE id = $4)
         WHERE id = $5`,
        [Math.round(minutes * 60), note || null, set.exercise_id, set.session_id, setId, recordedAt(body.loggedAt)],
      );
    } else {
      const weight = optionalNumber(body.weightLb, "Weight", 2000);
      const reps = readNumber(body.reps, "Reps", 500);
      if (weight == null) throw new HttpError(400, "Enter the weight");
      if (reps <= 0) throw new HttpError(400, "Enter the reps");
      await client.query(
        `UPDATE sets SET weight_lb = $1, reps = $2, exercise_id = $3, logged_at = $6,
         place = (SELECT place FROM sessions WHERE id = $4)
         WHERE id = $5`,
        [weight, reps, set.exercise_id, set.session_id, setId, recordedAt(body.loggedAt)],
      );
      await recomputePrs(client, set.exercise_id);
    }
    return set.session_id;
  });
  return requireSession(sessionId);
}

export async function logRound(sessionId: string, body: Record<string, unknown>): Promise<SessionDTO> {
  const raw = Array.isArray(body.sets) ? body.sets : [];
  if (raw.length < 1) throw new HttpError(400, "Nothing to log");
  const saved = await tx(async (client) => {
    const exerciseIds = new Set<string>();
    let setIndex: number | null = null;
    let group: string | null | undefined;
    for (const item of raw) {
      if (!item || typeof item !== "object") throw new HttpError(400, "Nothing to log");
      const record = item as Record<string, unknown>;
      const setId = cleanText(record.id, "Set", 80);
      const set = await openSet(client, setId);
      if (set.session_id !== sessionId) throw new HttpError(404, "Set not found");
      if (set.logged_at) throw new HttpError(409, "That set is already logged");
      if (set.skipped || set.exercise_skipped) throw new HttpError(409, "That set is skipped");
      const meta = await rows<{ superset_group: string | null; set_index: number }>(
        client,
        `SELECT sx.superset_group, s.set_index
         FROM sets s JOIN session_exercises sx ON sx.id = s.session_exercise_id
         WHERE s.id = $1`,
        [setId],
      );
      const info = meta[0];
      if (!info) throw new HttpError(404, "Set not found");
      if (setIndex == null) setIndex = info.set_index;
      if (group === undefined) group = info.superset_group;
      if (info.set_index !== setIndex || info.superset_group !== group) {
        throw new HttpError(400, "Log one round at a time");
      }
      if (raw.length > 1 && !info.superset_group) throw new HttpError(400, "Log one round at a time");
      if (set.is_cardio) throw new HttpError(400, "Cardio stays as written");
      const weight = optionalNumber(record.weightLb, "Weight", 2000);
      const reps = readNumber(record.reps, "Reps", 500);
      if (weight == null) throw new HttpError(400, "Enter the weight");
      if (reps <= 0) throw new HttpError(400, "Enter the reps");
      await client.query(
        `UPDATE sets SET weight_lb = $1, reps = $2, exercise_id = $3, logged_at = $6,
         place = (SELECT place FROM sessions WHERE id = $4)
         WHERE id = $5`,
        [weight, reps, set.exercise_id, set.session_id, setId, recordedAt(body.loggedAt)],
      );
      exerciseIds.add(set.exercise_id);
    }
    for (const exerciseId of exerciseIds) await recomputePrs(client, exerciseId);
    return sessionId;
  });
  return requireSession(saved);
}

async function supersetMembers(client: Queryable, sessionId: string, sxId: string) {
  const found = await rows<SxRow & { completed_at: Date | null }>(
    client,
    `SELECT sx.*, e.pattern_key, e.pattern_label, e.muscles, sess.completed_at
     FROM session_exercises sx
     JOIN exercises e ON e.id = sx.exercise_id
     JOIN sessions sess ON sess.id = sx.session_id
     WHERE sx.id = $1 AND sx.session_id = $2 AND sess.deleted_at IS NULL`,
    [sxId, sessionId],
  );
  const exercise = found[0];
  if (!exercise) throw new HttpError(404, "Exercise not found");
  if (exercise.completed_at) throw new HttpError(400, "This workout is already finished");
  if (!exercise.superset_group) return [exercise];
  const members = await rows<SxRow & { completed_at: Date | null }>(
    client,
    `SELECT sx.*, e.pattern_key, e.pattern_label, e.muscles, sess.completed_at
     FROM session_exercises sx
     JOIN exercises e ON e.id = sx.exercise_id
     JOIN sessions sess ON sess.id = sx.session_id
     WHERE sx.session_id = $1 AND sx.superset_group = $2 AND sess.deleted_at IS NULL
     ORDER BY sx.superset_order, sx.sort_order`,
    [sessionId, exercise.superset_group],
  );
  return members.length ? members : [exercise];
}

export async function addRound(sessionId: string, body: Record<string, unknown>): Promise<SessionDTO> {
  const sxId = cleanText(body.sessionExerciseId, "Exercise", 80);
  await tx(async (client) => {
    const members = await supersetMembers(client, sessionId, sxId);
    const ids = members.map((member) => member.id);
    const last = await rows<{ set_index: number }>(
      client,
      "SELECT set_index FROM sets WHERE session_exercise_id = ANY($1::uuid[]) ORDER BY set_index DESC LIMIT 1",
      [ids],
    );
    const nextIndex = (last[0]?.set_index ?? 0) + 1;
    for (const member of members) {
      const previous = await rows<{ weight_lb: number | null; reps: number | null; note: string | null }>(
        client,
        "SELECT weight_lb, reps, note FROM sets WHERE session_exercise_id = $1 ORDER BY set_index DESC LIMIT 1",
        [member.id],
      );
      await client.query(
        `INSERT INTO sets (id, session_exercise_id, exercise_id, set_index, weight_lb, reps, note, is_pr, migrated)
         VALUES ($1,$2,$3,$4,$5,$6,$7,false,false)`,
        [
          randomUUID(),
          member.id,
          member.exercise_id,
          nextIndex,
          member.is_cardio ? null : num(previous[0]?.weight_lb),
          member.is_cardio ? null : (num(previous[0]?.reps) ?? member.rep_count),
          member.is_cardio ? (previous[0]?.note ?? member.notes) : null,
        ],
      );
    }
  });
  return requireSession(sessionId);
}

export async function removeRound(sessionId: string, body: Record<string, unknown>): Promise<SessionDTO> {
  const sxId = cleanText(body.sessionExerciseId, "Exercise", 80);
  await tx(async (client) => {
    const members = await supersetMembers(client, sessionId, sxId);
    const ids = members.map((member) => member.id);
    const counts = await rows<{ session_exercise_id: string; n: number }>(
      client,
      "SELECT session_exercise_id, COUNT(*)::int AS n FROM sets WHERE session_exercise_id = ANY($1::uuid[]) GROUP BY session_exercise_id",
      [ids],
    );
    if (counts.some((row) => Number(row.n) <= 1) || counts.length < ids.length) {
      throw new HttpError(400, "Keep at least one set");
    }
    const highest = await rows<{ set_index: number }>(
      client,
      "SELECT set_index FROM sets WHERE session_exercise_id = ANY($1::uuid[]) ORDER BY set_index DESC LIMIT 1",
      [ids],
    );
    const index = highest[0]?.set_index;
    if (index == null) throw new HttpError(400, "Keep at least one set");
    const doomed = await rows<{ id: string; exercise_id: string; logged_at: Date | null; is_cardio: boolean }>(
      client,
      `SELECT s.id, s.exercise_id, s.logged_at, sx.is_cardio
       FROM sets s JOIN session_exercises sx ON sx.id = s.session_exercise_id
       WHERE s.session_exercise_id = ANY($1::uuid[]) AND s.set_index = $2`,
      [ids, index],
    );
    await client.query("DELETE FROM sets WHERE id = ANY($1::uuid[])", [doomed.map((set) => set.id)]);
    for (const memberId of ids) {
      const remaining = await rows<{ id: string }>(
        client,
        "SELECT id FROM sets WHERE session_exercise_id = $1 ORDER BY set_index",
        [memberId],
      );
      for (let position = 0; position < remaining.length; position += 1) {
        await client.query("UPDATE sets SET set_index = $1 WHERE id = $2", [position + 1, remaining[position].id]);
      }
    }
    const seen = new Set<string>();
    for (const set of doomed) {
      if (!set.logged_at || set.is_cardio || seen.has(set.exercise_id)) continue;
      seen.add(set.exercise_id);
      await recomputePrs(client, set.exercise_id);
    }
  });
  return requireSession(sessionId);
}

export async function addSet(sxId: string): Promise<SessionDTO> {
  const sessionId = await tx(async (client) => {
    const sx = await rows<SxRow>(
      client,
      `SELECT sx.*, e.pattern_key, e.pattern_label, e.muscles, sess.completed_at
       FROM session_exercises sx
       JOIN exercises e ON e.id = sx.exercise_id
       JOIN sessions sess ON sess.id = sx.session_id
       WHERE sx.id = $1 AND sess.deleted_at IS NULL`,
      [sxId],
    );
    const exercise = sx[0] as (SxRow & { completed_at?: Date | null }) | undefined;
    if (!exercise) throw new HttpError(404, "Exercise not found");
    if (exercise.completed_at) throw new HttpError(400, "This workout is already finished");
    const last = await rows<{ weight_lb: number | null; reps: number | null; note: string | null; set_index: number }>(
      client,
      "SELECT weight_lb, reps, note, set_index FROM sets WHERE session_exercise_id = $1 ORDER BY set_index DESC LIMIT 1",
      [sxId],
    );
    await client.query(
      `INSERT INTO sets (id, session_exercise_id, exercise_id, set_index, weight_lb, reps, note, is_pr)
       VALUES ($1,$2,$3,$4,$5,$6,$7,false)`,
      [
        randomUUID(),
        sxId,
        exercise.exercise_id,
        (last[0]?.set_index ?? 0) + 1,
        exercise.is_cardio ? null : num(last[0]?.weight_lb),
        exercise.is_cardio ? null : (num(last[0]?.reps) ?? exercise.rep_count),
        exercise.is_cardio ? (last[0]?.note ?? exercise.notes) : null,
      ],
    );
    return exercise.session_id;
  });
  return requireSession(sessionId);
}

export async function deleteSet(setId: string): Promise<SessionDTO> {
  const sessionId = await tx(async (client) => {
    const set = await openSet(client, setId);
    const count = await rows<{ n: number }>(
      client,
      "SELECT COUNT(*)::int AS n FROM sets WHERE session_exercise_id = $1",
      [set.session_exercise_id],
    );
    if (Number(count[0]?.n ?? 0) <= 1) throw new HttpError(400, "Keep at least one set");
    await client.query("DELETE FROM sets WHERE id = $1", [setId]);
    const remaining = await rows<{ id: string }>(
      client,
      "SELECT id FROM sets WHERE session_exercise_id = $1 ORDER BY set_index",
      [set.session_exercise_id],
    );
    for (let index = 0; index < remaining.length; index += 1) {
      await client.query("UPDATE sets SET set_index = $1 WHERE id = $2", [index + 1, remaining[index].id]);
    }
    if (set.logged_at && !set.is_cardio) await recomputePrs(client, set.exercise_id);
    return set.session_id;
  });
  return requireSession(sessionId);
}

function slugId(name: string): string {
  const base = name.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "").slice(0, 36) || "exercise";
  return `${base}-${randomUUID().slice(0, 8)}`;
}

export async function swapExercise(sessionId: string, body: Record<string, unknown>): Promise<SessionDTO> {
  await tx(async (client) => {
    const sxId = cleanText(body.sessionExerciseId, "Exercise", 80);
    const scope = body.scope === "default" ? "default" : body.scope === "today" ? "today" : null;
    if (!scope) throw new HttpError(400, "Choose just today or make it the default");
    const current = await rows<SxRow & { completed_at: Date | null }>(
      client,
      `SELECT sx.*, e.pattern_key, e.pattern_label, e.muscles, sess.completed_at
       FROM session_exercises sx
       JOIN exercises e ON e.id = sx.exercise_id
       JOIN sessions sess ON sess.id = sx.session_id
       WHERE sx.id = $1 AND sx.session_id = $2 AND sess.deleted_at IS NULL`,
      [sxId, sessionId],
    );
    const exercise = current[0];
    if (!exercise) throw new HttpError(404, "Exercise not found");
    if (exercise.completed_at) throw new HttpError(400, "This workout is already finished");
    if (exercise.is_cardio) throw new HttpError(400, "Cardio stays as written");

    let nextId = typeof body.exerciseId === "string" ? body.exerciseId : "";
    const custom = typeof body.customName === "string" ? body.customName.trim() : "";
    if (custom) {
      const catalog = await rows<{ id: string; name: string; is_cardio: boolean }>(client, "SELECT id, name, is_cardio FROM exercises");
      const exact = catalog.find((item) => normalizeName(item.name) === normalizeName(custom.slice(0, 80)));
      const ranked = rankNames(custom, catalog.filter((item) => !item.is_cardio));
      const close = exact ?? nearDuplicate(ranked);
      if (close === "tie") {
        const names = ranked.filter((item) => item.score >= 84).slice(0, 3).map((item) => item.name);
        throw new HttpError(409, `That looks like ${names.join(", ")}. Pick one.`);
      }
      const chosen = close && "id" in close ? catalog.find((item) => item.id === close.id) : undefined;
      if (chosen) {
        if (chosen.is_cardio) throw new HttpError(400, "Pick a lifting exercise");
        nextId = chosen.id;
      } else {
        nextId = slugId(custom);
        await client.query(
          `INSERT INTO exercises (id, name, pattern_key, pattern_label, muscles, is_cardio, measure)
           VALUES ($1,$2,$3,$4,$5,false,$6)`,
          [nextId, custom.slice(0, 80), exercise.pattern_key, exercise.pattern_label, exercise.muscles, exercise.measure],
        );
      }
    }
    if (!nextId) throw new HttpError(400, "Pick an exercise");
    const next = await rows<{ id: string; name: string; is_cardio: boolean }>(
      client,
      "SELECT id, name, is_cardio FROM exercises WHERE id = $1",
      [nextId],
    );
    if (!next[0] || next[0].is_cardio) throw new HttpError(400, "Pick a lifting exercise");

    const logged = await rows<{ n: number }>(
      client,
      "SELECT COUNT(*)::int AS n FROM sets WHERE session_exercise_id = $1 AND logged_at IS NOT NULL",
      [sxId],
    );
    const loggedCount = Number(logged[0]?.n ?? 0);
    const last = await rows<{ weight_lb: number | null }>(
      client,
      "SELECT weight_lb FROM sets WHERE exercise_id = $1 AND logged_at IS NOT NULL ORDER BY logged_at DESC LIMIT 1",
      [nextId],
    );
    const weight = last[0] ? num(last[0].weight_lb) : null;

    if (loggedCount === 0) {
      await client.query("UPDATE session_exercises SET exercise_id = $1, name = $2 WHERE id = $3", [nextId, next[0].name, sxId]);
      await client.query(
        "UPDATE sets SET exercise_id = $1, weight_lb = $2, reps = $3 WHERE session_exercise_id = $4 AND logged_at IS NULL",
        [nextId, weight, exercise.rep_count, sxId],
      );
    } else {
      await client.query("DELETE FROM sets WHERE session_exercise_id = $1 AND logged_at IS NULL", [sxId]);
      await client.query(
        "UPDATE session_exercises SET sort_order = sort_order + 1 WHERE session_id = $1 AND sort_order > $2",
        [sessionId, exercise.sort_order],
      );
      const newId = randomUUID();
      const remaining = Math.max(1, exercise.sets - loggedCount);
      await client.query(
        `INSERT INTO session_exercises (
           id, session_id, program_exercise_id, exercise_id, name, sort_order, sets, reps_label, rep_count,
           measure, per_side, notes, is_cardio, cardio_min, superset_group, superset_order
         ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,false,$13,$14,$15)`,
        [
          newId,
          sessionId,
          exercise.program_exercise_id,
          nextId,
          next[0].name,
          exercise.sort_order + 1,
          remaining,
          exercise.reps_label,
          exercise.rep_count,
          exercise.measure,
          exercise.per_side,
          exercise.notes,
          exercise.cardio_min,
          exercise.superset_group,
          exercise.superset_order,
        ],
      );
      for (let index = 1; index <= remaining; index += 1) {
        await client.query(
          `INSERT INTO sets (id, session_exercise_id, exercise_id, set_index, weight_lb, reps, is_pr)
           VALUES ($1,$2,$3,$4,$5,$6,false)`,
          [randomUUID(), newId, nextId, index, weight, exercise.rep_count],
        );
      }
    }
    if (scope === "default" && exercise.program_exercise_id) {
      await client.query("UPDATE program_exercises SET exercise_id = $1 WHERE id = $2", [nextId, exercise.program_exercise_id]);
    }
    if (nextId !== exercise.exercise_id) {
      await client.query(
        `INSERT INTO exercise_swaps (id, session_id, from_exercise_id, to_exercise_id, from_name, to_name, session_date)
         VALUES ($1,$2,$3,$4,$5,$6,(SELECT (started_at AT TIME ZONE 'America/Boise')::date FROM sessions WHERE id = $2))`,
        [randomUUID(), sessionId, exercise.exercise_id, nextId, exercise.name, next[0].name],
      );
    }
  });
  return requireSession(sessionId);
}

export async function suggestExercises(query: unknown, fromExerciseId?: unknown): Promise<{ suggestions: { id: string; name: string; logged: boolean; swapped: boolean }[] }> {
  const text = typeof query === "string" ? query.trim() : "";
  const fromId = typeof fromExerciseId === "string" ? fromExerciseId : "";
  const catalog = await rows<{ id: string; name: string; is_cardio: boolean }>(pool, "SELECT id, name, is_cardio FROM exercises ORDER BY name");
  const lifting = catalog.filter((item) => !item.is_cardio);
  const logged = await rows<{ exercise_id: string; at: Date }>(
    pool,
    `SELECT s.exercise_id, MAX(s.logged_at) AS at
     FROM sets s
     JOIN session_exercises sx ON sx.id = s.session_exercise_id
     JOIN sessions sess ON sess.id = sx.session_id
     WHERE s.logged_at IS NOT NULL AND sess.deleted_at IS NULL
     GROUP BY s.exercise_id
     ORDER BY at DESC`,
  );
  const loggedIds = new Set(logged.map((row) => row.exercise_id));
  const prior = fromId
    ? await rows<{ id: string }>(
        pool,
        `SELECT to_exercise_id AS id, COUNT(*)::int AS n, MAX(created_at) AS at
         FROM exercise_swaps
         WHERE from_exercise_id = $1
         GROUP BY to_exercise_id
         ORDER BY n DESC, at DESC`,
        [fromId],
      )
    : [];
  const swapped = new Set(prior.map((row) => row.id));
  const byId = new Map(lifting.map((item) => [item.id, item]));
  const pack = (id: string) => {
    const item = byId.get(id);
    if (!item || id === fromId) return null;
    return { id: item.id, name: item.name, logged: loggedIds.has(item.id), swapped: swapped.has(item.id) };
  };
  if (text.length < 1) {
    const suggestions = [];
    const seen = new Set<string>();
    const ordered = [...prior.map((row) => row.id), ...logged.map((row) => row.exercise_id)];
    for (const id of ordered) {
      if (seen.has(id)) continue;
      const item = pack(id);
      if (!item) continue;
      seen.add(id);
      suggestions.push(item);
      if (suggestions.length >= 8) break;
    }
    return { suggestions };
  }
  const ranked = rankNames(text, lifting);
  ranked.sort((a, b) => Number(swapped.has(b.id)) - Number(swapped.has(a.id)) || Number(loggedIds.has(b.id)) - Number(loggedIds.has(a.id)) || b.score - a.score || a.name.localeCompare(b.name));
  return {
    suggestions: ranked.slice(0, 8).map((item) => ({ id: item.id, name: item.name, logged: loggedIds.has(item.id), swapped: swapped.has(item.id) })),
  };
}

function snapOf(exercise: {
  exercise_id: string;
  name: string;
  sets: number;
  reps_label: string;
  rep_count: number;
  per_side: boolean;
  notes: string | null;
  measure: string;
  is_cardio: boolean;
  cardio_min: number | null;
}): GymSnap {
  return {
    exerciseId: exercise.exercise_id,
    name: exercise.name,
    sets: Number(exercise.sets),
    repsLabel: exercise.reps_label,
    repCount: Number(exercise.rep_count),
    perSide: Boolean(exercise.per_side),
    notes: exercise.notes,
    measure: exercise.measure,
    isCardio: Boolean(exercise.is_cardio),
    cardioMin: exercise.cardio_min,
  };
}

async function restoreOpenFeel(client: Queryable, sessionId: string): Promise<void> {
  const exercises = await rows<{ id: string; feel_base: GymSnap | string | null }>(
    client,
    "SELECT id, feel_base FROM session_exercises WHERE session_id = $1 AND feel_base IS NOT NULL",
    [sessionId],
  );
  for (const exercise of exercises) {
    const base = asSnap(exercise.feel_base);
    if (!base) continue;
    const logged = await rows<{ n: number }>(
      client,
      "SELECT COUNT(*)::int AS n FROM sets WHERE session_exercise_id = $1 AND logged_at IS NOT NULL",
      [exercise.id],
    );
    if (Number(logged[0]?.n ?? 0) > 0) continue;
    await rewriteOpenExercise(client, exercise.id, base);
    await client.query("UPDATE session_exercises SET feel_base = NULL WHERE id = $1", [exercise.id]);
  }
}

async function applyBackFeel(client: Queryable, sessionId: string, feel: BackFeel, onlyNew = false): Promise<void> {
  if (feel === "ok") {
    await restoreOpenFeel(client, sessionId);
    return;
  }
  const exercises = await rows<{
    id: string;
    exercise_id: string;
    name: string;
    sets: number;
    reps_label: string;
    rep_count: number;
    per_side: boolean;
    notes: string | null;
    measure: string;
    is_cardio: boolean;
    cardio_min: number | null;
    feel_base: GymSnap | string | null;
  }>(
    client,
    `SELECT id, exercise_id, name, sets, reps_label, rep_count, per_side, notes, measure, is_cardio, cardio_min, feel_base
     FROM session_exercises WHERE session_id = $1 AND is_cardio = false`,
    [sessionId],
  );
  for (const exercise of exercises) {
    const logged = await rows<{ n: number }>(
      client,
      "SELECT COUNT(*)::int AS n FROM sets WHERE session_exercise_id = $1 AND logged_at IS NOT NULL",
      [exercise.id],
    );
    if (Number(logged[0]?.n ?? 0) > 0) continue;
    if (onlyNew && exercise.feel_base) continue;
    const base = asSnap(exercise.feel_base) ?? snapOf(exercise);
    if (!exercise.feel_base) {
      await client.query("UPDATE session_exercises SET feel_base = $1::jsonb WHERE id = $2", [JSON.stringify(base), exercise.id]);
    }
    const flags = await rows<{ spine_load: boolean | null; back_friendly: boolean | null; gentle_exercise_id: string | null; gentle_name: string | null }>(
      client,
      `SELECT e.spine_load, e.back_friendly, e.gentle_exercise_id, g.name AS gentle_name
       FROM exercises e
       LEFT JOIN exercises g ON g.id = e.gentle_exercise_id
       WHERE e.id = $1`,
      [base.exerciseId],
    );
    const flag = flags[0];
    const change = flareAdjustment(
      {
        sets: base.sets,
        spineLoad: Boolean(flag?.spine_load),
        backFriendly: flag?.back_friendly !== false,
        gentleId: flag?.gentle_exercise_id ?? null,
      },
      feel,
    );
    const next: GymSnap = {
      ...base,
      sets: change.dropSet ? Math.max(1, base.sets - 1) : base.sets,
    };
    if (change.swapTo && flag?.gentle_name) {
      next.exerciseId = change.swapTo;
      next.name = flag.gentle_name;
    }
    if (next.exerciseId === exercise.exercise_id && next.sets === Number(exercise.sets) && next.name === exercise.name) continue;
    await rewriteOpenExercise(client, exercise.id, next);
  }
}

export async function setBackFeel(sessionId: string, feel: BackFeel): Promise<SessionDTO> {
  await tx(async (client) => {
    const found = await rows<{ id: string; completed_at: Date | null }>(
      client,
      "SELECT id, completed_at FROM sessions WHERE id = $1 AND deleted_at IS NULL",
      [sessionId],
    );
    if (!found[0]) throw new HttpError(404, "Workout not found");
    if (found[0].completed_at) throw new HttpError(400, "This workout is already finished");
    await client.query("UPDATE sessions SET back_feel = $1, back_hurting = $2 WHERE id = $3", [feel, feel === "hurting", sessionId]);
    await applyBackFeel(client, sessionId, feel);
  });
  return requireSession(sessionId);
}

export async function setBackHurting(sessionId: string, hurting: boolean): Promise<SessionDTO> {
  return setBackFeel(sessionId, hurting ? "hurting" : "ok");
}

export async function acceptHint(sessionId: string, body: Record<string, unknown>): Promise<SessionDTO> {
  const sxId = cleanText(body.sessionExerciseId, "Exercise", 80);
  const kind = body.kind === "swap" ? "swap" : body.kind === "weight" ? "weight" : null;
  if (!kind) throw new HttpError(400, "Choose a hint");
  if (kind === "weight") {
    const weight = readNumber(body.weightLb, "Weight", 2000);
    await pool.query(
      `UPDATE sets SET weight_lb = $1
       WHERE session_exercise_id = $2 AND logged_at IS NULL
         AND session_exercise_id IN (SELECT id FROM session_exercises WHERE session_id = $3)`,
      [weight, sxId, sessionId],
    );
    return requireSession(sessionId);
  }
  return swapExercise(sessionId, {
    sessionExerciseId: sxId,
    exerciseId: body.exerciseId,
    scope: "today",
  });
}

export async function logExerciseSets(sessionExerciseId: string): Promise<SessionDTO> {
  const sessionId = await tx(async (client) => {
    const found = await rows<{ session_id: string; exercise_id: string; is_cardio: boolean; completed_at: Date | null }>(
      client,
      `SELECT sx.session_id, sx.exercise_id, sx.is_cardio, sess.completed_at
       FROM session_exercises sx JOIN sessions sess ON sess.id = sx.session_id
       WHERE sx.id = $1 AND sess.deleted_at IS NULL FOR UPDATE OF sess`,
      [sessionExerciseId],
    );
    const exercise = found[0];
    if (!exercise) throw new HttpError(404, "Exercise not found");
    if (exercise.completed_at) throw new HttpError(400, "This workout is already finished");
    const open = await rows<{ id: string; weight_lb: number | null; reps: number | null; duration_sec: number | null }>(
      client,
      "SELECT id, weight_lb, reps, duration_sec FROM sets WHERE session_exercise_id = $1 AND logged_at IS NULL AND skipped = false ORDER BY set_index",
      [sessionExerciseId],
    );
    if (!open.length) throw new HttpError(400, "Those sets are already logged");
    for (const set of open) {
      if (exercise.is_cardio) {
        const seconds = set.duration_sec && set.duration_sec > 0 ? set.duration_sec : 60;
        await client.query(
          "UPDATE sets SET duration_sec = $1, logged_at = now(), place = (SELECT place FROM sessions WHERE id = $2) WHERE id = $3",
          [seconds, exercise.session_id, set.id],
        );
      } else {
        if (set.weight_lb == null || set.reps == null || Number(set.reps) <= 0) throw new HttpError(400, "Enter the weight and reps");
        await client.query(
          "UPDATE sets SET logged_at = now(), place = (SELECT place FROM sessions WHERE id = $2) WHERE id = $1",
          [set.id, exercise.session_id],
        );
      }
    }
    if (!exercise.is_cardio) await recomputePrs(client, exercise.exercise_id);
    return exercise.session_id;
  });
  return requireSession(sessionId);
}


async function addCatchupSets(client: Queryable, sessionId: string, exerciseId: string, sets: number): Promise<void> {
  const placeRow = await rows<{ place: string | null }>(client, "SELECT place FROM sessions WHERE id = $1", [sessionId]);
  const home = placeRow[0]?.place === "home";
  const existing = await rows<{ id: string; sets: number; rep_count: number; is_cardio: boolean }>(
    client,
    "SELECT id, sets, rep_count, is_cardio FROM session_exercises WHERE session_id = $1 AND exercise_id = $2 LIMIT 1",
    [sessionId, exerciseId],
  );
  if (existing[0]) {
    const max = await rows<{ n: number }>(client, "SELECT COALESCE(MAX(set_index), 0)::int AS n FROM sets WHERE session_exercise_id = $1", [existing[0].id]);
    const history = await loggedSets(client, [exerciseId]);
    const weight = existing[0].is_cardio ? null : latestLoggedWeight(stampHistory(history), exerciseId);
    for (let index = 1; index <= sets; index += 1) {
      await client.query(
        `INSERT INTO sets (id, session_exercise_id, exercise_id, set_index, weight_lb, reps, note, is_pr)
         VALUES ($1,$2,$3,$4,$5,$6,null,false)`,
        [randomUUID(), existing[0].id, exerciseId, Number(max[0]?.n ?? 0) + index, weight, existing[0].is_cardio ? null : existing[0].rep_count],
      );
    }
    await client.query("UPDATE session_exercises SET sets = sets + $1 WHERE id = $2", [sets, existing[0].id]);
    return;
  }
  const info = await rows<{
    name: string;
    measure: string;
    reps_label: string | null;
    rep_count: number | null;
    per_side: boolean | null;
    notes: string | null;
    is_cardio: boolean | null;
    home_exercise_id: string | null;
    home_name: string | null;
    home_reps_label: string | null;
    home_rep_count: number | null;
    home_per_side: boolean | null;
    home_notes: string | null;
    home_measure: string | null;
  }>(
    client,
    `SELECT e.name, e.measure, pe.reps_label, pe.rep_count, pe.per_side, pe.notes, pe.is_cardio,
            pe.home_exercise_id, h.name AS home_name, pe.home_reps_label, pe.home_rep_count, pe.home_per_side, pe.home_notes, pe.home_measure
     FROM exercises e
     LEFT JOIN program_exercises pe ON pe.exercise_id = e.id
     LEFT JOIN exercises h ON h.id = pe.home_exercise_id
     WHERE e.id = $1
     ORDER BY pe.day_id NULLS LAST
     LIMIT 1`,
    [exerciseId],
  );
  const exercise = info[0];
  if (!exercise) return;
  const useHome = home && exercise.home_exercise_id && exercise.home_name;
  const chosenId = useHome ? exercise.home_exercise_id! : exerciseId;
  const chosenName = useHome ? exercise.home_name! : exercise.name;
  const order = await rows<{ n: number }>(client, "SELECT COALESCE(MAX(sort_order), -1)::int AS n FROM session_exercises WHERE session_id = $1", [sessionId]);
  const sxId = randomUUID();
  const repCount = useHome ? exercise.home_rep_count ?? exercise.rep_count ?? 10 : exercise.rep_count ?? 10;
  const repsLabel = useHome ? exercise.home_reps_label ?? exercise.reps_label ?? "8–12" : exercise.reps_label ?? "8–12";
  await client.query(
    `INSERT INTO session_exercises (
       id, session_id, program_exercise_id, exercise_id, name, sort_order, sets, reps_label, rep_count,
       measure, per_side, notes, is_cardio, cardio_min
     ) VALUES ($1,$2,NULL,$3,$4,$5,$6,$7,$8,$9,$10,$11,false,NULL)`,
    [
      sxId,
      sessionId,
      chosenId,
      chosenName,
      Number(order[0]?.n ?? -1) + 1,
      sets,
      repsLabel,
      repCount,
      useHome ? exercise.home_measure ?? exercise.measure : exercise.measure,
      useHome ? Boolean(exercise.home_per_side) : Boolean(exercise.per_side),
      useHome ? exercise.home_notes : exercise.notes,
    ],
  );
  const history = await loggedSets(client, [chosenId]);
  const weight = latestLoggedWeight(stampHistory(history), chosenId);
  for (let index = 1; index <= sets; index += 1) {
    await client.query(
      `INSERT INTO sets (id, session_exercise_id, exercise_id, set_index, weight_lb, reps, note, is_pr)
       VALUES ($1,$2,$3,$4,$5,$6,null,false)`,
      [randomUUID(), sxId, chosenId, index, weight, repCount],
    );
  }
}

async function applyAcceptedCatchups(client: Queryable, sessionId: string, dayId: string, weekStart: string): Promise<void> {
  const pending = await rows<{ id: string; exercise_id: string; sets: number }>(
    client,
    `SELECT id, exercise_id, sets FROM catchup_offers
     WHERE week_start = $1 AND day_id = $2 AND status = 'accepted' AND applied = false`,
    [weekStart, dayId],
  );
  for (const offer of pending) {
    await addCatchupSets(client, sessionId, offer.exercise_id, offer.sets);
    await client.query("UPDATE catchup_offers SET applied = true WHERE id = $1", [offer.id]);
  }
  if (pending.length) await flareAdded(client, sessionId);
}

async function flareAdded(client: Queryable, sessionId: string): Promise<void> {
  const feelRow = await rows<{ back_feel: string | null; back_hurting: boolean | null }>(
    client,
    "SELECT back_feel, back_hurting FROM sessions WHERE id = $1",
    [sessionId],
  );
  const feel: BackFeel = feelRow[0]?.back_hurting ? "hurting" : readBackFeel(feelRow[0]?.back_feel);
  if (feel !== "ok") await applyBackFeel(client, sessionId, feel, true);
}

async function syncCatchups(weekStart: string, groups: CoverageGroup[]): Promise<CatchupOfferDTO[]> {
  if (await lighterWeek(weekStart)) {
    await pool.query("DELETE FROM catchup_offers WHERE week_start = $1 AND status = 'open'", [weekStart]);
    return [];
  }
  const days = await rows<{ id: string; name: string }>(
    pool,
    "SELECT id, name FROM program_days WHERE archived = false ORDER BY sort_order, id",
  );
  const sessions = await rows<{ day_id: string | null; completed_at: Date | null }>(
    pool,
    "SELECT day_id, completed_at FROM sessions WHERE week_start = $1 AND deleted_at IS NULL AND day_id IS NOT NULL",
    [weekStart],
  );
  const statuses = days.map((day) => {
    const mine = sessions.filter((session) => session.day_id === day.id);
    if (mine.some((session) => !session.completed_at)) return { dayId: day.id, status: "in_progress" as const };
    if (mine.some((session) => session.completed_at)) return { dayId: day.id, status: "done" as const };
    return { dayId: day.id, status: "todo" as const };
  });
  const nextId = suggestedDayId(statuses);
  const next = days.find((day) => day.id === nextId) ?? null;
  if (!next) {
    await pool.query("DELETE FROM catchup_offers WHERE week_start = $1 AND status = 'open'", [weekStart]);
    return [];
  }
  const onDay = await rows<{ exercise_id: string; primary_muscles: string[] | null }>(
    pool,
    `SELECT pe.exercise_id, e.primary_muscles
     FROM program_exercises pe
     JOIN exercises e ON e.id = pe.exercise_id
     WHERE pe.day_id = $1`,
    [next.id],
  );
  const picks = planCatchups({
    groups,
    menu: QUICK_MENU.map((item) => ({ muscle: item.muscle, exerciseId: item.exerciseId })),
    onDay: onDay.map((row) => ({ exerciseId: row.exercise_id, primary: row.primary_muscles ?? [] })),
  });
  const muscles = picks.map((pick) => pick.muscle);
  await pool.query(
    "DELETE FROM catchup_offers WHERE week_start = $1 AND status = 'open' AND NOT (muscle = ANY($2::text[]))",
    [weekStart, muscles],
  );
  for (const pick of picks) {
    await pool.query(
      `INSERT INTO catchup_offers (id, week_start, day_id, muscle, exercise_id, sets)
       VALUES ($1,$2,$3,$4,$5,$6)
       ON CONFLICT (week_start, muscle) DO UPDATE
         SET day_id = EXCLUDED.day_id, exercise_id = EXCLUDED.exercise_id, sets = EXCLUDED.sets
         WHERE catchup_offers.status = 'open'`,
      [randomUUID(), weekStart, next.id, pick.muscle, pick.exerciseId, pick.sets],
    );
  }
  const open = await rows<{ id: string; day_id: string; muscle: string; exercise_id: string; sets: number; day_name: string; exercise_name: string }>(
    pool,
    `SELECT o.id, o.day_id, o.muscle, o.exercise_id, o.sets, d.name AS day_name, e.name AS exercise_name
     FROM catchup_offers o
     JOIN program_days d ON d.id = o.day_id
     JOIN exercises e ON e.id = o.exercise_id
     WHERE o.week_start = $1 AND o.status = 'open'
     ORDER BY o.created_at`,
    [weekStart],
  );
  const offers: CatchupOfferDTO[] = [];
  for (const row of open) {
    if (!isMuscleId(row.muscle)) continue;
    offers.push({
      id: row.id,
      dayId: row.day_id,
      dayName: row.day_name,
      muscle: row.muscle,
      label: MUSCLE_LABELS[row.muscle],
      exerciseId: row.exercise_id,
      exerciseName: row.exercise_name,
      sets: Number(row.sets),
    });
  }
  return offers;
}

export async function getCoverage(asOf?: string, sessionId?: string): Promise<{ weekStart: string; groups: (CoverageGroup & { sessionSets: number })[]; catchups: CatchupOfferDTO[] }> {
  const date = asOf && asOf.length ? readDate(asOf) : civilDate(new Date());
  const weekStart = weekStartCivil(date);
  const weekEnd = addDays(weekStart, 6);
  const targets = await rows<{ muscle: string; min_sets: number; max_sets: number }>(pool, "SELECT muscle, min_sets, max_sets FROM muscle_targets");
  const lighter = await lighterWeek(weekStart);
  const usable: MuscleTarget[] = (targets.length ? targets : DEFAULT_MUSCLE_TARGETS.map((item) => ({ muscle: item.muscle, min_sets: item.minSets, max_sets: item.maxSets })))
    .filter((item) => isMuscleId(item.muscle))
    .map((item) => {
      const minSets = Number(item.min_sets ?? (item as { minSets?: number }).minSets);
      const maxSets = Number(item.max_sets ?? (item as { maxSets?: number }).maxSets);
      return {
        muscle: item.muscle as MuscleTarget["muscle"],
        minSets: lighter ? deloadSetCount(minSets) : minSets,
        maxSets: lighter ? Math.max(deloadSetCount(minSets), deloadSetCount(maxSets)) : maxSets,
      };
    });
  const logged = await rows<{ exercise_id: string; at: Date; session_id: string; primary_muscles: string[] | null; secondary_muscles: string[] | null }>(
    pool,
    `SELECT s.exercise_id, s.logged_at AS at, sess.id AS session_id, e.primary_muscles, e.secondary_muscles
     FROM sets s
     JOIN session_exercises sx ON sx.id = s.session_exercise_id
     JOIN sessions sess ON sess.id = sx.session_id
     JOIN exercises e ON e.id = s.exercise_id
     WHERE s.logged_at IS NOT NULL AND sess.deleted_at IS NULL
       AND (s.logged_at AT TIME ZONE 'America/Boise')::date BETWEEN $1::date AND $2::date`,
    [weekStart, weekEnd],
  );
  const shaped = (rowsIn: typeof logged) =>
    rowsIn.map((row) => ({
      exerciseId: row.exercise_id,
      at: civilDate(row.at),
      primary: row.primary_muscles ?? [],
      secondary: row.secondary_muscles ?? [],
    }));
  const groups = coverageFromSets(shaped(logged), usable, date).sort((a, b) => Number(b.behind) - Number(a.behind) || a.sets / a.minSets - b.sets / b.minSets);
  const sessionGroups = coverageFromSets(shaped(logged.filter((row) => sessionId && row.session_id === sessionId)), usable, date);
  const sessionByMuscle = new Map(sessionGroups.map((group) => [group.muscle, group.sets]));
  const catchups = await syncCatchups(weekStart, groups);
  return {
    weekStart,
    groups: groups.map((group) => ({ ...group, sessionSets: sessionByMuscle.get(group.muscle) ?? 0 })),
    catchups,
  };
}

export async function acceptCatchup(id: string): Promise<{ offer: CatchupOfferDTO; session: SessionDTO | null }> {
  const sessionId = await tx(async (client) => {
    const found = await rows<{ id: string; week_start: string; day_id: string; exercise_id: string; sets: number; status: string; applied: boolean }>(
      client,
      "SELECT id, week_start::text AS week_start, day_id, exercise_id, sets, status, applied FROM catchup_offers WHERE id = $1",
      [id],
    );
    const offer = found[0];
    if (!offer) throw new HttpError(404, "That suggestion is gone");
    if (offer.status !== "open") throw new HttpError(400, "That suggestion was already handled");
    const open = await rows<{ id: string }>(
      client,
      `SELECT id FROM sessions
       WHERE day_id = $1 AND week_start = $2 AND completed_at IS NULL AND deleted_at IS NULL
       ORDER BY started_at DESC LIMIT 1`,
      [offer.day_id, offer.week_start],
    );
    if (open[0]) {
      await addCatchupSets(client, open[0].id, offer.exercise_id, offer.sets);
      await client.query("UPDATE catchup_offers SET status = 'accepted', applied = true WHERE id = $1", [offer.id]);
      await flareAdded(client, open[0].id);
      return open[0].id;
    }
    await client.query("UPDATE catchup_offers SET status = 'accepted', applied = false WHERE id = $1", [offer.id]);
    return null;
  });
  const coverage = await getCoverage();
  const offer = coverage.catchups.find((item) => item.id === id);
  const saved = await rows<{ day_id: string; exercise_id: string; sets: number; muscle: string; day_name: string; exercise_name: string }>(
    pool,
    `SELECT o.day_id, o.exercise_id, o.sets, o.muscle, d.name AS day_name, e.name AS exercise_name
     FROM catchup_offers o
     JOIN program_days d ON d.id = o.day_id
     JOIN exercises e ON e.id = o.exercise_id
     WHERE o.id = $1`,
    [id],
  );
  const row = saved[0];
  if (!row || !isMuscleId(row.muscle)) throw new HttpError(404, "That suggestion is gone");
  return {
    offer: offer ?? {
      id,
      dayId: row.day_id,
      dayName: row.day_name,
      muscle: row.muscle,
      label: MUSCLE_LABELS[row.muscle],
      exerciseId: row.exercise_id,
      exerciseName: row.exercise_name,
      sets: Number(row.sets),
    },
    session: sessionId ? await requireSession(sessionId) : null,
  };
}

export async function dismissCatchup(id: string): Promise<{ ok: true; id: string; status: "dismissed" }> {
  const found = await rows<{ id: string }>(
    pool,
    "UPDATE catchup_offers SET status = 'dismissed' WHERE id = $1 AND status = 'open' RETURNING id",
    [id],
  );
  if (!found[0]) throw new HttpError(404, "That suggestion is gone");
  return { ok: true, id, status: "dismissed" };
}

export async function updateMuscleTags(exerciseId: string, primary: unknown, secondary: unknown): Promise<{ id: string; primary: string[]; secondary: string[] }> {
  const main = Array.isArray(primary) ? primary.filter((item): item is string => typeof item === "string" && isMuscleId(item)) : [];
  const help = Array.isArray(secondary) ? secondary.filter((item): item is string => typeof item === "string" && isMuscleId(item)) : [];
  const found = await rows<{ id: string }>(
    pool,
    "UPDATE exercises SET primary_muscles = $2::text[], secondary_muscles = $3::text[] WHERE id = $1 RETURNING id",
    [exerciseId, main, help],
  );
  if (!found[0]) throw new HttpError(404, "Exercise not found");
  return { id: exerciseId, primary: main, secondary: help };
}

export async function updateMuscleTarget(muscle: string, minSets: number, maxSets: number): Promise<MuscleTarget> {
  if (!isMuscleId(muscle)) throw new HttpError(400, "That muscle group isn't one Steady tracks");
  if (minSets < 0 || maxSets < minSets || maxSets > 40) throw new HttpError(400, "Those targets look off");
  await pool.query(
    `INSERT INTO muscle_targets (muscle, min_sets, max_sets) VALUES ($1,$2,$3)
     ON CONFLICT (muscle) DO UPDATE SET min_sets = EXCLUDED.min_sets, max_sets = EXCLUDED.max_sets`,
    [muscle, minSets, maxSets],
  );
  return { muscle, minSets, maxSets };
}

export async function startQuickWorkout(body: Record<string, unknown>): Promise<SessionDTO> {
  const place = body.place === "home" ? "home" : "gym";
  const backHurting = body.backHurting === true;
  const coverage = await getCoverage();
  const behind = coverage.groups.filter((group) => group.behind);
  const ordered = (behind.length ? behind : coverage.groups).map((group) => group.muscle);
  const picked: { exerciseId: string; sets: number }[] = [];
  for (const muscle of ordered) {
    const menu = QUICK_MENU.find((item) => item.muscle === muscle);
    if (!menu) continue;
    const exerciseId = backHurting ? menu.gentleId : menu.exerciseId;
    if (picked.some((item) => item.exerciseId === exerciseId)) continue;
    picked.push({ exerciseId, sets: backHurting ? menu.gentleSets : menu.sets });
    if (picked.length >= 4) break;
  }
  if (!picked.length) throw new HttpError(400, "No quick workout to build yet");
  const id = await tx(async (client) => {
    await client.query("SELECT pg_advisory_xact_lock(hashtext('steady:workout-start'))");
    const sessionId = randomUUID();
    const weekStart = weekStartCivil(civilDate(new Date()));
    const lighter = await lighterWeek(weekStart, client);
    await client.query(
      `INSERT INTO sessions (id, day_id, name, started_at, week_start, sample, place, back_hurting, back_feel, quick)
       VALUES ($1, NULL, $2, now(), $3, false, $4, $5, $6, true)`,
      [sessionId, backHurting ? "Gentle reset" : "Quick workout", weekStart, place, backHurting, backHurting ? "hurting" : "ok"],
    );
    let order = 0;
    for (const item of picked) {
      const info = await rows<{ name: string; measure: string; is_cardio: boolean }>(client, "SELECT name, measure, is_cardio FROM exercises WHERE id = $1", [item.exerciseId]);
      const exercise = info[0];
      if (!exercise) continue;
      const useHome = place === "home";
      const home = useHome
        ? await rows<{ home_exercise_id: string; name: string; home_sets: number | null; home_reps_label: string | null; home_rep_count: number | null; home_notes: string | null; home_measure: string | null; home_per_side: boolean | null }>(
            client,
            `SELECT pe.home_exercise_id, h.name, pe.home_sets, pe.home_reps_label, pe.home_rep_count, pe.home_notes, pe.home_measure, pe.home_per_side
             FROM program_exercises pe JOIN exercises h ON h.id = pe.home_exercise_id
             JOIN program_days d ON d.id = pe.day_id
             WHERE pe.exercise_id = $1 AND d.archived = false AND pe.home_exercise_id IS NOT NULL
             LIMIT 1`,
            [item.exerciseId],
          )
        : [];
      const chosenId = home[0]?.home_exercise_id ?? item.exerciseId;
      const chosenName = home[0]?.name ?? exercise.name;
      const rawSets = home[0]?.home_sets ?? item.sets;
      const sets = lighter ? deloadSetCount(rawSets) : rawSets;
      const reps = home[0]?.home_rep_count ?? 10;
      const repsLabel = home[0]?.home_reps_label ?? String(reps);
      const sxId = randomUUID();
      await client.query(
        `INSERT INTO session_exercises (
           id, session_id, exercise_id, name, sort_order, sets, reps_label, rep_count, measure, per_side, notes, is_cardio
         ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)`,
        [
          sxId,
          sessionId,
          chosenId,
          chosenName,
          order,
          sets,
          repsLabel,
          reps,
          home[0]?.home_measure ?? exercise.measure,
          Boolean(home[0]?.home_per_side),
          home[0]?.home_notes ?? null,
          exercise.is_cardio,
        ],
      );
      const last = await rows<{ weight_lb: number | null }>(
        client,
        "SELECT weight_lb FROM sets WHERE exercise_id = $1 AND logged_at IS NOT NULL ORDER BY logged_at DESC LIMIT 1",
        [chosenId],
      );
      for (let index = 1; index <= sets; index += 1) {
        await client.query(
          `INSERT INTO sets (id, session_exercise_id, exercise_id, set_index, weight_lb, reps, is_pr)
           VALUES ($1,$2,$3,$4,$5,$6,false)`,
          [randomUUID(), sxId, chosenId, index, exercise.is_cardio ? null : num(last[0]?.weight_lb), exercise.is_cardio ? null : reps],
        );
      }
      order += 1;
    }
    await finishEarlierWorkouts(client, sessionId);
    return sessionId;
  });
  return requireSession(id);
}

async function exerciseScope(client: Queryable, sessionId: string, sxId: string, pair: boolean) {
  const found = await rows<SxRow & { completed_at: Date | null }>(
    client,
    `SELECT sx.*, e.pattern_key, e.pattern_label, e.muscles, sess.completed_at
     FROM session_exercises sx
     JOIN exercises e ON e.id = sx.exercise_id
     JOIN sessions sess ON sess.id = sx.session_id
     WHERE sx.id = $1 AND sx.session_id = $2 AND sess.deleted_at IS NULL`,
    [sxId, sessionId],
  );
  const exercise = found[0];
  if (!exercise) throw new HttpError(404, "Exercise not found");
  if (exercise.completed_at) throw new HttpError(400, "This workout is already finished");
  if (!pair || !exercise.superset_group) return [exercise];
  const members = await rows<SxRow & { completed_at: Date | null }>(
    client,
    `SELECT sx.*, e.pattern_key, e.pattern_label, e.muscles, sess.completed_at
     FROM session_exercises sx
     JOIN exercises e ON e.id = sx.exercise_id
     JOIN sessions sess ON sess.id = sx.session_id
     WHERE sx.session_id = $1 AND sx.superset_group = $2 AND sess.deleted_at IS NULL
     ORDER BY sx.superset_order, sx.sort_order`,
    [sessionId, exercise.superset_group],
  );
  return members.length ? members : [exercise];
}

export async function skipSet(setId: string): Promise<SessionDTO> {
  const sessionId = await tx(async (client) => {
    const set = await openSet(client, setId);
    if (set.logged_at) throw new HttpError(409, "That set is already logged");
    await client.query(
      "UPDATE sets SET skipped = true, skip_source = 'set', is_pr = false, pr_kind = NULL WHERE id = $1",
      [setId],
    );
    return set.session_id;
  });
  return requireSession(sessionId);
}

export async function unskipSet(setId: string): Promise<SessionDTO> {
  const sessionId = await tx(async (client) => {
    const set = await openSet(client, setId);
    if (set.logged_at) throw new HttpError(409, "That set is already logged");
    await client.query("UPDATE sets SET skipped = false, skip_source = NULL WHERE id = $1", [setId]);
    await client.query(
      `UPDATE session_exercises SET skipped = false
       WHERE id = $1 AND skipped
         AND NOT EXISTS (
           SELECT 1 FROM sets WHERE session_exercise_id = $1 AND skipped AND skip_source = 'exercise'
         )`,
      [set.session_exercise_id],
    );
    return set.session_id;
  });
  return requireSession(sessionId);
}

export async function skipExercise(sessionId: string, sxId: string, pair: boolean): Promise<SessionDTO> {
  await tx(async (client) => {
    const members = await exerciseScope(client, sessionId, sxId, pair);
    for (const member of members) {
      await client.query("UPDATE session_exercises SET skipped = true WHERE id = $1", [member.id]);
      await client.query(
        `UPDATE sets SET skipped = true, skip_source = 'exercise', is_pr = false, pr_kind = NULL
         WHERE session_exercise_id = $1 AND logged_at IS NULL AND (skip_source IS NULL OR skip_source = 'exercise')`,
        [member.id],
      );
    }
  });
  return requireSession(sessionId);
}

export async function unskipExercise(sessionId: string, sxId: string, pair: boolean): Promise<SessionDTO> {
  await tx(async (client) => {
    const members = await exerciseScope(client, sessionId, sxId, pair);
    for (const member of members) {
      await client.query("UPDATE session_exercises SET skipped = false WHERE id = $1", [member.id]);
      await client.query(
        `UPDATE sets SET skipped = false, skip_source = NULL
         WHERE session_exercise_id = $1 AND skip_source = 'exercise' AND logged_at IS NULL`,
        [member.id],
      );
    }
  });
  return requireSession(sessionId);
}

export async function finishSession(id: string, completedAt?: unknown): Promise<SessionDTO> {
  await tx(async (client) => {
    const logged = await rows<{ n: number }>(
      client,
      `SELECT COUNT(*)::int AS n FROM sets s
       JOIN session_exercises sx ON sx.id = s.session_exercise_id
       WHERE sx.session_id = $1 AND s.logged_at IS NOT NULL`,
      [id],
    );
    const touched = await rows<{ n: number }>(
      client,
      `SELECT COUNT(*)::int AS n FROM sets s
       JOIN session_exercises sx ON sx.id = s.session_exercise_id
       WHERE sx.session_id = $1 AND (s.logged_at IS NOT NULL OR s.skipped OR sx.skipped)`,
      [id],
    );
    if (Number(logged[0]?.n ?? 0) < 1 && Number(touched[0]?.n ?? 0) < 1) {
      throw new HttpError(400, "Log a set before finishing");
    }
    const updated = await client.query("UPDATE sessions SET completed_at = GREATEST(started_at, $2::timestamptz) WHERE id = $1 AND completed_at IS NULL AND deleted_at IS NULL", [id, recordedAt(completedAt)]);
    if (updated.rowCount === 0) {
      const exists = await rows<{ id: string }>(client, "SELECT id FROM sessions WHERE id = $1 AND deleted_at IS NULL", [id]);
      if (!exists[0]) throw new HttpError(404, "Workout not found");
    }
  });
  return requireSession(id);
}

export async function discardSession(id: string): Promise<void> {
  const result = await pool.query("DELETE FROM sessions WHERE id = $1", [id]);
  if (result.rowCount === 0) throw new HttpError(404, "Workout not found");
}

export async function listHistory(): Promise<HistoryItem[]> {
  const found = await rows<{
    id: string;
    name: string;
    started_at: Date;
    completed_at: Date | null;
    prs: number;
  }>(
    pool,
    `SELECT s.id, s.name, s.started_at, s.completed_at,
            (SELECT COUNT(*)::int FROM sets st
             JOIN session_exercises sx ON sx.id = st.session_exercise_id
             WHERE sx.session_id = s.id AND st.is_pr) AS prs
     FROM sessions s
     WHERE s.deleted_at IS NULL
     ORDER BY s.started_at DESC
     LIMIT 60`,
  );
  return found.map((session) => {
    const date = civilDate(session.started_at);
    const minutes = session.completed_at
      ? Math.max(1, Math.round((session.completed_at.getTime() - session.started_at.getTime()) / 60_000))
      : null;
    return {
      id: session.id,
      name: session.name,
      date,
      dateLabel: longCivil(date),
      weekday: weekdayShort(date),
      durationLabel: minutes == null ? "Not finished" : `${minutes} min`,
      prCount: Number(session.prs),
      finished: Boolean(session.completed_at),
    };
  });
}

export async function exerciseHistory(exerciseId: string): Promise<ExerciseHistoryDTO> {
  const exercises = await rows<{ id: string; name: string; measure: string }>(
    pool,
    "SELECT id, name, measure FROM exercises WHERE id = $1",
    [exerciseId],
  );
  const exercise = exercises[0];
  if (!exercise) throw new HttpError(404, "Exercise not found");
  const logged = await rows<{
    weight_lb: number | null;
    reps: number | null;
    logged_at: Date;
    is_pr: boolean;
    duration_sec: number | null;
    migrated: boolean;
    place: string | null;
    per_side: boolean;
    session_id: string;
    workout_name: string;
    started_at: Date;
  }>(
    pool,
    `SELECT s.weight_lb, s.reps, s.logged_at, s.is_pr, s.duration_sec, s.migrated, s.place, sx.per_side, sx.session_id,
            sess.name AS workout_name, sess.started_at
     FROM sets s
     JOIN session_exercises sx ON sx.id = s.session_exercise_id
     JOIN sessions sess ON sess.id = sx.session_id
     WHERE s.exercise_id = $1 AND s.logged_at IS NOT NULL AND sess.deleted_at IS NULL
     ORDER BY s.logged_at`,
    [exerciseId],
  );
  const perSide = logged.some((row) => row.per_side);
  const grouped = new Map<string, typeof logged>();
  for (const row of logged) {
    const list = grouped.get(row.session_id) ?? [];
    list.push(row);
    grouped.set(row.session_id, list);
  }
  const sessionList = [...grouped.entries()].map(([sessionId, sets]) => {
    const top = bestSet(sets.map((set) => ({ ...set, weightLb: num(set.weight_lb), reps: num(set.reps) })));
    const date = civilDate(sets[0].started_at);
    const places = new Set(sets.map((set) => set.place).filter((place) => place === "gym" || place === "home"));
    return {
      sessionId,
      date,
      dateLabel: longCivil(date),
      workoutName: sets[0].workout_name,
      place: places.size === 1 ? ([...places][0] as "gym" | "home") : null,
      top,
      sets: sets.map((set) => ({
        label: exercise.measure === "cardio"
          ? set.duration_sec != null
            ? `${Math.round(Number(set.duration_sec) / 60)} min`
            : "Cardio"
          : `${formatPerformance(num(set.weight_lb), num(set.reps), exercise.measure, set.per_side)}${set.migrated ? " · migrated" : ""}`,
        isPr: set.is_pr,
      })),
    };
  });
  const recent = sessionList.slice(-16).reverse();
  const loaded = logged.some((row) => (num(row.weight_lb) ?? 0) > 0);
  const series = sessionList.slice(-16).map((session) => {
    const value = loaded ? (session.top?.weightLb ?? 0) : (session.top?.reps ?? 0);
    return {
      date: session.date,
      value,
      label: session.top ? formatPerformance(session.top.weightLb, session.top.reps, exercise.measure, perSide) : "—",
    };
  });
  const best = bestSet(logged.map((row) => ({ weightLb: num(row.weight_lb), reps: num(row.reps), logged_at: row.logged_at })));
  const bestRow = best
    ? logged.find((row) => num(row.weight_lb) === best.weightLb && num(row.reps) === best.reps)
    : undefined;
  const e1 = best && (best.weightLb ?? 0) > 0 && best.reps ? Math.round(best.weightLb! * (best.reps <= 1 ? 1 : 1 + best.reps / 30)) : null;
  const swaps = await rows<{ session_date: string | Date; from_name: string; to_name: string }>(
    pool,
    `SELECT session_date, from_name, to_name
     FROM exercise_swaps
     WHERE from_exercise_id = $1 OR to_exercise_id = $1
     ORDER BY session_date DESC, created_at DESC
     LIMIT 12`,
    [exerciseId],
  );
  return {
    id: exercise.id,
    name: exercise.name,
    measure: exercise.measure,
    best: best
      ? {
          label: formatPerformance(best.weightLb, best.reps, exercise.measure, perSide),
          e1rm: e1,
          dateLabel: bestRow ? longCivil(civilDate(bestRow.logged_at)) : "",
        }
      : null,
    chartLabel: loaded ? "Top set (lb)" : "Top set (reps)",
    series,
    sessions: recent,
    swaps: swaps.map((swap) => {
      const date = dateOnly(swap.session_date);
      return { date, dateLabel: longCivil(date), fromName: swap.from_name, toName: swap.to_name };
    }),
  };
}

function mealInput(body: Record<string, unknown>) {
  return {
    name: cleanText(body.name, "Name", 80),
    calories: readNumber(body.calories, "Calories"),
    protein: readNumber(body.protein, "Protein", 1000),
    carbs: readNumber(body.carbs, "Carbs", 1500),
    fat: readNumber(body.fat, "Fat", 500),
    note: cleanText(typeof body.note === "string" ? body.note : "", "Note", 2000, false) || null,
    photo: cleanThumb(body.photo),
    date: readDate(body.date),
    time: readTime(body.time),
  };
}

export async function foodDay(dateInput: unknown): Promise<FoodDayDTO> {
  const date = dateInput == null || dateInput === "" ? civilDate(new Date()) : readDate(dateInput);
  const now = new Date();
  await retryNightscoutNotes();
  const meals = await mealsWithGlucose(date);
  const settings = await getSettings();
  const totals = dailyTotals(meals);
  const targets = targetsOf(settings);
  const start = wallTimeToUtc(date, "00:00");
  const dayEnd = wallTimeToUtc(addDays(date, 1), "00:00");
  const cap = new Date(Math.min(now.getTime(), dayEnd.getTime() - 1));
  const workouts = await rows<{ id: string; name: string; started_at: Date }>(
    pool,
    `SELECT id, name, started_at FROM sessions
     WHERE deleted_at IS NULL AND (started_at AT TIME ZONE 'America/Boise')::date = $1::date
     ORDER BY started_at`,
    [date],
  );
  const glucoseDay = await dayGlucose({
    start,
    now: cap,
    meals: meals.map((meal) => ({
      id: meal.id,
      name: meal.name,
      loggedAt: new Date(meal.loggedAt),
      calories: meal.calories,
      protein: meal.protein,
      carbs: meal.carbs,
      fat: meal.fat,
    })),
    workouts: workouts.map((workout) => ({ id: workout.id, name: workout.name, startedAt: workout.started_at })),
  });
  const favorites = await rows<{
    id: string;
    name: string;
    calories: number;
    protein: number;
    carbs: number;
    fat: number;
    note: string | null;
  }>(pool, "SELECT id, name, calories, protein, carbs, fat, note FROM favorites ORDER BY last_used_at DESC, name");
  const favoriteDTOs: FavoriteDTO[] = favorites.map((favorite) => ({
    id: favorite.id,
    name: favorite.name,
    calories: Number(favorite.calories),
    protein: Number(favorite.protein),
    carbs: Number(favorite.carbs),
    fat: Number(favorite.fat),
    note: favorite.note,
  }));
  return {
    date,
    today: civilDate(now),
    nowTime: timeValue(now),
    meals,
    favorites: favoriteDTOs,
    aiConfigured: aiConfigured(),
    totals,
    targets,
    left: macrosLeft(totals, targets),
    glucoseDay,
  };
}

export async function createMeal(body: Record<string, unknown>): Promise<MealDTO> {
  const meal = mealInput(body);
  const id = randomUUID();
  const loggedAt = wallTimeToUtc(meal.date, meal.time);
  await pool.query(
    `INSERT INTO meals (id, logged_at, name, calories, protein, carbs, fat, note, photo, sample, nightscout_pending)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,false,true)`,
    [id, loggedAt, meal.name, meal.calories, meal.protein, meal.carbs, meal.fat, meal.note, meal.photo],
  );
  await syncMealNote(id);
  const saved = await rows<MealRow>(pool, "SELECT * FROM meals WHERE id = $1", [id]);
  return mealDTO(saved[0]);
}

export async function updateMeal(id: string, body: Record<string, unknown>): Promise<MealDTO> {
  const meal = mealInput(body);
  const loggedAt = wallTimeToUtc(meal.date, meal.time);
  const result = await pool.query(
    `UPDATE meals
     SET logged_at = $1, name = $2, calories = $3, protein = $4, carbs = $5, fat = $6, note = $7, photo = $8,
         glucose_summary = CASE WHEN logged_at IS DISTINCT FROM $1 THEN NULL ELSE glucose_summary END,
         nightscout_pending = true
     WHERE id = $9`,
    [loggedAt, meal.name, meal.calories, meal.protein, meal.carbs, meal.fat, meal.note, meal.photo, id],
  );
  if (result.rowCount === 0) throw new HttpError(404, "Meal not found");
  await syncMealNote(id);
  const saved = await rows<MealRow>(pool, "SELECT * FROM meals WHERE id = $1", [id]);
  return mealDTO(saved[0]);
}

export async function deleteMeal(id: string): Promise<void> {
  const existing = await rows<{ nightscout_id: string | null }>(pool, "SELECT nightscout_id FROM meals WHERE id = $1", [id]);
  if (!existing[0]) throw new HttpError(404, "Meal not found");
  await pool.query("DELETE FROM meals WHERE id = $1", [id]);
  await removeMealNote(existing[0].nightscout_id);
}

export async function saveFavorite(body: Record<string, unknown>): Promise<FavoriteDTO> {
  const name = cleanText(body.name, "Name", 80);
  const calories = readNumber(body.calories, "Calories");
  const protein = readNumber(body.protein, "Protein", 1000);
  const carbs = readNumber(body.carbs, "Carbs", 1500);
  const fat = readNumber(body.fat, "Fat", 500);
  const note = cleanText(typeof body.note === "string" ? body.note : "", "Note", 2000, false) || null;
  const existing = await rows<{ id: string }>(pool, "SELECT id FROM favorites WHERE lower(name) = lower($1) LIMIT 1", [name]);
  const id = existing[0]?.id ?? randomUUID();
  if (existing[0]) {
    await pool.query(
      "UPDATE favorites SET name = $1, calories = $2, protein = $3, carbs = $4, fat = $5, note = $6, last_used_at = now() WHERE id = $7",
      [name, calories, protein, carbs, fat, note, id],
    );
  } else {
    await pool.query(
      "INSERT INTO favorites (id, name, calories, protein, carbs, fat, note) VALUES ($1,$2,$3,$4,$5,$6,$7)",
      [id, name, calories, protein, carbs, fat, note],
    );
  }
  return { id, name, calories, protein, carbs, fat, note };
}

export async function logFavorite(id: string, body: Record<string, unknown>): Promise<MealDTO> {
  const date = readDate(body.date);
  const time = readTime(body.time);
  const favorite = await rows<{
    name: string;
    calories: number;
    protein: number;
    carbs: number;
    fat: number;
    note: string | null;
  }>(pool, "SELECT name, calories, protein, carbs, fat, note FROM favorites WHERE id = $1", [id]);
  if (!favorite[0]) throw new HttpError(404, "Favorite not found");
  const mealId = randomUUID();
  await pool.query(
    `INSERT INTO meals (id, logged_at, name, calories, protein, carbs, fat, note, sample, nightscout_pending)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,false,true)`,
    [
      mealId,
      wallTimeToUtc(date, time),
      favorite[0].name,
      favorite[0].calories,
      favorite[0].protein,
      favorite[0].carbs,
      favorite[0].fat,
      favorite[0].note,
    ],
  );
  await pool.query("UPDATE favorites SET last_used_at = now() WHERE id = $1", [id]);
  await syncMealNote(mealId);
  const saved = await rows<MealRow>(pool, "SELECT * FROM meals WHERE id = $1", [mealId]);
  return mealDTO(saved[0]);
}

export async function deleteFavorite(id: string): Promise<void> {
  const result = await pool.query("DELETE FROM favorites WHERE id = $1", [id]);
  if (result.rowCount === 0) throw new HttpError(404, "Favorite not found");
}

export async function getWeights(): Promise<WeightDTO> {
  const today = civilDate(new Date());
  const settings = await getSettings();
  const found = await rows<{ weighed_on: string; weight_lb: number }>(
    pool,
    "SELECT weighed_on, weight_lb FROM weights WHERE weighed_on >= $1 ORDER BY weighed_on",
    [addDays(today, -120)],
  );
  const entries = found.map((row) => ({ date: dateOnly(row.weighed_on), weightLb: Number(row.weight_lb) }));
  const average = sevenDayAverage(entries, today);
  const change = averageChange(entries, today);
  const start = addDays(today, -27);
  const points = Array.from({ length: 28 }, (_, index) => {
    const date = addDays(start, index);
    const weighIn = entries.find((entry) => entry.date === date);
    const rolling = sevenDayAverage(entries, date);
    return {
      date,
      weightLb: weighIn ? round1(weighIn.weightLb) : null,
      average: rolling ? round1(rolling.average) : null,
    };
  });
  return {
    target: settings.weightLb,
    average: average ? round1(average.average) : null,
    count: average?.count ?? 0,
    change: change == null ? null : round1(change),
    hint: weightHint(change, { average: average ? average.average : null, target: settings.weightLb }),
    today: entries.find((entry) => entry.date === today)?.weightLb ?? null,
    points,
  };
}

export async function saveWeight(body: Record<string, unknown>): Promise<WeightDTO> {
  const today = civilDate(new Date());
  const date = body.date == null || body.date === "" ? today : readDate(body.date);
  const weight = readNumber(body.weightLb, "Weight", 600);
  if (weight < 50) throw new HttpError(400, "Weight looks off");
  const at = date === today ? new Date() : wallTimeToUtc(date, "12:00");
  await pool.query(
    `INSERT INTO weights (id, weighed_on, weight_lb, weighed_at, sample, source_kind, source_client)
     VALUES ($1, $2, $3, $4, false, 'app', NULL)
     ON CONFLICT (weighed_on) DO UPDATE SET weight_lb = EXCLUDED.weight_lb, weighed_at = EXCLUDED.weighed_at, sample = false, source_kind = 'app', source_client = NULL`,
    [randomUUID(), date, weight, at],
  );
  return getWeights();
}

export async function coachReview(from: string, to: string) {
  if (from > to) throw new HttpError(400, "The start date is after the end date");
  const dates = eachDate(from, to);
  if (dates.length > 120) throw new HttpError(400, "Date range is limited to 120 days");
  const settings = await getSettings();
  await retryNightscoutNotes();
  const meals = await rows<MealRow>(
    pool,
    `SELECT id, name, logged_at, calories, protein, carbs, fat, note, NULL::text AS photo, glucose_summary
     FROM meals
     WHERE (logged_at AT TIME ZONE 'America/Boise')::date BETWEEN $1::date AND $2::date
     ORDER BY logged_at`,
    [from, to],
  );
  const glucoseByMeal = await glucoseForMeals(
    meals.map((meal) => ({
      id: meal.id,
      loggedAt: meal.logged_at instanceof Date ? meal.logged_at : new Date(meal.logged_at),
      stored: meal.glucose_summary,
    })),
  );
  const weighIns = await rows<{ weighed_on: string; weight_lb: number }>(
    pool,
    "SELECT weighed_on, weight_lb FROM weights WHERE weighed_on BETWEEN $1::date AND $2::date ORDER BY weighed_on",
    [from, to],
  );
  const sessions = await rows<{
    id: string;
    name: string;
    started_at: Date;
    completed_at: Date | null;
    glucose_summary: unknown;
  }>(
    pool,
    `SELECT id, name, started_at, completed_at, glucose_summary FROM sessions
     WHERE deleted_at IS NULL AND (started_at AT TIME ZONE 'America/Boise')::date BETWEEN $1::date AND $2::date
     ORDER BY started_at`,
    [from, to],
  );
  const glucoseBySession = await glucoseForSessions(
    sessions.map((session) => ({
      id: session.id,
      startedAt: session.started_at,
      completedAt: session.completed_at,
      stored: session.glucose_summary,
    })),
  );
  const sessionIds = sessions.map((session) => session.id);
  const exercises = sessionIds.length
    ? await rows<{
        id: string;
        session_id: string;
        exercise_id: string;
        name: string;
        measure: string;
        per_side: boolean;
        is_cardio: boolean;
        sort_order: number;
        superset_group: string | null;
        superset_order: number | null;
        skipped: boolean;
      }>(
        pool,
        `SELECT id, session_id, exercise_id, name, measure, per_side, is_cardio, sort_order, superset_group, superset_order, skipped
         FROM session_exercises WHERE session_id = ANY($1::uuid[]) ORDER BY sort_order, superset_order`,
        [sessionIds],
      )
    : [];
  const sxIds = exercises.map((exercise) => exercise.id);
  const sets = sxIds.length
    ? await rows<{
        session_exercise_id: string;
        weight_lb: number | null;
        reps: number | null;
        duration_sec: number | null;
        is_pr: boolean;
        pr_kind: string | null;
        note: string | null;
        logged_at: Date | null;
        set_index: number;
        migrated: boolean;
        skipped: boolean;
      }>(
        pool,
        "SELECT session_exercise_id, weight_lb, reps, duration_sec, is_pr, pr_kind, note, logged_at, set_index, migrated, skipped FROM sets WHERE session_exercise_id = ANY($1::uuid[]) AND (logged_at IS NOT NULL OR skipped) ORDER BY set_index",
        [sxIds],
      )
    : [];
  const prs = sets
    .filter((set) => set.is_pr && set.logged_at)
    .map((set) => {
      const exercise = exercises.find((item) => item.id === set.session_exercise_id);
      return {
        date: civilDate(set.logged_at as Date),
        exercise: exercise?.name ?? "",
        weightLb: num(set.weight_lb),
        reps: num(set.reps),
        kind: set.pr_kind,
      };
    });
  return {
    timezone: "America/Boise" as const,
    from,
    to,
    targets: targetsOf(settings),
    days: dates.map((date) => {
      const dayMeals = meals.filter((meal) => civilDate(meal.logged_at) === date).map((meal) => mealDTO(meal, false));
      const daySessions = sessions.filter((session) => civilDate(session.started_at) === date);
      return {
        date,
        meals: dayMeals.map(({ photo: _photo, timeLabel: _time, date: _date, ...meal }) => ({
          ...meal,
          glucose: glucoseByMeal.get(meal.id) ?? null,
        })),
        totals: dailyTotals(dayMeals),
        weightLb: num(weighIns.find((row) => dateOnly(row.weighed_on) === date)?.weight_lb) ,
        workouts: daySessions.map((session) => ({
          id: session.id,
          name: session.name,
          startedAt: session.started_at.toISOString(),
          completedAt: stamp(session.completed_at),
          glucose: glucoseBySession.get(session.id) ?? null,
          exercises: exercises
            .filter((exercise) => exercise.session_id === session.id)
            .map((exercise) => ({
              exerciseId: exercise.exercise_id,
              name: exercise.name,
              measure: exercise.measure,
              perSide: exercise.per_side,
              isCardio: exercise.is_cardio,
              supersetGroup: exercise.superset_group,
              supersetOrder: exercise.superset_order,
              skipped: Boolean(exercise.skipped),
              sets: sets
                .filter((set) => set.session_exercise_id === exercise.id)
                .map((set) => ({
                  weightLb: num(set.weight_lb),
                  reps: num(set.reps),
                  durationSec: set.duration_sec == null ? null : Number(set.duration_sec),
                  isPr: set.is_pr,
                  prKind: set.pr_kind,
                  note: set.note,
                  migrated: Boolean(set.migrated),
                  skipped: Boolean(set.skipped),
                  loggedAt: stamp(set.logged_at),
                })),
            })),
        })),
      };
    }),
    prs,
    weights: weighIns.map((row) => ({ date: dateOnly(row.weighed_on), weightLb: Number(row.weight_lb) })),
  };
}
