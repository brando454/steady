import { addDays } from "./time";

/** A move is either counted reps or a timed hold. Per-side timed holds run one side, then the other. */
export type MoveKind = "reps" | "timed";

export type CatalogMove = {
  id: string;
  name: string;
  kind: MoveKind;
  /** Left then right. Timed moves pause for a switch countdown between sides. */
  perSide: boolean;
  sets: number;
  targetReps: number | null;
  /** Seconds for one side, or for the whole hold when it is not per side. */
  durationSec: number | null;
  weightLb: number | null;
  /** Rest between sets. Only swings use this. */
  restSec: number | null;
  /** When set, `sets` is the starting count and this is the cap. Swings start at 3 and stop at 5. */
  maxSets?: number | null;
  note: string | null;
};

export type RoutineId = "back_core" | "hips" | "swings" | "upper_back" | "evening_hips" | "evening_upper";

export type Routine = {
  id: string;
  title: string;
  kind: "break" | "evening";
  detail: string;
  moves: CatalogMove[];
};

export type MobilityPlan = {
  routines: Routine[];
  /** Sunday through Saturday. Null means nothing is scheduled that evening. */
  evening: Array<string | null>;
  /** Midday break routine ids, in menu order. */
  midday: string[];
};

const bell = 35;

export const ROUTINES: Routine[] = [
  {
    id: "back_core",
    title: "Back and core",
    kind: "break",
    detail: "Suitcase carry, bird dogs, dead bugs, Turkish get-up",
    moves: [
      { id: "suitcase-carry", name: "Suitcase carry", kind: "reps", perSide: true, sets: 2, targetReps: 35, durationSec: null, weightLb: bell, restSec: null, note: "30–40 steps per side, twice." },
      { id: "bird-dogs", name: "Bird dogs", kind: "reps", perSide: true, sets: 1, targetReps: 6, durationSec: null, weightLb: null, restSec: null, note: "6 per side." },
      { id: "dead-bugs", name: "Dead bugs", kind: "reps", perSide: true, sets: 1, targetReps: 8, durationSec: null, weightLb: null, restSec: null, note: "8 per side." },
      { id: "turkish-get-up", name: "Turkish get-up", kind: "reps", perSide: true, sets: 1, targetReps: 2, durationSec: null, weightLb: bell, restSec: null, note: "1–2 per side." },
    ],
  },
  {
    id: "hips",
    title: "Hips",
    kind: "break",
    detail: "90/90 switches, couch stretch, goblet squat hold, hip airplanes",
    moves: [
      { id: "ninety-switches", name: "90/90 switches", kind: "reps", perSide: false, sets: 1, targetReps: 8, durationSec: null, weightLb: null, restSec: null, note: null },
      { id: "couch-stretch-break", name: "Couch stretch", kind: "timed", perSide: true, sets: 1, targetReps: null, durationSec: 45, weightLb: null, restSec: null, note: "45 sec per side." },
      { id: "goblet-squat-hold", name: "Goblet squat hold", kind: "timed", perSide: false, sets: 1, targetReps: null, durationSec: 40, weightLb: bell, restSec: null, note: "Knees pried open, 30–45 sec." },
      { id: "hip-airplanes", name: "Hip airplanes", kind: "reps", perSide: true, sets: 1, targetReps: 5, durationSec: null, weightLb: null, restSec: null, note: "Hold a counter. 5 per side." },
    ],
  },
  {
    id: "swings",
    title: "Swings",
    kind: "break",
    detail: "Kettlebell swings, building from 3 × 10 to 5 × 10",
    moves: [
      { id: "kb-swing", name: "Kettlebell swing", kind: "reps", perSide: false, sets: 3, targetReps: 10, durationSec: null, weightLb: bell, restSec: 60, maxSets: 5, note: "Hip hinge, not a squat." },
    ],
  },
  {
    id: "upper_back",
    title: "Upper back",
    kind: "break",
    detail: "Halos and open books",
    moves: [
      { id: "halos", name: "Halos", kind: "reps", perSide: true, sets: 1, targetReps: 8, durationSec: null, weightLb: bell, restSec: null, note: "8 each direction." },
      { id: "open-books-break", name: "Open books", kind: "reps", perSide: true, sets: 1, targetReps: 8, durationSec: null, weightLb: null, restSec: null, note: "8 per side." },
    ],
  },
  {
    id: "evening_hips",
    title: "Hip mobility",
    kind: "evening",
    detail: "Couch stretch, 90/90 rotations, hamstring floss, ankle rocks, deep squat hold, glute bridges",
    moves: [
      { id: "evening-couch", name: "Couch stretch", kind: "timed", perSide: true, sets: 1, targetReps: null, durationSec: 120, weightLb: null, restSec: null, note: "2 min per side." },
      { id: "evening-90-rotations", name: "90/90 hip rotations", kind: "reps", perSide: true, sets: 2, targetReps: 6, durationSec: null, weightLb: null, restSec: null, note: "2 × 6 per side." },
      { id: "hamstring-floss", name: "Hamstring floss", kind: "reps", perSide: true, sets: 1, targetReps: 10, durationSec: null, weightLb: null, restSec: null, note: "10 per side." },
      { id: "ankle-rocks", name: "Ankle rocks", kind: "reps", perSide: true, sets: 1, targetReps: 10, durationSec: null, weightLb: null, restSec: null, note: "10 per side." },
      { id: "deep-squat-hold", name: "Deep squat hold", kind: "timed", perSide: false, sets: 1, targetReps: null, durationSec: 120, weightLb: null, restSec: null, note: "2 min." },
      { id: "glute-bridges", name: "Glute bridges", kind: "reps", perSide: false, sets: 2, targetReps: 12, durationSec: null, weightLb: null, restSec: null, note: "2 × 12." },
    ],
  },
  {
    id: "evening_upper",
    title: "Upper-body mobility",
    kind: "evening",
    detail: "Thoracic extensions, open books, wall slides, band dislocates, doorway stretch",
    moves: [
      { id: "thoracic-extensions", name: "Foam roller thoracic extensions", kind: "reps", perSide: false, sets: 3, targetReps: 3, durationSec: null, weightLb: null, restSec: null, note: "3 spots × 3 breaths." },
      { id: "open-books-evening", name: "Open books", kind: "reps", perSide: true, sets: 1, targetReps: 10, durationSec: null, weightLb: null, restSec: null, note: "10 per side." },
      { id: "wall-slides", name: "Wall slides", kind: "reps", perSide: false, sets: 2, targetReps: 10, durationSec: null, weightLb: null, restSec: null, note: "2 × 10." },
      { id: "band-dislocates", name: "Band dislocates", kind: "reps", perSide: false, sets: 2, targetReps: 10, durationSec: null, weightLb: null, restSec: null, note: "2 × 10." },
      { id: "doorway-stretch", name: "Doorway lat/pec stretch", kind: "timed", perSide: true, sets: 1, targetReps: null, durationSec: 30, weightLb: null, restSec: null, note: "30 sec per side." },
    ],
  },
];

