import { randomUUID } from "node:crypto";
import { defaultPlan, type MobilityPlan, type Routine } from "../../shared/mobility";
import { pool, rows, tx, type Queryable } from "../db";
import type { DeletedMobilitySession, MobilityRepo, MobilitySession, MoveLog } from "./repo";

type SessionRow = {
  id: string;
  kind: string;
  routine: string;
  session_date: string;
  note: string | null;
  completed_at: Date | null;
  deleted_at?: Date | null;
};

type MoveRow = {
  session_id: string;
  move_id: string;
  name: string;
  completed: boolean;
  sets: number | null;
  reps: number | null;
  duration_sec: number | null;
  weight_lb: number | null;
  per_side: boolean;
  sort_order: number;
};

function moveLog(row: MoveRow): MoveLog {
  return {
    moveId: row.move_id,
    name: row.name,
    completed: row.completed,
    sets: row.sets == null ? null : Number(row.sets),
    reps: row.reps == null ? null : Number(row.reps),
    durationSec: row.duration_sec == null ? null : Number(row.duration_sec),
    weightLb: row.weight_lb == null ? null : Number(row.weight_lb),
    perSide: row.per_side,
  };
}

async function movesFor(client: Queryable, ids: string[]): Promise<Map<string, MoveLog[]>> {
  const grouped = new Map<string, MoveLog[]>();
  if (ids.length === 0) return grouped;
  const found = await rows<MoveRow>(
    client,
    `SELECT session_id, move_id, name, completed, sets, reps, duration_sec, weight_lb, per_side, sort_order
     FROM mobility_moves WHERE session_id = ANY($1::uuid[]) ORDER BY sort_order`,
    [ids],
  );
  for (const row of found) {
    const list = grouped.get(row.session_id) ?? [];
    list.push(moveLog(row));
    grouped.set(row.session_id, list);
  }
  return grouped;
}

function sessionFrom(row: SessionRow, moves: MoveLog[]): MobilitySession {
  return {
    id: row.id,
    kind: row.kind === "evening" ? "evening" : "break",
    routine: row.routine,
    date: row.session_date,
    note: row.note,
    completed: row.completed_at != null,
    completedAt: row.completed_at ? new Date(row.completed_at).toISOString() : null,
    moves,
  };
}

async function insertMoves(client: Queryable, sessionId: string, moves: MoveLog[]): Promise<void> {
  for (let index = 0; index < moves.length; index += 1) {
    const move = moves[index];
    await client.query(
      `INSERT INTO mobility_moves
        (id, session_id, move_id, name, sort_order, completed, sets, reps, duration_sec, weight_lb, per_side)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)`,
      [randomUUID(), sessionId, move.moveId, move.name, index, move.completed, move.sets, move.reps, move.durationSec, move.weightLb, move.perSide],
    );
  }
}

export async function seedMobilityPlan(client: Queryable): Promise<void> {
  const count = await rows<{ n: number }>(client, "SELECT COUNT(*)::int AS n FROM mobility_routines");
  if (Number(count[0]?.n ?? 0) > 0) return;
  const plan = defaultPlan();
  for (let index = 0; index < plan.routines.length; index += 1) {
    const routine = plan.routines[index];
    const middayAt = plan.midday.indexOf(routine.id);
    await client.query(
      `INSERT INTO mobility_routines (id, title, kind, detail, sort_order, in_midday)
       VALUES ($1,$2,$3,$4,$5,$6)`,
      [routine.id, routine.title, routine.kind, routine.detail, middayAt >= 0 ? middayAt : index, middayAt >= 0],
    );
    for (let moveIndex = 0; moveIndex < routine.moves.length; moveIndex += 1) {
      const move = routine.moves[moveIndex];
      await client.query(
        `INSERT INTO mobility_catalog_moves
          (id, routine_id, name, kind, per_side, sets, target_reps, duration_sec, weight_lb, rest_sec, max_sets, note, sort_order)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13)`,
        [
          move.id,
          routine.id,
          move.name,
          move.kind,
          move.perSide,
          move.sets,
          move.targetReps,
          move.durationSec,
          move.weightLb,
          move.restSec,
          move.maxSets ?? null,
          move.note,
          moveIndex,
        ],
      );
    }
  }
  for (let weekday = 0; weekday < 7; weekday += 1) {
    await client.query("INSERT INTO mobility_schedule (weekday, routine_id) VALUES ($1,$2)", [weekday, plan.evening[weekday] ?? null]);
  }
}

