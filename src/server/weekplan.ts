import { pool, rows, type Queryable } from "./db";
import { HttpError } from "./util";
import { addDays, civilDate, weekStartCivil } from "../shared/time";
import {
  deloadSetCount,
  earlyDeloadSuggestion,
  isDeloadWeek,
  machineLine,
  weeklyGoal,
  type DeloadConfig,
  type MachineFields,
} from "../shared/weekplan";

type ConfigRow = {
  weekly_goal: number | null;
  deload_every: number | null;
  deload_anchor: string | Date | null;
  deload_postpone_from: string | Date | null;
  deload_pull_week: string | Date | null;
  deload_pull_replaces: string | Date | null;
  deload_skip_week: string | Date | null;
  deload_suggest_dismissed: string | Date | null;
};

function day(value: string | Date | null | undefined): string | null {
  if (!value) return null;
  if (value instanceof Date) return value.toISOString().slice(0, 10);
  return String(value).slice(0, 10);
}

const CONFIG_SQL = `SELECT weekly_goal, deload_every, deload_anchor::text, deload_postpone_from::text,
  deload_pull_week::text, deload_pull_replaces::text, deload_skip_week::text, deload_suggest_dismissed::text
  FROM settings WHERE id = 1`;

export async function readPlanConfig(db: Queryable = pool): Promise<{ goal: number; deload: DeloadConfig }> {
  const found = await rows<ConfigRow>(db, CONFIG_SQL);
  const row = found[0];
  if (!row) throw new HttpError(500, "Settings are missing");
  let anchor = day(row.deload_anchor);
  if (!anchor) {
    anchor = weekStartCivil(civilDate(new Date()));
    await db.query("UPDATE settings SET deload_anchor = $1::date WHERE id = 1 AND deload_anchor IS NULL", [anchor]);
  }
  return {
    goal: Number(row.weekly_goal ?? 3) || 3,
    deload: {
      every: Number(row.deload_every ?? 6),
      anchor,
      postponeFrom: day(row.deload_postpone_from),
      pullWeek: day(row.deload_pull_week),
      pullReplaces: day(row.deload_pull_replaces),
      skipWeek: day(row.deload_skip_week),
      suggestDismissed: day(row.deload_suggest_dismissed),
    },
  };
}

export async function lighterWeek(weekStart: string, db: Queryable = pool): Promise<boolean> {
  const { deload } = await readPlanConfig(db);
  return isDeloadWeek(weekStart, deload);
}

export type WeekGoalWeek = { weekStart: string; done: number; target: number; hit: boolean };

export async function weekGoalSummary(asOf?: string): Promise<{ done: number; target: number; hit: boolean; weeks: WeekGoalWeek[] }> {
  const today = asOf && asOf.length ? asOf : civilDate(new Date());
  const weekStart = weekStartCivil(today);
  const { goal } = await readPlanConfig();
  const from = addDays(weekStart, -7 * 8);
  const counts = await rows<{ week_start: string; n: number }>(
    pool,
    `SELECT week_start::text AS week_start, COUNT(*)::int AS n
     FROM sessions
     WHERE deleted_at IS NULL AND completed_at IS NOT NULL AND sample = false
       AND week_start BETWEEN $1::date AND $2::date
     GROUP BY week_start`,
    [from, weekStart],
  );
  const byWeek = new Map(counts.map((row) => [row.week_start.slice(0, 10), Number(row.n)]));
  const current = weeklyGoal(byWeek.get(weekStart) ?? 0, goal);
  const weeks: WeekGoalWeek[] = [];
  for (let i = 1; i <= 8; i += 1) {
    const start = addDays(weekStart, -7 * i);
    const item = weeklyGoal(byWeek.get(start) ?? 0, goal);
    weeks.push({ weekStart: start, ...item });
  }
  return { ...current, weeks };
}

export type DeloadStatus = {
  weekStart: string;
  active: boolean;
  every: number;
  banner: string | null;
  suggestion: { replaceWeek: string } | null;
};

