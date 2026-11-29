import { randomUUID } from "node:crypto";
import {
  breakItems,
  eveningItems,
  isWorkday,
  nextSwingSets,
  routineById,
  ROUTINES,
  scheduledEvening,
  weekDates,
  type MenuItem,
  type RoutineId,
} from "../shared/mobility";
import { addDays, civilDate, weekStartCivil } from "../shared/time";
import { pool, rows, tx } from "./db";

export type MoveLog = {
  moveId: string;
  name: string;
  completed: boolean;
  sets: number | null;
  reps: number | null;
  durationSec: number | null;
  weightLb: number | null;
  perSide: boolean;
};

export type MobilitySession = {
  id: string;
  kind: "break" | "evening";
  routine: RoutineId;
  date: string;
  note: string | null;
  completed: boolean;
  moves: MoveLog[];
};

type SessionRow = {
  id: string;
  kind: string;
  routine: string;
  session_date: string;
  note: string | null;
  completed_at: Date | null;
};

function readDate(value: unknown): string {
  const text = String(value ?? "").trim();
  if (!/^\d{4}-\d{2}-\d{2}$/.test(text)) throw new Error("date must be YYYY-MM-DD");
  return text;
}

function numberOrNull(value: unknown): number | null {
  if (value == null || value === "") return null;
  const number = Number(value);
  if (!Number.isFinite(number)) return null;
  return number;
}

async function movesFor(sessionId: string): Promise<MoveLog[]> {
  const logged = await rows<{
    move_id: string;
    name: string;
    completed: boolean;
    sets: number | null;
    reps: number | null;
    duration_sec: number | null;
    weight_lb: number | null;
    per_side: boolean;
  }>(
    pool,
    `SELECT move_id, name, completed, sets, reps, duration_sec, weight_lb, per_side
     FROM mobility_moves WHERE session_id = $1 ORDER BY sort_order`,
    [sessionId],
  );
  return logged.map((move) => ({
    moveId: move.move_id,
    name: move.name,
    completed: move.completed,
    sets: move.sets == null ? null : Number(move.sets),
    reps: move.reps == null ? null : Number(move.reps),
    durationSec: move.duration_sec == null ? null : Number(move.duration_sec),
    weightLb: move.weight_lb == null ? null : Number(move.weight_lb),
    perSide: move.per_side,
  }));
}

async function sessionFrom(row: SessionRow): Promise<MobilitySession> {
  return {
    id: row.id,
    kind: row.kind === "evening" ? "evening" : "break",
    routine: row.routine as RoutineId,
    date: row.session_date,
    note: row.note,
    completed: row.completed_at != null,
    moves: await movesFor(row.id),
  };
}

export async function listMobility(from: unknown, to: unknown): Promise<MobilitySession[]> {
  const start = readDate(from);
  const end = readDate(to);
  const found = await rows<SessionRow>(
    pool,
    `SELECT id, kind, routine, session_date::text, note, completed_at
     FROM mobility_sessions
     WHERE session_date >= $1::date AND session_date <= $2::date
     ORDER BY session_date, created_at`,
    [start, end],
  );
  return Promise.all(found.map(sessionFrom));
}

export type DayView = {
  date: string;
  breaks: MenuItem[];
  evening: MenuItem[];
  weekLine: string;
  moveLine: string;
  swingSets: number;
};

async function doneRoutines(date: string): Promise<Map<string, string>> {
  const found = await rows<{ routine: string; id: string }>(
    pool,
    `SELECT routine, id FROM mobility_sessions
     WHERE session_date = $1::date AND completed_at IS NOT NULL
     ORDER BY created_at`,
    [date],
  );
  return new Map(found.map((row) => [row.routine, row.id]));
}

async function latestSwingSets(): Promise<number> {
  const found = await rows<{ sets: number | null; reps: number | null }>(
    pool,
    `SELECT m.sets, m.reps
     FROM mobility_moves m
     JOIN mobility_sessions s ON s.id = m.session_id
     WHERE s.routine = 'swings' AND s.completed_at IS NOT NULL AND m.move_id = 'kb-swing'
     ORDER BY s.completed_at DESC
     LIMIT 1`,
  );
  return nextSwingSets(found[0]?.sets == null ? null : Number(found[0].sets), found[0]?.reps == null ? null : Number(found[0].reps));
}

