import {
  isWorkday,
  nextSwingSets,
  routinePreview,
  routineSummary,
  routineTitle,
  SWITCH_SIDES_SEC,
  weekDates,
  weekdayIndex,
  type CatalogMove,
  type MenuItem,
  type MobilityPlan,
  type Routine,
} from "../../shared/mobility";
import { addDays, civilDate, weekStartCivil } from "../../shared/time";
import { HttpError, cleanText, readDate } from "../util";
import type { MobilityRepo, MobilitySession, MoveLog } from "./repo";

export type DayView = {
  date: string;
  breaks: MenuItem[];
  evening: MenuItem[];
  eveningAlternate: { routineId: string; title: string } | null;
  middayOptional: boolean;
  weekLine: string;
  moveLine: string;
  swingSets: number;
};

function routineOf(plan: MobilityPlan, id: string): Routine | undefined {
  return plan.routines.find((routine) => routine.id === id);
}

function progressionMove(plan: MobilityPlan): CatalogMove | null {
  for (const routine of plan.routines) {
    const move = routine.moves.find((item) => item.maxSets != null);
    if (move) return move;
  }
  return null;
}

export async function swingSetsFor(repo: MobilityRepo, plan: MobilityPlan): Promise<number> {
  const move = progressionMove(plan);
  if (!move) return 3;
  const last = await repo.latestMove(move.id);
  return nextSwingSets(last?.sets ?? null, last?.reps ?? null, move.targetReps ?? 10, move.sets, move.maxSets ?? move.sets);
}

function withSwingSets(plan: MobilityPlan, swingSets: number): Routine[] {
  const move = progressionMove(plan);
  if (!move) return plan.routines;
  return plan.routines.map((routine) => ({
    ...routine,
    moves: routine.moves.map((item) => (item.id === move.id ? { ...item, sets: swingSets } : item)),
  }));
}

function markSuggested(items: Omit<MenuItem, "state">[], done: Set<string>): MenuItem[] {
  let marked = false;
  return items.map((item) => {
    if (done.has(item.routineId)) return { ...item, state: "done" as const };
    if (!marked) {
      marked = true;
      return { ...item, state: "next" as const };
    }
    return { ...item, state: "todo" as const };
  });
}

function eveningScheduled(plan: MobilityPlan, iso: string): string | null {
  const id = plan.evening[weekdayIndex(iso)] ?? null;
  if (!id || !routineOf(plan, id)) return null;
  return id;
}

async function missedEvening(repo: MobilityRepo, plan: MobilityPlan, date: string): Promise<string | null> {
  const start = weekStartCivil(date);
  const dates = weekDates(start).filter((day) => day < date);
  if (dates.length === 0) return null;
  const done = await repo.eveningDone(start, date);
  const finished = new Set(done.map((row) => `${row.date}:${row.routine}`));
  let missed: string | null = null;
  for (const day of dates) {
    const scheduled = eveningScheduled(plan, day);
    if (scheduled && !finished.has(`${day}:${scheduled}`)) missed = scheduled;
  }
  return missed;
}