export const BREAK_ORDER: RoutineId[] = ["back_core", "hips", "swings", "upper_back"];

export function defaultPlan(): MobilityPlan {
  return {
    routines: ROUTINES.map((routine) => ({ ...routine, moves: routine.moves.map((move) => ({ ...move })) })),
    evening: [null, "evening_hips", "evening_upper", "evening_hips", "evening_upper", "evening_hips", null],
    midday: [...BREAK_ORDER],
  };
}

export const SWITCH_SIDES_SEC = 3;

export function routineById(id: string): Routine | null {
  return ROUTINES.find((routine) => routine.id === id) ?? null;
}

/** 0 Sunday … 6 Saturday, for a YYYY-MM-DD civil date. */
export function weekdayIndex(iso: string): number {
  const [year, month, day] = iso.split("-").map(Number);
  return new Date(Date.UTC(year, month - 1, day)).getUTCDay();
}

/** Hips Mon/Wed/Fri. Upper body Tue and Thu. Nothing scheduled Sat/Sun. */
export function scheduledEvening(iso: string): RoutineId | null {
  switch (weekdayIndex(iso)) {
    case 1:
    case 3:
    case 5:
      return "evening_hips";
    case 2:
    case 4:
      return "evening_upper";
    default:
      return null;
  }
}

export function isWorkday(iso: string): boolean {
  const day = weekdayIndex(iso);
  return day >= 1 && day <= 5;
}

export type MenuState = "done" | "next" | "todo";

export type MenuItem = {
  routineId: string;
  title: string;
  detail: string;
  summary: string;
  state: MenuState;
  sessionId: string | null;
  /** done when a session was logged, not_done when the menu item was not logged. */
  completion?: "done" | "not_done";
  completedAt?: string | null;
  loggedMoves?: { name: string; sets: number | null; reps: number | null; durationSec: number | null; weightLb: number | null; perSide: boolean }[];
};

export function routineTitle(id: string, title: string): string {
  if (id === "back_core") return "Back & core";
  return title;
}

export function formatHold(seconds: number): string {
  if (seconds >= 60 && seconds % 60 === 0) {
    const minutes = seconds / 60;
    return minutes === 1 ? "1 min" : `${minutes} min`;
  }
  return `${seconds} sec`;
}