export async function deloadStatus(asOf?: string): Promise<DeloadStatus> {
  const today = asOf && asOf.length ? asOf : civilDate(new Date());
  const weekStart = weekStartCivil(today);
  const { deload } = await readPlanConfig();
  const active = isDeloadWeek(weekStart, deload);
  const hurting = await rows<{ n: number }>(
    pool,
    `SELECT COUNT(*)::int AS n FROM sessions
     WHERE deleted_at IS NULL AND week_start = $1::date
       AND (back_feel = 'hurting' OR back_hurting = true)`,
    [weekStart],
  );
  const suggestion = earlyDeloadSuggestion({
    weekStart,
    hurtingSessions: Number(hurting[0]?.n ?? 0),
    config: deload,
  });
  return {
    weekStart,
    active,
    every: deload.every,
    banner: active ? "Lighter week: recover so you can push next week" : null,
    suggestion,
  };
}

async function requireLighter(weekStart: string): Promise<DeloadConfig> {
  const { deload } = await readPlanConfig();
  if (!isDeloadWeek(weekStart, deload)) throw new HttpError(400, "This week is a regular training week");
  return deload;
}

export async function postponeDeload(asOf?: string): Promise<DeloadStatus> {
  const weekStart = weekStartCivil(asOf && asOf.length ? asOf : civilDate(new Date()));
  await requireLighter(weekStart);
  await pool.query(
    `UPDATE settings SET deload_postpone_from = $1::date,
       deload_pull_week = CASE WHEN deload_pull_week = $1::date THEN NULL ELSE deload_pull_week END,
       deload_skip_week = CASE WHEN deload_skip_week = $1::date THEN NULL ELSE deload_skip_week END
     WHERE id = 1`,
    [weekStart],
  );
  return deloadStatus(weekStart);
}

export async function skipDeload(asOf?: string): Promise<DeloadStatus> {
  const weekStart = weekStartCivil(asOf && asOf.length ? asOf : civilDate(new Date()));
  await requireLighter(weekStart);
  await pool.query(
    `UPDATE settings SET deload_skip_week = $1::date,
       deload_pull_week = CASE WHEN deload_pull_week = $1::date THEN NULL ELSE deload_pull_week END
     WHERE id = 1`,
    [weekStart],
  );
  return deloadStatus(weekStart);
}

export async function pullDeload(asOf?: string): Promise<DeloadStatus> {
  const weekStart = weekStartCivil(asOf && asOf.length ? asOf : civilDate(new Date()));
  const status = await deloadStatus(weekStart);
  if (!status.suggestion) throw new HttpError(400, "There isn't a lighter week close enough to start now");
  await pool.query(
    `UPDATE settings SET deload_pull_week = $1::date, deload_pull_replaces = $2::date,
       deload_skip_week = CASE WHEN deload_skip_week = $1::date THEN NULL ELSE deload_skip_week END
     WHERE id = 1`,
    [weekStart, status.suggestion.replaceWeek],
  );
  return deloadStatus(weekStart);
}

export async function dismissDeloadSuggestion(asOf?: string): Promise<DeloadStatus> {
  const weekStart = weekStartCivil(asOf && asOf.length ? asOf : civilDate(new Date()));
  await pool.query("UPDATE settings SET deload_suggest_dismissed = $1::date WHERE id = 1", [weekStart]);
  return deloadStatus(weekStart);
}

export async function setWeeklyGoal(target: number): Promise<{ target: number }> {
  const goal = Math.round(target);
  if (goal < 1 || goal > 7) throw new HttpError(400, "The weekly goal should be from 1 to 7 workouts");
  await pool.query("UPDATE settings SET weekly_goal = $1 WHERE id = 1", [goal]);
  return { target: goal };
}