export async function day(repo: MobilityRepo, dateInput?: unknown): Promise<DayView> {
  const date = dateInput == null || dateInput === "" ? civilDate(new Date()) : readDate(dateInput);
  const plan = await repo.getPlan();
  const doneRows = await repo.doneOn(date);
  const done = new Map<string, string>();
  for (const row of doneRows) if (!done.has(row.routine)) done.set(row.routine, row.id);
  const doneIds = new Set(done.keys());
  const middayOptional = !isWorkday(date);
  const breakRows = plan.midday
    .map((id) => routineOf(plan, id))
    .filter((routine): routine is Routine => routine != null)
    .map((routine) => ({
      routineId: routine.id,
      title: routineTitle(routine.id, routine.title),
      detail: routinePreview(routine),
      summary: routineSummary(routine),
      sessionId: done.get(routine.id) ?? null,
    }));
  const breaks = (middayOptional ? breakRows.map((item) => ({ ...item, state: doneIds.has(item.routineId) ? ("done" as const) : ("todo" as const) })) : markSuggested(breakRows, doneIds)).map(
    (item) => ({ ...item, sessionId: done.get(item.routineId) ?? null }),
  );
  const override = await repo.dayOverride(date);
  const swapped = override && routineOf(plan, override) ? override : null;
  const scheduled = swapped ?? eveningScheduled(plan, date);
  const catchUp = scheduled ? null : await missedEvening(repo, plan, date);
  const eveningId = scheduled ?? catchUp;
  const eveningRoutine = eveningId ? routineOf(plan, eveningId) : undefined;
  const evening = eveningRoutine
    ? markSuggested(
        [{
          routineId: eveningRoutine.id,
          title: routineTitle(eveningRoutine.id, eveningRoutine.title),
          detail: scheduled ? routinePreview(eveningRoutine) : `From earlier this week · ${routinePreview(eveningRoutine)}`,
          summary: routineSummary(eveningRoutine),
          sessionId: null,
        }],
        doneIds,
      ).map((item) => ({ ...item, sessionId: done.get(item.routineId) ?? null }))
    : [];
  const otherEvening = eveningRoutine?.id === "evening_hips" ? "evening_upper" : eveningRoutine?.id === "evening_upper" ? "evening_hips" : null;
  const other = otherEvening ? routineOf(plan, otherEvening) : undefined;
  const sessions = await repo.listSessions(date, date);
  const withLog = (items: MenuItem[]): MenuItem[] =>
    items.map((item) => {
      const session = sessions.find((row) => row.routine === item.routineId && row.completed);
      return {
        ...item,
        completion: session ? ("done" as const) : ("not_done" as const),
        completedAt: session?.completedAt ?? null,
        loggedMoves: session
          ? session.moves.map((move) => ({
              name: move.name,
              sets: move.sets,
              reps: move.reps,
              durationSec: move.durationSec,
              weightLb: move.weightLb,
              perSide: move.perSide,
            }))
          : [],
      };
    });
  const loggedBreaks = withLog(breaks);
  const loggedEvening = withLog(evening);
  const week = await repo.weekCounts(weekStartCivil(date), addDays(weekStartCivil(date), 6));
  const nextBreak = loggedBreaks.find((item) => item.state === "next");
  const nextEvening = loggedEvening.find((item) => item.state === "next");
  const todayBits = [
    nextBreak ? nextBreak.title : loggedBreaks.some((item) => item.state === "done") ? "Breaks done" : middayOptional ? "Optional break" : "No break yet",
    nextEvening ? nextEvening.title : loggedEvening.some((item) => item.state === "done") ? "Evening done" : null,
  ].filter(Boolean);
  return {
    date,
    breaks: loggedBreaks,
    evening: loggedEvening,
    eveningAlternate: other ? { routineId: other.id, title: routineTitle(other.id, other.title) } : null,
    middayOptional,
    weekLine: `This week: ${week.breaks === 1 ? "1 break" : `${week.breaks} breaks`} · ${week.evenings === 1 ? "1 evening session" : `${week.evenings} evening sessions`}`,
    moveLine: todayBits.join(" · "),
    swingSets: await swingSetsFor(repo, plan),
  };
}

export async function list(repo: MobilityRepo, from: unknown, to: unknown): Promise<MobilitySession[]> {
  return repo.listSessions(readDate(from), readDate(to));
}

export async function catalog(repo: MobilityRepo) {
  const plan = await repo.getPlan();
  const swingSets = await swingSetsFor(repo, plan);
  return { ...plan, swingSets, switchSidesSec: SWITCH_SIDES_SEC };
}

export async function appCatalog(repo: MobilityRepo) {
  const plan = await repo.getPlan();
  const swingSets = await swingSetsFor(repo, plan);
  return { routines: withSwingSets(plan, swingSets), swingSets, switchSidesSec: SWITCH_SIDES_SEC };
}

function numberOrNull(value: unknown): number | null {
  if (value == null || value === "") return null;
  const number = Number(value);
  if (!Number.isFinite(number)) return null;
  return number;
}

