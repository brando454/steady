import { randomUUID } from "node:crypto";
import { defaultPlan, type MobilityPlan, type Routine } from "../../shared/mobility";
import type { DeletedMobilitySession, MobilityRepo, MobilitySession, MoveLog } from "./repo";

type Stored = MobilitySession & { createdAt: number; deletedAt: string | null };

export class MemoryMobility implements MobilityRepo {
  plan: MobilityPlan;
  private sessions: Stored[] = [];
  private overrides = new Map<string, string>();

  constructor(plan?: MobilityPlan) {
    this.plan = plan ?? defaultPlan();
  }

  async getPlan(): Promise<MobilityPlan> {
    return this.plan;
  }

  async saveRoutine(routine: Routine, options?: { midday?: boolean; sortOrder?: number }): Promise<void> {
    const index = this.plan.routines.findIndex((item) => item.id === routine.id);
    if (index >= 0) this.plan.routines[index] = routine;
    else this.plan.routines.push(routine);
    if (options?.midday === true && !this.plan.midday.includes(routine.id)) this.plan.midday.push(routine.id);
    if (options?.midday === false) this.plan.midday = this.plan.midday.filter((id) => id !== routine.id);
    if (options?.sortOrder != null && this.plan.midday.includes(routine.id)) {
      this.plan.midday = this.plan.midday.filter((id) => id !== routine.id);
      const at = Math.max(0, Math.min(options.sortOrder, this.plan.midday.length));
      this.plan.midday.splice(at, 0, routine.id);
    }
  }

  async saveSchedule(input: { evening?: Array<string | null>; midday?: string[] }): Promise<void> {
    if (input.evening) this.plan.evening = [...input.evening];
    if (input.midday) this.plan.midday = [...input.midday];
  }

  async dayOverride(date: string): Promise<string | null> {
    return this.overrides.get(date) ?? null;
  }

  async setDayOverride(date: string, routine: string | null): Promise<void> {
    if (routine == null) this.overrides.delete(date);
    else this.overrides.set(date, routine);
  }

  async getSession(id: string): Promise<MobilitySession | null> {
    const session = this.sessions.find((item) => item.id === id && !item.deletedAt);
    return session ? publicSession(session) : null;
  }

  async listSessions(start: string, end: string): Promise<MobilitySession[]> {
    return this.sessions
      .filter((session) => !session.deletedAt && session.date >= start && session.date <= end)
      .sort((a, b) => a.date.localeCompare(b.date) || a.createdAt - b.createdAt)
      .map(publicSession);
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
    const session: Stored = {
      id: randomUUID(),
      kind: input.kind,
      routine: input.routine,
      date: input.date,
      note: input.note,
      completed: true,
      completedAt: new Date().toISOString(),
      moves: input.moves.map((move) => ({ ...move })),
      createdAt: Date.now(),
      deletedAt: null,
    };
    this.sessions.push(session);
    return publicSession(session);
  }

  async editSession(id: string, patch: { date?: string; note?: string | null; moves?: MoveLog[] }): Promise<MobilitySession | null> {
    const session = this.sessions.find((item) => item.id === id && !item.deletedAt);
    if (!session) return null;
    if (patch.date != null) session.date = patch.date;
    if (patch.note !== undefined) session.note = patch.note;
    if (patch.moves) session.moves = patch.moves.map((move) => ({ ...move }));
    return publicSession(session);
  }

  async deleteSession(id: string, now: Date): Promise<boolean> {
    const session = this.sessions.find((item) => item.id === id && !item.deletedAt);
    if (!session) return false;
    session.deletedAt = now.toISOString();
    return true;
  }

  async restoreSession(id: string): Promise<MobilitySession | null> {
    const session = this.sessions.find((item) => item.id === id && item.deletedAt);
    if (!session) return null;
    session.deletedAt = null;
    return publicSession(session);
  }

  async listDeleted(): Promise<DeletedMobilitySession[]> {
    return this.sessions
      .filter((session) => session.deletedAt)
      .sort((a, b) => (b.deletedAt ?? "").localeCompare(a.deletedAt ?? ""))
      .map((session) => ({ ...publicSession(session), deletedAt: session.deletedAt as string }));
  }

  async purgeDeleted(now: Date): Promise<void> {
    const cutoff = now.getTime() - 30 * 24 * 60 * 60 * 1000;
    this.sessions = this.sessions.filter((session) => !session.deletedAt || Date.parse(session.deletedAt) >= cutoff);
  }

  async latestMove(moveId: string): Promise<{ sets: number | null; reps: number | null } | null> {
    const found = this.sessions
      .filter((session) => !session.deletedAt && session.completed)
      .sort((a, b) => b.createdAt - a.createdAt);
    for (const session of found) {
      const move = session.moves.find((item) => item.moveId === moveId);
      if (move) return { sets: move.sets, reps: move.reps };
    }
    return null;
  }

  async doneOn(date: string): Promise<Array<{ routine: string; id: string }>> {
    return this.sessions
      .filter((session) => !session.deletedAt && session.completed && session.date === date)
      .sort((a, b) => a.createdAt - b.createdAt)
      .map((session) => ({ routine: session.routine, id: session.id }));
  }

  async eveningDone(start: string, endExclusive: string): Promise<Array<{ date: string; routine: string }>> {
    return this.sessions
      .filter((session) => !session.deletedAt && session.completed && session.kind === "evening" && session.date >= start && session.date < endExclusive)
      .map((session) => ({ date: session.date, routine: session.routine }));
  }

  async weekCounts(start: string, end: string): Promise<{ breaks: number; evenings: number }> {
    const rows = this.sessions.filter((session) => !session.deletedAt && session.completed && session.date >= start && session.date <= end);
    return {
      breaks: rows.filter((session) => session.kind === "break").length,
      evenings: rows.filter((session) => session.kind === "evening").length,
    };
  }
}

function publicSession(session: Stored): MobilitySession {
  return {
    id: session.id,
    kind: session.kind,
    routine: session.routine,
    date: session.date,
    note: session.note,
    completed: session.completed,
    completedAt: session.completedAt,
    moves: session.moves.map((move) => ({ ...move })),
  };
}