export async function setDeloadEvery(every: number): Promise<DeloadStatus> {
  const weeks = Math.round(every);
  if (weeks < 0 || weeks > 16) throw new HttpError(400, "Pick how many weeks between lighter weeks");
  await pool.query("UPDATE settings SET deload_every = $1 WHERE id = 1", [weeks]);
  return deloadStatus();
}

export type MachineSettings = MachineFields & { exerciseId: string; line: string };

function pack(exerciseId: string, row: MachineFields | undefined): MachineSettings | null {
  if (!row) return null;
  const line = machineLine(row);
  if (!line) return null;
  return { exerciseId, ...row, line };
}

export async function machineSettingsFor(exerciseIds: string[], db: Queryable = pool): Promise<Map<string, MachineSettings>> {
  const map = new Map<string, MachineSettings>();
  if (!exerciseIds.length) return map;
  const found = await rows<MachineFields & { exercise_id: string }>(
    db,
    "SELECT exercise_id, seat, pad, handle, pin, note FROM exercise_settings WHERE exercise_id = ANY($1::text[])",
    [exerciseIds],
  );
  for (const row of found) {
    const packed = pack(row.exercise_id, row);
    if (packed) map.set(row.exercise_id, packed);
  }
  return map;
}

export async function getExerciseSettings(exerciseId?: string): Promise<{ settings: MachineSettings[] }> {
  const found = exerciseId
    ? await rows<MachineFields & { exercise_id: string }>(
        pool,
        "SELECT exercise_id, seat, pad, handle, pin, note FROM exercise_settings WHERE exercise_id = $1",
        [exerciseId],
      )
    : await rows<MachineFields & { exercise_id: string }>(
        pool,
        "SELECT exercise_id, seat, pad, handle, pin, note FROM exercise_settings ORDER BY exercise_id",
      );
  return {
    settings: found.flatMap((row) => {
      const packed = pack(row.exercise_id, row);
      return packed ? [packed] : [];
    }),
  };
}

function textField(value: unknown, max: number): string | null | undefined {
  if (value === undefined) return undefined;
  if (value === null) return null;
  const text = String(value).trim().slice(0, max);
  return text.length ? text : null;
}

export async function updateExerciseSettings(exerciseId: string, body: Record<string, unknown>): Promise<MachineSettings | null> {
  const exists = await rows<{ id: string }>(pool, "SELECT id FROM exercises WHERE id = $1", [exerciseId]);
  if (!exists[0]) throw new HttpError(404, "Exercise not found");
  const current = await rows<MachineFields>(pool, "SELECT seat, pad, handle, pin, note FROM exercise_settings WHERE exercise_id = $1", [exerciseId]);
  const prior = current[0] ?? { seat: null, pad: null, handle: null, pin: null, note: null };
  const next: MachineFields = {
    seat: textField(body.seat, 40) === undefined ? prior.seat : (textField(body.seat, 40) as string | null),
    pad: textField(body.pad, 40) === undefined ? prior.pad : (textField(body.pad, 40) as string | null),
    handle: textField(body.handle, 40) === undefined ? prior.handle : (textField(body.handle, 40) as string | null),
    pin: textField(body.pin, 40) === undefined ? prior.pin : (textField(body.pin, 40) as string | null),
    note: textField(body.note, 240) === undefined ? prior.note : (textField(body.note, 240) as string | null),
  };
  if (!machineLine(next)) {
    await pool.query("DELETE FROM exercise_settings WHERE exercise_id = $1", [exerciseId]);
    return null;
  }
  await pool.query(
    `INSERT INTO exercise_settings (exercise_id, seat, pad, handle, pin, note, updated_at)
     VALUES ($1,$2,$3,$4,$5,$6, now())
     ON CONFLICT (exercise_id) DO UPDATE SET
       seat = EXCLUDED.seat, pad = EXCLUDED.pad, handle = EXCLUDED.handle, pin = EXCLUDED.pin,
       note = EXCLUDED.note, updated_at = now()`,
    [exerciseId, next.seat, next.pad, next.handle, next.pin, next.note],
  );
  return pack(exerciseId, next);
}