function movesFromBody(routine: Routine, bodyMoves: unknown, quick: boolean, swingSets: number | null): MoveLog[] {
  if (quick || !Array.isArray(bodyMoves) || bodyMoves.length === 0) {
    return routine.moves.map((move) => ({
      moveId: move.id,
      name: move.name,
      completed: true,
      sets: move.maxSets != null && swingSets != null ? swingSets : move.sets,
      reps: move.targetReps,
      durationSec: move.durationSec,
      weightLb: move.weightLb,
      perSide: move.perSide,
    }));
  }
  return bodyMoves.map((entry, index) => {
    const move = entry as Record<string, unknown>;
    const known = routine.moves.find((item) => item.id === String(move.moveId ?? "")) ?? routine.moves[index];
    return {
      moveId: String(move.moveId ?? known?.id ?? `move-${index}`),
      name: String(move.name ?? known?.name ?? "Move"),
      completed: move.completed !== false,
      sets: numberOrNull(move.sets) ?? known?.sets ?? null,
      reps: numberOrNull(move.reps),
      durationSec: numberOrNull(move.durationSec),
      weightLb: numberOrNull(move.weightLb),
      perSide: move.perSide === true || known?.perSide === true,
    };
  });
}

export async function log(repo: MobilityRepo, body: Record<string, unknown>, source?: { kind: string; client: string | null }): Promise<MobilitySession> {
  const routineId = String(body.routine ?? "");
  const plan = await repo.getPlan();
  const routine = routineOf(plan, routineId);
  if (!routine) throw new HttpError(400, "Unknown routine");
  const date = body.date == null || body.date === "" ? civilDate(new Date()) : readDate(body.date);
  const swingSets = await swingSetsFor(repo, plan);
  const moves = movesFromBody(routine, body.moves, body.quick === true, swingSets);
  return repo.logSession({
    kind: routine.kind,
    routine: routine.id,
    date,
    note: body.note == null ? null : String(body.note).slice(0, 500),
    moves,
    sourceKind: source?.kind ?? "app",
    sourceClient: source?.client ?? null,
  });
}

export async function edit(repo: MobilityRepo, id: string, body: Record<string, unknown>): Promise<MobilitySession> {
  const plan = await repo.getPlan();
  const existing = await repo.getSession(id);
  if (!existing) throw new HttpError(404, "Session not found");
  const routine = routineOf(plan, existing.routine);
  const patch: { date?: string; note?: string | null; moves?: MoveLog[] } = {};
  if (body.date != null && body.date !== "") patch.date = readDate(body.date);
  if (body.note !== undefined) patch.note = body.note == null ? null : String(body.note).slice(0, 500);
  if (Array.isArray(body.moves)) {
    if (!routine) throw new HttpError(400, "Unknown routine");
    patch.moves = movesFromBody(routine, body.moves, false, null);
  }
  const saved = await repo.editSession(id, patch);
  if (!saved) throw new HttpError(404, "Session not found");
  return saved;
}

export async function remove(repo: MobilityRepo, id: string, now: Date): Promise<void> {
  if (!(await repo.deleteSession(id, now))) throw new HttpError(404, "Session not found");
}

export async function restore(repo: MobilityRepo, id: string, now: Date): Promise<MobilitySession> {
  await repo.purgeDeleted(now);
  const saved = await repo.restoreSession(id);
  if (!saved) throw new HttpError(404, "Session not found");
  return saved;
}

export async function listDeleted(repo: MobilityRepo, now: Date) {
  await repo.purgeDeleted(now);
  return repo.listDeleted();
}

function parseMove(entry: unknown, index: number): CatalogMove {
  const move = entry as Record<string, unknown>;
  const name = cleanText(move?.name, "Move", 80);
  const kind = move?.kind === "timed" ? "timed" : move?.kind === "reps" ? "reps" : null;
  if (!kind) throw new HttpError(400, "Move kind must be reps or timed");
  const sets = Math.round(Number(move?.sets ?? 1));
  if (!Number.isFinite(sets) || sets < 1 || sets > 20) throw new HttpError(400, "Sets look off");
  const maxSets = move?.maxSets == null || move.maxSets === "" ? null : Math.round(Number(move.maxSets));
  if (maxSets != null && (!Number.isFinite(maxSets) || maxSets < sets || maxSets > 20)) throw new HttpError(400, "Swing cap looks off");
  const idText = move?.id == null || move.id === "" ? "" : cleanText(move.id, "Move", 40);
  const id = idText || `${name.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "") || "move"}-${index + 1}`;
  if (!/^[a-z0-9_-]{1,40}$/.test(id)) throw new HttpError(400, "Move id looks off");
  return {
    id,
    name,
    kind,
    perSide: move?.perSide === true,
    sets,
    targetReps: numberOrNull(move?.targetReps),
    durationSec: numberOrNull(move?.durationSec) == null ? null : Math.round(Number(move.durationSec)),
    weightLb: numberOrNull(move?.weightLb),
    restSec: numberOrNull(move?.restSec) == null ? null : Math.round(Number(move.restSec)),
    maxSets,
    note: move?.note == null || move.note === "" ? null : cleanText(move.note, "Note", 200),
  };
}