export class PgMobility implements MobilityRepo {
  async getPlan(): Promise<MobilityPlan> {
    await seedMobilityPlan(pool);
    const routines = await rows<{ id: string; title: string; kind: string; detail: string; sort_order: number; in_midday: boolean }>(
      pool,
      "SELECT id, title, kind, detail, sort_order, in_midday FROM mobility_routines ORDER BY in_midday DESC, sort_order, id",
    );
    const moves = await rows<{
      id: string;
      routine_id: string;
      name: string;
      kind: string;
      per_side: boolean;
      sets: number;
      target_reps: number | null;
      duration_sec: number | null;
      weight_lb: number | null;
      rest_sec: number | null;
      max_sets: number | null;
      note: string | null;
      sort_order: number;
    }>(
      pool,
      `SELECT id, routine_id, name, kind, per_side, sets, target_reps, duration_sec, weight_lb, rest_sec, max_sets, note, sort_order
       FROM mobility_catalog_moves ORDER BY sort_order`,
    );
    const schedule = await rows<{ weekday: number; routine_id: string | null }>(
      pool,
      "SELECT weekday, routine_id FROM mobility_schedule ORDER BY weekday",
    );
    const evening: Array<string | null> = [null, null, null, null, null, null, null];
    for (const row of schedule) evening[Number(row.weekday)] = row.routine_id;
    const midday = routines.filter((routine) => routine.in_midday).sort((a, b) => a.sort_order - b.sort_order).map((routine) => routine.id);
    return {
      midday,
      evening,
      routines: routines.map((routine) => ({
        id: routine.id,
        title: routine.title,
        kind: routine.kind === "evening" ? "evening" : "break",
        detail: routine.detail,
        moves: moves
          .filter((move) => move.routine_id === routine.id)
          .map((move) => ({
            id: move.id,
            name: move.name,
            kind: move.kind === "timed" ? "timed" : "reps",
            perSide: move.per_side,
            sets: Number(move.sets),
            targetReps: move.target_reps == null ? null : Number(move.target_reps),
            durationSec: move.duration_sec == null ? null : Number(move.duration_sec),
            weightLb: move.weight_lb == null ? null : Number(move.weight_lb),
            restSec: move.rest_sec == null ? null : Number(move.rest_sec),
            maxSets: move.max_sets == null ? null : Number(move.max_sets),
            note: move.note,
          })),
      })),
    };
  }

  async saveRoutine(routine: Routine, options?: { midday?: boolean; sortOrder?: number }): Promise<void> {
    await tx(async (client) => {
      const existing = await rows<{ in_midday: boolean; sort_order: number }>(
        client,
        "SELECT in_midday, sort_order FROM mobility_routines WHERE id = $1",
        [routine.id],
      );
      const midday = options?.midday ?? existing[0]?.in_midday ?? routine.kind === "break";
      const sort = options?.sortOrder ?? existing[0]?.sort_order ?? 0;
      await client.query(
        `INSERT INTO mobility_routines (id, title, kind, detail, sort_order, in_midday)
         VALUES ($1,$2,$3,$4,$5,$6)
         ON CONFLICT (id) DO UPDATE
           SET title = EXCLUDED.title, kind = EXCLUDED.kind, detail = EXCLUDED.detail, sort_order = EXCLUDED.sort_order, in_midday = EXCLUDED.in_midday`,
        [routine.id, routine.title, routine.kind, routine.detail, sort, midday],
      );
      await client.query("DELETE FROM mobility_catalog_moves WHERE routine_id = $1", [routine.id]);
      for (let index = 0; index < routine.moves.length; index += 1) {
        const move = routine.moves[index];
        await client.query(
          `INSERT INTO mobility_catalog_moves
            (id, routine_id, name, kind, per_side, sets, target_reps, duration_sec, weight_lb, rest_sec, max_sets, note, sort_order)
           VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13)`,
          [move.id, routine.id, move.name, move.kind, move.perSide, move.sets, move.targetReps, move.durationSec, move.weightLb, move.restSec, move.maxSets ?? null, move.note, index],
        );
      }
    });
  }

