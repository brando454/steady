import type { Macros, Ramp } from "./logic";
import type { ProgressionHint } from "./progression";
import type { DayGlucose, MealGlucose } from "./mealGlucose";
import type { WorkoutGlucose } from "./workoutGlucose";

export type MealDTO = {
  id: string;
  name: string;
  calories: number;
  protein: number;
  carbs: number;
  fat: number;
  note: string | null;
  photo: string | null;
  loggedAt: string;
  timeLabel: string;
  date: string;
  /** Sensor glucose around this meal. Null when Nightscout is not configured. */
  glucose?: MealGlucose | null;
};

export type FavoriteDTO = {
  id: string;
  name: string;
  calories: number;
  protein: number;
  carbs: number;
  fat: number;
  note: string | null;
};

export type SetDTO = {
  id: string;
  setIndex: number;
  weightLb: number | null;
  reps: number | null;
  durationSec: number | null;
  note: string | null;
  isPr: boolean;
  prKind: "weight" | "e1rm" | null;
  loggedAt: string | null;
  label: string;
  migrated: boolean;
  skipped: boolean;
  /** gym or home, stamped when the set is logged. Null on older sets. */
  place?: "gym" | "home" | null;
};

export type SessionExerciseDTO = {
  id: string;
  exerciseId: string;
  name: string;
  patternLabel: string;
  muscles: string;
  sortOrder: number;
  isCardio: boolean;
  setsPlanned: number;
  repsLabel: string;
  repCount: number;
  measure: string;
  perSide: boolean;
  notes: string | null;
  cardioMin: number | null;
  lastTime: string;
  lastWeightLb: number | null;
  prLine: string;
  supersetGroup: string | null;
  supersetOrder: number | null;
  skipped: boolean;
  swaps: { id: string; name: string }[];
  sets: SetDTO[];
  hint?: ProgressionHint | null;
  /** Per-exercise machine setup. Null when nothing is saved. Follows the current exercise id. */
  machine?: {
    exerciseId: string;
    seat: string | null;
    pad: string | null;
    handle: string | null;
    pin: string | null;
    note: string | null;
    line: string;
  } | null;
};

export type SessionDTO = {
  id: string;
  dayId: string | null;
  name: string;
  startedAt: string;
  completedAt: string | null;
  weekStart: string;
  rampNote: string | null;
  exercises: SessionExerciseDTO[];
  /** Set once the session is finished. Null while the workout is still open. */
  glucose: WorkoutGlucose | null;
  /** gym or home. Older sessions are gym. */
  place?: "gym" | "home";
  backHurting?: boolean;
  /** ok, tight, or hurting. Older clients only read backHurting. */
  backFeel?: "ok" | "tight" | "hurting";
  quick?: boolean;
};

export type { ProgressionHint };

export type CatchupOfferDTO = {
  id: string;
  dayId: string;
  dayName: string;
  muscle: string;
  label: string;
  exerciseId: string;
  exerciseName: string;
  sets: number;
};

export type CoverageDTO = {
  weekStart: string;
  groups: {
    muscle: string;
    label: string;
    sets: number;
    minSets: number;
    maxSets: number;
    behind: boolean;
    daysSince: number | null;
    sessionSets?: number;
  }[];
  catchups: CatchupOfferDTO[];
};

export type DayDTO = {
  id: string;
  name: string;
  summary: string;
  status: "done" | "in_progress" | "todo";
  suggested: boolean;
  doneWeekday: string | null;
  sessionId: string | null;
  /** Place of the open session, when one exists. */
  place?: "gym" | "home" | null;
  exercises: { name: string; detail: string; isCardio: boolean; homeName?: string | null; homeDetail?: string | null }[];
};

export type HomeAlternateDTO = {
  exerciseId: string;
  name: string;
  sets: number;
  repsLabel: string;
  repCount: number;
  perSide: boolean;
  detail: string | null;
  measure: string;
  isCardio: boolean;
  cardioMin: number | null;
};