export async function updateRoutine(repo: MobilityRepo, id: string, body: Record<string, unknown>): Promise<Routine> {
  if (!/^[a-z0-9_-]{1,40}$/.test(id)) throw new HttpError(400, "Unknown routine");
  const plan = await repo.getPlan();
  const existing = routineOf(plan, id);
  const kind = body.kind == null || body.kind === "" ? existing?.kind : body.kind === "break" || body.kind === "evening" ? body.kind : null;
  if (!kind) throw new HttpError(400, "Routine kind must be break or evening");
  if (!existing && (body.title == null || body.title === "")) throw new HttpError(400, "Unknown routine");
  const title = body.title == null || body.title === "" ? existing?.title ?? "" : cleanText(body.title, "Title", 80);
  const detail = body.detail == null ? existing?.detail ?? "" : cleanText(body.detail, "Detail", 200, false);
  const moves = Array.isArray(body.moves) ? body.moves.map(parseMove) : existing?.moves ?? [];
  const seen = new Set<string>();
  for (const move of moves) {
    if (seen.has(move.id)) throw new HttpError(400, "Move ids must be unique");
    seen.add(move.id);
  }
  const routine: Routine = { id, title, kind, detail, moves };
  const midday = body.midday === true ? true : body.midday === false ? false : undefined;
  const sortOrder = body.sortOrder == null || body.sortOrder === "" ? undefined : Math.round(Number(body.sortOrder));
  await repo.saveRoutine(routine, { midday, sortOrder: Number.isFinite(sortOrder) ? sortOrder : undefined });
  return routine;
}

const DAY_KEYS = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"];

function eveningList(value: unknown, plan: MobilityPlan): Array<string | null> {
  let raw: unknown[];
  if (Array.isArray(value)) raw = value;
  else if (value && typeof value === "object") {
    const record = value as Record<string, unknown>;
    raw = DAY_KEYS.map((key, index) => (record[key] !== undefined ? record[key] : record[String(index)]));
  } else {
    throw new HttpError(400, "Evening schedule needs seven days");
  }
  if (raw.length !== 7) throw new HttpError(400, "Evening schedule needs seven days");
  return raw.map((entry) => {
    if (entry == null || entry === "") return null;
    const id = String(entry);
    if (!routineOf(plan, id)) throw new HttpError(400, "Unknown routine");
    return id;
  });
}

export async function setEveningToday(repo: MobilityRepo, body: Record<string, unknown>): Promise<DayView> {
  const date = body.date == null || body.date === "" ? civilDate(new Date()) : readDate(body.date);
  const routine = body.routine == null || body.routine === "" ? null : String(body.routine);
  if (routine != null && routine !== "evening_hips" && routine !== "evening_upper") throw new HttpError(400, "Unknown routine");
  await repo.setDayOverride(date, routine);
  return day(repo, date);
}

export async function setSchedule(repo: MobilityRepo, body: Record<string, unknown>): Promise<MobilityPlan> {
  const plan = await repo.getPlan();
  const next: { evening?: Array<string | null>; midday?: string[] } = {};
  if (body.evening !== undefined) next.evening = eveningList(body.evening, plan);
  if (body.midday !== undefined) {
    if (!Array.isArray(body.midday)) throw new HttpError(400, "Midday menu must be a list of routines");
    const midday = body.midday.map((id) => String(id));
    if (new Set(midday).size !== midday.length) throw new HttpError(400, "Midday menu repeats a routine");
    for (const id of midday) if (!routineOf(plan, id)) throw new HttpError(400, "Unknown routine");
    next.midday = midday;
  }
  await repo.saveSchedule(next);
  return repo.getPlan();
}