async function missedEvening(date: string): Promise<RoutineId | null> {
  const start = weekStartCivil(date);
  const dates = weekDates(start).filter((day) => day < date);
  if (dates.length === 0) return null;
  const done = await rows<{ session_date: string; routine: string }>(
    pool,
    `SELECT session_date::text, routine FROM mobility_sessions
     WHERE session_date >= $1::date AND session_date < $2::date
       AND kind = 'evening' AND completed_at IS NOT NULL`,
    [start, date],
  );
  const finished = new Set(done.map((row) => `${row.session_date}:${row.routine}`));
  let missed: RoutineId | null = null;
  for (const day of dates) {
    const scheduled = scheduledEvening(day);
    if (scheduled && !finished.has(`${day}:${scheduled}`)) missed = scheduled;
  }
  return missed;
}

function attachSession(items: MenuItem[], done: Map<string, string>): MenuItem[] {
  return items.map((item) => ({ ...item, sessionId: done.get(item.routineId) ?? null }));
}

export async function mobilityDay(dateInput?: unknown): Promise<DayView> {
  const date = dateInput == null || dateInput === "" ? civilDate(new Date()) : readDate(dateInput);
  const done = await doneRoutines(date);
  const breaks = isWorkday(date) ? attachSession(breakItems(new Set(done.keys())), done) : [];
  const evening = attachSession(eveningItems({ date, doneToday: new Set(done.keys()), missed: await missedEvening(date) }), done);
  const week = await weekCounts(date);
  const nextBreak = breaks.find((item) => item.state === "next");
  const nextEvening = evening.find((item) => item.state === "next");
  const todayBits = [
    nextBreak ? nextBreak.title : breaks.some((item) => item.state === "done") ? "Breaks done" : "No break yet",
    nextEvening ? nextEvening.title : evening.some((item) => item.state === "done") ? "Evening done" : null,
  ].filter(Boolean);
  return {
    date,
    breaks,
    evening,
    weekLine: `This week: ${week.breaks === 1 ? "1 break" : `${week.breaks} breaks`} · ${week.evenings === 1 ? "1 evening session" : `${week.evenings} evening sessions`}`,
    moveLine: todayBits.join(" · "),
    swingSets: await latestSwingSets(),
  };
}

async function weekCounts(date: string): Promise<{ breaks: number; evenings: number }> {
  const start = weekStartCivil(date);
  const end = addDays(start, 6);
  const found = await rows<{ kind: string; count: number }>(
    pool,
    `SELECT kind, COUNT(*)::int AS count FROM mobility_sessions
     WHERE session_date >= $1::date AND session_date <= $2::date AND completed_at IS NOT NULL
     GROUP BY kind`,
    [start, end],
  );
  return {
    breaks: Number(found.find((row) => row.kind === "break")?.count ?? 0),
    evenings: Number(found.find((row) => row.kind === "evening")?.count ?? 0),
  };
}

function movesFromBody(routineId: string, bodyMoves: unknown, quick: boolean): MoveLog[] {
  const routine = routineById(routineId);
  if (!routine) throw new Error("unknown routine");
  if (quick || !Array.isArray(bodyMoves) || bodyMoves.length === 0) {
    return routine.moves.map((move) => ({
      moveId: move.id,
      name: move.name,
      completed: true,
      sets: move.id === "kb-swing" ? null : move.sets,
      reps: move.targetReps,
      durationSec: move.durationSec,
      weightLb: move.weightLb,
      perSide: move.perSide,
    }));
  }
  return bodyMoves.map((entry, index) => {
    const move = entry as Record<string, unknown>;
    const catalog = routine.moves.find((item) => item.id === String(move.moveId ?? "")) ?? routine.moves[index];
    return {
      moveId: String(move.moveId ?? catalog?.id ?? `move-${index}`),
      name: String(move.name ?? catalog?.name ?? "Move"),
      completed: move.completed !== false,
      sets: numberOrNull(move.sets) ?? catalog?.sets ?? null,
      reps: numberOrNull(move.reps),
      durationSec: numberOrNull(move.durationSec),
      weightLb: numberOrNull(move.weightLb),
      perSide: move.perSide === true || catalog?.perSide === true,
    };
  });
}