export type ProgramExerciseDTO = {
  programExerciseId: number;
  exerciseId: string;
  name: string;
  patternLabel: string;
  muscles: string;
  sortOrder: number;
  sets: number;
  repsLabel: string;
  repCount: number;
  measure: string;
  perSide: boolean;
  notes: string | null;
  isCardio: boolean;
  cardioMin: number | null;
  supersetGroup: string | null;
  supersetOrder: number | null;
  swaps: { id: string; name: string }[];
  lastWeightLb: number | null;
  /** Best set of the previous session, the same line the workout screen shows. Null when there is no history. */
  lastTime: string | null;
  lastReps: number | null;
  lastSessionWeightLb: number | null;
  homeAlternate?: HomeAlternateDTO | null;
};

export type ProgramDayDTO = {
  id: string;
  name: string;
  summary: string;
  sortOrder: number;
  exercises: ProgramExerciseDTO[];
};

export type ProgramDTO = { days: ProgramDayDTO[] };

export type WeekDTO = {
  weekStart: string;
  weekEnd: string;
  rangeLabel: string;
  doneCount: number;
  total: number;
  rampNote: string | null;
  days: DayDTO[];
};

export type WidgetTodayDTO = {
  date: string;
  updatedAt: string;
  line: string;
  breaks: number;
  evenings: number;
};

export type TodayDTO = {
  date: string;
  dateLabel: string;
  greeting: string;
  glucoseDay: DayGlucose | null;
  move: { line: string; weekLine: string };
  suggestion: null | {
    dayId: string;
    name: string;
    status: "todo" | "in_progress" | "done";
    sessionId: string | null;
    rampNote: string | null;
    summary: string;
    place?: "gym" | "home";
    lines: string[];
    completedToday: boolean;
    prCount: number;
    setCount: number;
    resultLine: string;
    glucose: WorkoutGlucose | null;
  };
  weekDone: number;
  weekTotal: number;
  dayNote?: string | null;
  weekGoal?: {
    done: number;
    target: number;
    hit: boolean;
    weeks: { weekStart: string; done: number; target: number; hit: boolean }[];
  };
  deload?: {
    weekStart: string;
    active: boolean;
    every: number;
    banner: string | null;
    suggestion: { replaceWeek: string } | null;
  };
};

export type SettingsDTO = {
  displayName: string;
  calories: number;
  protein: number;
  carbs: number;
  fat: number;
  weightLb: number;
  ramp: Ramp;
  rampNote: string | null;
  aiConfigured: boolean;
  samples: boolean;
};

export type FoodDayDTO = {
  date: string;
  today: string;
  nowTime: string;
  meals: MealDTO[];
  favorites: FavoriteDTO[];
  aiConfigured: boolean;
  totals: Macros;
  targets: Macros;
  left: Macros;
  /** Sensor glucose for this civil day. Today runs through now. Null when Nightscout is not configured. */
  glucoseDay: DayGlucose | null;
};

export type WeightPoint = { date: string; weightLb: number | null; average: number | null };

export type WeightDTO = {
  target: number;
  average: number | null;
  count: number;
  change: number | null;
  hint: { tone: "steady" | "up" | "down" | "wait"; text: string };
  today: number | null;
  points: WeightPoint[];
};

export type HistoryItem = {
  id: string;
  name: string;
  date: string;
  dateLabel: string;
  weekday: string;
  durationLabel: string;
  prCount: number;
  finished: boolean;
};

export type ExerciseHistoryDTO = {
  id: string;
  name: string;
  measure: string;
  best: null | { label: string; e1rm: number | null; dateLabel: string };
  chartLabel: string;
  series: { date: string; value: number; label: string }[];
  sessions: {
    sessionId: string;
    dateLabel: string;
    workoutName: string;
    sets: { label: string; isPr: boolean }[];
    place?: "gym" | "home" | null;
  }[];
  swaps?: { date: string; dateLabel: string; fromName: string; toName: string }[];
};

export type GlucoseDTO =
  | {
      available: false;
      reason?: string;
      detail?: string;
      mgdl?: number;
      arrow?: string;
      label?: string;
      at?: string;
      minutesAgo?: number;
    }
  | {
      available: true;
      mgdl: number;
      arrow: string;
      label: string;
      at: string;
      minutesAgo: number;
    };