/** One dose line, such as "2 min per side" or "2 × 6 per side". */
export function doseLine(move: CatalogMove): string {
  if (move.note && /spots|breaths|steps|direction/i.test(move.note)) return move.note.replace(/\.$/, "");
  const side = move.perSide ? " per side" : "";
  const weight = move.weightLb ? ` · ${move.weightLb} lb` : "";
  if (move.kind === "timed") {
    if (move.durationSec == null) return `Hold${side}`;
    return `${formatHold(move.durationSec)}${side}`;
  }
  if (move.targetReps == null) return move.perSide ? `Per side${weight}` : `Reps${weight}`;
  const reps = Number.isInteger(move.targetReps) ? String(move.targetReps) : String(move.targetReps);
  if (move.sets > 1) return `${move.sets} × ${reps}${side}${weight}`;
  return `${reps}${side}${weight}`;
}

/** A coaching cue, when the catalog note says more than the dose. */
export function cueLine(move: CatalogMove): string | null {
  if (!move.note) return null;
  const sentence = move.note.split(". ")[0].replace(/\.$/, "");
  if (/hinge|counter|pried/i.test(sentence)) return sentence;
  return null;
}

export function routineSeconds(routine: Routine): number {
  let seconds = 0;
  for (const move of routine.moves) {
    if (move.kind === "timed") {
      const hold = move.durationSec ?? 30;
      seconds += hold * (move.perSide ? 2 : 1);
      if (move.perSide) seconds += SWITCH_SIDES_SEC;
    } else {
      const sets = Math.max(1, move.sets);
      seconds += sets * 45;
      if (move.restSec) seconds += Math.max(0, sets - 1) * move.restSec;
    }
  }
  return seconds;
}

export function routineMinutes(routine: Routine): number {
  return Math.max(1, Math.round(routineSeconds(routine) / 60));
}

export function routineSummary(routine: Routine): string {
  const minutes = routineMinutes(routine);
  const count = routine.moves.length;
  return `~${minutes} min · ${count} ${count === 1 ? "move" : "moves"}`;
}

/** Move names plus the estimated minutes, the line under a menu card. */
export function routinePreview(routine: Routine): string {
  const names = routine.moves.slice(0, 4).map((move) => move.name);
  const extra = routine.moves.length > 4 ? ` +${routine.moves.length - 4}` : "";
  return `${names.join(", ")}${extra} · ${routineMinutes(routine)} min`;
}

/** Next not-done item in menu order. One suggestion per block. */
export function markSuggested(items: Omit<MenuItem, "state">[], done: Set<string>): MenuItem[] {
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

/**
 * Evening block: today's scheduled routine if there is one.
 * On a day with nothing scheduled, surface only the latest missed evening this week, not a backlog.
 */
export function eveningItems(input: {
  date: string;
  doneToday: Set<string>;
  missed: RoutineId | null;
}): MenuItem[] {
  const scheduled = scheduledEvening(input.date);
  if (scheduled) {
    const routine = routineById(scheduled);
    if (!routine) return [];
    return markSuggested([{ routineId: scheduled, title: routineTitle(scheduled, routine.title), detail: routine.detail, summary: routineSummary(routine), sessionId: null }], input.doneToday);
  }
  if (!input.missed || input.doneToday.has(input.missed)) return [];
  const routine = routineById(input.missed);
  if (!routine) return [];
  return markSuggested([{ routineId: input.missed, title: routineTitle(input.missed, routine.title), detail: "From earlier this week", summary: routineSummary(routine), sessionId: null }], input.doneToday);
}

export function breakItems(doneToday: Set<string>): MenuItem[] {
  return markSuggested(
    BREAK_ORDER.map((id) => {
      const routine = routineById(id)!;
      return { routineId: id, title: routineTitle(id, routine.title), detail: routine.detail, summary: routineSummary(routine), sessionId: null };
    }),
    doneToday,
  );
}

/** Swings grow by one set after a session that finished every set at the target reps, up to the cap. */
export function nextSwingSets(lastSets: number | null, lastReps: number | null, targetReps = 10, start = 3, max = 5): number {
  const floor = Math.max(1, start);
  const cap = Math.max(floor, max);
  if (lastSets == null || lastReps == null) return floor;
  if (lastReps >= targetReps && lastSets >= floor && lastSets < cap) return lastSets + 1;
  return Math.min(cap, Math.max(floor, lastSets));
}

export type SidePhase = "first" | "switch" | "second" | "done";

/** Timed per-side holds: finish side 1, switch countdown, then side 2. A tap skips the switch. */
export function nextSidePhase(phase: SidePhase, event: "complete" | "skipSwitch"): SidePhase {
  if (phase === "first" && event === "complete") return "switch";
  if (phase === "switch" && (event === "complete" || event === "skipSwitch")) return "second";
  if (phase === "second" && event === "complete") return "done";
  return phase;
}

export function weekDates(weekStart: string): string[] {
  return Array.from({ length: 7 }, (_, index) => addDays(weekStart, index));
}