export async function logMobility(body: Record<string, unknown>, source?: { kind: string; client: string | null }): Promise<MobilitySession> {
  const routineId = String(body.routine ?? "");
  const routine = routineById(routineId);
  if (!routine) throw new Error("unknown routine");
  const date = body.date == null || body.date === "" ? civilDate(new Date()) : readDate(body.date);
  const moves = movesFromBody(routineId, body.moves, body.quick === true);
  if (routineId === "swings") {
    const sets = numberOrNull((body.moves as { sets?: unknown }[] | undefined)?.[0]?.sets) ?? (await latestSwingSets());
    const swing = moves.find((move) => move.moveId === "kb-swing");
    if (swing && body.quick === true) swing.sets = sets;
  }
  const id = randomUUID();
  await tx(async (client) => {
    await client.query(
      `INSERT INTO mobility_sessions (id, kind, routine, session_date, note, completed_at, source_kind, source_client)
       VALUES ($1, $2, $3, $4, $5, now(), $6, $7)`,
      [id, routine.kind, routine.id, date, body.note == null ? null : String(body.note), source?.kind ?? "app", source?.client ?? null],
    );
    for (let index = 0; index < moves.length; index += 1) {
      const move = moves[index];
      await client.query(
        `INSERT INTO mobility_moves
          (id, session_id, move_id, name, sort_order, completed, sets, reps, duration_sec, weight_lb, per_side)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)`,
        [randomUUID(), id, move.moveId, move.name, index, move.completed, move.sets, move.reps, move.durationSec, move.weightLb, move.perSide],
      );
    }
  });
  const saved = await rows<SessionRow>(
    pool,
    "SELECT id, kind, routine, session_date::text, note, completed_at FROM mobility_sessions WHERE id = $1",
    [id],
  );
  return sessionFrom(saved[0]);
}

export async function editMobility(id: string, body: Record<string, unknown>): Promise<MobilitySession> {
  const existing = await rows<SessionRow>(
    pool,
    "SELECT id, kind, routine, session_date::text, note, completed_at FROM mobility_sessions WHERE id = $1",
    [id],
  );
  if (!existing[0]) throw new Error("not found");
  const date = body.date == null ? existing[0].session_date : readDate(body.date);
  const note = body.note === undefined ? existing[0].note : body.note == null ? null : String(body.note);
  const moves = Array.isArray(body.moves) ? movesFromBody(existing[0].routine, body.moves, false) : null;
  await tx(async (client) => {
    await client.query("UPDATE mobility_sessions SET session_date = $2, note = $3 WHERE id = $1", [id, date, note]);
    if (moves) {
      await client.query("DELETE FROM mobility_moves WHERE session_id = $1", [id]);
      for (let index = 0; index < moves.length; index += 1) {
        const move = moves[index];
        await client.query(
          `INSERT INTO mobility_moves
            (id, session_id, move_id, name, sort_order, completed, sets, reps, duration_sec, weight_lb, per_side)
           VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)`,
          [randomUUID(), id, move.moveId, move.name, index, move.completed, move.sets, move.reps, move.durationSec, move.weightLb, move.perSide],
        );
      }
    }
  });
  return sessionFrom({ ...existing[0], session_date: date, note });
}

export async function deleteMobility(id: string): Promise<void> {
  await pool.query("DELETE FROM mobility_sessions WHERE id = $1", [id]);
}

export function catalogWithSwingSets(swingSets: number) {
  return ROUTINES.map((routine) =>
    routine.id === "swings"
      ? { ...routine, moves: routine.moves.map((move) => ({ ...move, sets: swingSets })) }
      : routine,
  );
}