  async dayOverride(date: string): Promise<string | null> {
    const found = await rows<{ routine: string }>(pool, "SELECT routine FROM mobility_day_overrides WHERE session_date = $1::date", [date]);
    return found[0]?.routine ?? null;
  }

  async setDayOverride(date: string, routine: string | null): Promise<void> {
    if (routine == null) {
      await pool.query("DELETE FROM mobility_day_overrides WHERE session_date = $1::date", [date]);
      return;
    }
    await pool.query(
      `INSERT INTO mobility_day_overrides (session_date, routine) VALUES ($1::date, $2)
       ON CONFLICT (session_date) DO UPDATE SET routine = EXCLUDED.routine`,
      [date, routine],
    );
  }

  async saveSchedule(input: { evening?: Array<string | null>; midday?: string[] }): Promise<void> {
    await tx(async (client) => {
      if (input.evening) {
        for (let weekday = 0; weekday < 7; weekday += 1) {
          await client.query(
            `INSERT INTO mobility_schedule (weekday, routine_id) VALUES ($1,$2)
             ON CONFLICT (weekday) DO UPDATE SET routine_id = EXCLUDED.routine_id`,
            [weekday, input.evening[weekday] ?? null],
          );
        }
      }
      if (input.midday) {
        await client.query("UPDATE mobility_routines SET in_midday = false");
        for (let index = 0; index < input.midday.length; index += 1) {
          await client.query("UPDATE mobility_routines SET in_midday = true, sort_order = $2 WHERE id = $1", [input.midday[index], index]);
        }
      }
    });
  }

  private async sessionsWhere(sql: string, params: unknown[]): Promise<MobilitySession[]> {
    const found = await rows<SessionRow>(pool, sql, params);
    const moves = await movesFor(pool, found.map((row) => row.id));
    return found.map((row) => sessionFrom(row, moves.get(row.id) ?? []));
  }

  async getSession(id: string): Promise<MobilitySession | null> {
    const found = await this.sessionsWhere(
      "SELECT id, kind, routine, session_date::text, note, completed_at FROM mobility_sessions WHERE id = $1 AND deleted_at IS NULL",
      [id],
    );
    return found[0] ?? null;
  }

  async listSessions(start: string, end: string): Promise<MobilitySession[]> {
    return this.sessionsWhere(
      `SELECT id, kind, routine, session_date::text, note, completed_at
       FROM mobility_sessions
       WHERE deleted_at IS NULL AND session_date >= $1::date AND session_date <= $2::date
       ORDER BY session_date, created_at`,
      [start, end],
    );
  }

  async logSession(input: {
    kind: "break" | "evening";
    routine: string;
    date: string;
    note: string | null;
    moves: MoveLog[];
    sourceKind: string;
    sourceClient: string | null;
  }): Promise<MobilitySession> {
    const id = randomUUID();
    await tx(async (client) => {
      await client.query(
        `INSERT INTO mobility_sessions (id, kind, routine, session_date, note, completed_at, source_kind, source_client)
         VALUES ($1,$2,$3,$4,$5,now(),$6,$7)`,
        [id, input.kind, input.routine, input.date, input.note, input.sourceKind, input.sourceClient],
      );
      await insertMoves(client, id, input.moves);
    });
    return (await this.getSession(id)) as MobilitySession;
  }

