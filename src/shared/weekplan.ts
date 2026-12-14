import { addDays, daysBetween } from "./time";

export type MachineFields = {
  seat: string | null;
  pad: string | null;
  handle: string | null;
  pin: string | null;
  note: string | null;
};

/** One short line for the workout screen. Empty when nothing is saved. */
export function machineLine(fields: MachineFields | null | undefined): string {
  if (!fields) return "";
  const parts = [
    fields.seat ? `Seat ${fields.seat}` : "",
    fields.pad ? `Pad ${fields.pad}` : "",
    fields.handle ? `Handle ${fields.handle}` : "",
    fields.pin ? `Pin ${fields.pin}` : "",
  ].filter(Boolean);
  if (parts.length) return parts.join(" · ");
  const note = fields.note?.trim() ?? "";
  return note.length > 42 ? `${note.slice(0, 42).trimEnd()}…` : note;
}

/** Settings belong to the exercise id, so a swap shows the new exercise's own notes. */
export function settingsForExercise<T>(byExerciseId: Map<string, T>, exerciseId: string): T | null {
  return byExerciseId.get(exerciseId) ?? null;
}

export function weeklyGoal(done: number, target: number): { done: number; target: number; hit: boolean } {
  const goal = Math.max(1, Math.round(target));
  const count = Math.max(0, Math.round(done));
  return { done: count, target: goal, hit: count >= goal };
}

/**
 * Drop about a third of the working sets. A single stays one.
 * Three or more keep at least two. Two can become one.
 */
export function deloadSetCount(planned: number): number {
  const sets = Math.max(1, Math.round(planned));
  const reduced = Math.max(1, Math.round((sets * 2) / 3));
  if (sets >= 3) return Math.max(2, reduced);
  return reduced;
}

export type DeloadConfig = {
  every: number;
  anchor: string;
  postponeFrom: string | null;
  pullWeek: string | null;
  pullReplaces: string | null;
  skipWeek: string | null;
  suggestDismissed: string | null;
};

/** Week 1 is the anchor. The Nth week, and every N after that, is the lighter week. */
export function scheduledDeload(weekStart: string, anchor: string, every: number): boolean {
  if (every < 2) return false;
  const weeks = Math.round(daysBetween(anchor, weekStart) / 7);
  if (weeks < 0) return false;
  return (weeks + 1) % every === 0;
}

export function isDeloadWeek(weekStart: string, config: DeloadConfig): boolean {
  if (config.skipWeek === weekStart) return false;
  if (config.pullWeek === weekStart) return true;
  if (config.postponeFrom === weekStart) return false;
  if (config.pullReplaces === weekStart) return false;
  if (config.postponeFrom && weekStart === addDays(config.postponeFrom, 7)) return true;
  return scheduledDeload(weekStart, config.anchor, config.every);
}

/** Two or more hurting sessions can offer to start a lighter week that is already due within two weeks. */
export function earlyDeloadSuggestion(input: {
  weekStart: string;
  hurtingSessions: number;
  config: DeloadConfig;
}): { replaceWeek: string } | null {
  if (input.hurtingSessions < 2) return null;
  if (input.config.suggestDismissed === input.weekStart) return null;
  if (isDeloadWeek(input.weekStart, input.config)) return null;
  for (const ahead of [1, 2]) {
    const week = addDays(input.weekStart, ahead * 7);
    if (isDeloadWeek(week, input.config)) return { replaceWeek: week };
  }
  return null;
}
