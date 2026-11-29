import type { MobilityPlan, Routine } from "../../shared/mobility";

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
  routine: string;
  date: string;
  note: string | null;
  completed: boolean;
  completedAt: string | null;
  moves: MoveLog[];
};

export type DeletedMobilitySession = MobilitySession & { deletedAt: string };

export interface MobilityRepo {
  getPlan(): Promise<MobilityPlan>;
  saveRoutine(routine: Routine, options?: { midday?: boolean; sortOrder?: number }): Promise<void>;
  saveSchedule(input: { evening?: Array<string | null>; midday?: string[] }): Promise<void>;
  dayOverride(date: string): Promise<string | null>;
  setDayOverride(date: string, routine: string | null): Promise<void>;
  listSessions(start: string, end: string): Promise<MobilitySession[]>;
  getSession(id: string): Promise<MobilitySession | null>;
  logSession(input: {
    kind: "break" | "evening";
    routine: string;
    date: string;
    note: string | null;
    moves: MoveLog[];
    sourceKind: string;
    sourceClient: string | null;
  }): Promise<MobilitySession>;
  editSession(id: string, patch: { date?: string; note?: string | null; moves?: MoveLog[] }): Promise<MobilitySession | null>;
  deleteSession(id: string, now: Date): Promise<boolean>;
  restoreSession(id: string): Promise<MobilitySession | null>;
  listDeleted(): Promise<DeletedMobilitySession[]>;
  purgeDeleted(now: Date): Promise<void>;
  latestMove(moveId: string): Promise<{ sets: number | null; reps: number | null } | null>;
  doneOn(date: string): Promise<Array<{ routine: string; id: string }>>;
  eveningDone(start: string, endExclusive: string): Promise<Array<{ date: string; routine: string }>>;
  weekCounts(start: string, end: string): Promise<{ breaks: number; evenings: number }>;
}