  async editSession(id: string, patch: { date?: string; note?: string | null; moves?: MoveLog[] }): Promise<MobilitySession | null> {
    const existing = await this.getSession(id);
    if (!existing) return null;
    await tx(async (client) => {
      await client.query("UPDATE mobility_sessions SET session_date = $2, note = $3 WHERE id = $1 AND deleted_at IS NULL", [
        id,
        patch.date ?? existing.date,
        patch.note !== undefined ? patch.note : existing.note,
      ]);
      if (patch.moves) {
        await client.query("DELETE FROM mobility_moves WHERE session_id = $1", [id]);
        await insertMoves(client, id, patch.moves);
      }
    });
    return this.getSession(id);
  }

  async deleteSession(id: string, now: Date): Promise<boolean> {
    const result = await pool.query("UPDATE mobility_sessions SET deleted_at = $2 WHERE id = $1 AND deleted_at IS NULL", [id, now]);
    return (result.rowCount ?? 0) > 0;
  }

  async restoreSession(id: string): Promise<MobilitySession | null> {
    const result = await pool.query("UPDATE mobility_sessions SET deleted_at = NULL WHERE id = $1 AND deleted_at IS NOT NULL", [id]);
    if ((result.rowCount ?? 0) === 0) return null;
    return this.getSession(id);
  }

  async listDeleted(): Promise<DeletedMobilitySession[]> {
    const found = await rows<SessionRow>(
      pool,
      `SELECT id, kind, routine, session_date::text, note, completed_at, deleted_at
       FROM mobility_sessions WHERE deleted_at IS NOT NULL ORDER BY deleted_at DESC`,
    );
    const moves = await movesFor(pool, found.map((row) => row.id));
    return found.map((row) => ({
      ...sessionFrom(row, moves.get(row.id) ?? []),
      deletedAt: row.deleted_at ? new Date(row.deleted_at).toISOString() : "",
    }));
  }

  async purgeDeleted(now: Date): Promise<void> {
    const cutoff = new Date(now.getTime() - 30 * 24 * 60 * 60 * 1000);
    await pool.query("DELETE FROM mobility_sessions WHERE deleted_at IS NOT NULL AND deleted_at < $1", [cutoff]);
  }

  async latestMove(moveId: string): Promise<{ sets: number | null; reps: number | null } | null> {
    const found = await rows<{ sets: number | null; reps: number | null }>(
      pool,
      `SELECT m.sets, m.reps
       FROM mobility_moves m
       JOIN mobility_sessions s ON s.id = m.session_id
       WHERE s.deleted_at IS NULL AND s.completed_at IS NOT NULL AND m.move_id = $1
       ORDER BY s.completed_at DESC
       LIMIT 1`,
      [moveId],
    );
    if (!found[0]) return null;
    return { sets: found[0].sets == null ? null : Number(found[0].sets), reps: found[0].reps == null ? null : Number(found[0].reps) };
  }

  async doneOn(date: string): Promise<Array<{ routine: string; id: string }>> {
    return rows<{ routine: string; id: string }>(
      pool,
      `SELECT routine, id FROM mobility_sessions
       WHERE deleted_at IS NULL AND completed_at IS NOT NULL AND session_date = $1::date
       ORDER BY created_at`,
      [date],
    );
  }

  async eveningDone(start: string, endExclusive: string): Promise<Array<{ date: string; routine: string }>> {
    const found = await rows<{ session_date: string; routine: string }>(
      pool,
      `SELECT session_date::text, routine FROM mobility_sessions
       WHERE deleted_at IS NULL AND completed_at IS NOT NULL AND kind = 'evening'
         AND session_date >= $1::date AND session_date < $2::date`,
      [start, endExclusive],
    );
    return found.map((row) => ({ date: row.session_date, routine: row.routine }));
  }

  async weekCounts(start: string, end: string): Promise<{ breaks: number; evenings: number }> {
    const found = await rows<{ kind: string; count: number }>(
      pool,
      `SELECT kind, COUNT(*)::int AS count FROM mobility_sessions
       WHERE deleted_at IS NULL AND completed_at IS NOT NULL
         AND session_date >= $1::date AND session_date <= $2::date
       GROUP BY kind`,
      [start, end],
    );
    return {
      breaks: Number(found.find((row) => row.kind === "break")?.count ?? 0),
      evenings: Number(found.find((row) => row.kind === "evening")?.count ?? 0),
    };
  }
}