export type BackTrendSession = {
  id: string;
  date: string;
  name: string;
  feel: "ok" | "tight" | "hurting";
  exercises: { exerciseId: string; name: string; loggedSets: number }[];
  previous: null | {
    id: string;
    date: string;
    name: string;
    feel: "ok" | "tight" | "hurting";
    exercises: { exerciseId: string; name: string; loggedSets: number }[];
  };
};

export async function backTrend(weeks = 12): Promise<{ weeks: { weekStart: string; sessions: BackTrendSession[] }[]; text: string }> {
  const span = Math.min(16, Math.max(4, Math.round(weeks)));
  const end = weekStartCivil(civilDate(new Date()));
  const from = addDays(end, -7 * (span - 1));
  const sessions = await rows<{
    id: string;
    name: string;
    started_at: Date;
    week_start: string;
    back_feel: string | null;
    back_hurting: boolean | null;
  }>(
    pool,
    `SELECT id, name, started_at, week_start::text AS week_start, back_feel, back_hurting
     FROM sessions
     WHERE deleted_at IS NULL AND completed_at IS NOT NULL AND sample = false
       AND week_start >= $1::date
     ORDER BY started_at`,
    [from],
  );
  const ids = sessions.map((session) => session.id);
  const exercises = ids.length
    ? await rows<{ session_id: string; exercise_id: string; name: string; sort_order: number; logged: number }>(
        pool,
        `SELECT sx.session_id, sx.exercise_id, sx.name, sx.sort_order,
                COUNT(*) FILTER (WHERE st.logged_at IS NOT NULL)::int AS logged
         FROM session_exercises sx
         LEFT JOIN sets st ON st.session_exercise_id = sx.id
         WHERE sx.session_id = ANY($1::uuid[])
         GROUP BY sx.session_id, sx.exercise_id, sx.name, sx.sort_order
         ORDER BY sx.sort_order`,
        [ids],
      )
    : [];
  const bySession = new Map<string, { exerciseId: string; name: string; loggedSets: number }[]>();
  for (const row of exercises) {
    const list = bySession.get(row.session_id) ?? [];
    list.push({ exerciseId: row.exercise_id, name: row.name, loggedSets: Number(row.logged) });
    bySession.set(row.session_id, list);
  }
  const feelOf = (row: { back_feel: string | null; back_hurting: boolean | null }): "ok" | "tight" | "hurting" =>
    row.back_hurting || row.back_feel === "hurting" ? "hurting" : row.back_feel === "tight" ? "tight" : "ok";
  const packed = sessions.map((session, index) => {
    const previous = index > 0 ? sessions[index - 1] : null;
    return {
      id: session.id,
      date: civilDate(session.started_at),
      name: session.name,
      feel: feelOf(session),
      weekStart: session.week_start.slice(0, 10),
      exercises: bySession.get(session.id) ?? [],
      previous: previous
        ? {
            id: previous.id,
            date: civilDate(previous.started_at),
            name: previous.name,
            feel: feelOf(previous),
            exercises: bySession.get(previous.id) ?? [],
          }
        : null,
    };
  });
  const groups: { weekStart: string; sessions: BackTrendSession[] }[] = [];
  for (let i = 0; i < span; i += 1) {
    const weekStart = addDays(from, i * 7);
    groups.push({
      weekStart,
      sessions: packed.filter((session) => session.weekStart === weekStart).map(({ weekStart: _week, ...session }) => session),
    });
  }
  const lines = ["Back feel", ...groups.map((group) => {
    if (!group.sessions.length) return `${group.weekStart}: no workouts`;
    return `${group.weekStart}: ${group.sessions.map((session) => `${session.date.slice(5)} ${session.name} (${session.feel})`).join("; ")}`;
  })];
  return { weeks: groups, text: lines.join("\n") };
}

export { deloadSetCount };
