export type LoggedSession = { weightLb: number | null; reps: number[] };

export type ProgressionHint = {
  kind: "add_weight" | "bump" | "swap" | "hold";
  label: string;
  reason: string;
  weightLb: number | null;
  swapExerciseId: string | null;
  swapName: string | null;
};

function sameWork(a: LoggedSession, b: LoggedSession): boolean {
  if (a.weightLb == null || b.weightLb == null || a.weightLb !== b.weightLb) return false;
  if (a.reps.length !== b.reps.length || a.reps.length === 0) return false;
  return a.reps.every((rep, index) => rep === b.reps[index]);
}

function hitTop(session: LoggedSession, repTop: number): boolean {
  return session.reps.length > 0 && session.reps.every((rep) => rep >= repTop);
}

/** Double progression. Nothing is applied until he taps it. A tight or hurting session does not push. */
export function progressionHint(input: {
  backHurting: boolean;
  feel?: "ok" | "tight" | "hurting";
  lighterWeek?: boolean;
  repTop: number;
  sessions: LoggedSession[];
  swapExerciseId?: string | null;
  swapName?: string | null;
}): ProgressionHint | null {
  const feel = input.feel ?? (input.backHurting ? "hurting" : "ok");
  if (input.lighterWeek && feel === "ok" && !input.backHurting) {
    return {
      kind: "hold",
      label: "Holding the same weight this week",
      reason: "This is a lighter week, so Steady is not suggesting more weight.",
      weightLb: null,
      swapExerciseId: null,
      swapName: null,
    };
  }
  if (feel === "tight" || feel === "hurting" || input.backHurting) {
    const tight = feel === "tight" && !input.backHurting;
    return {
      kind: "hold",
      label: tight ? "Holding steady on a tight day" : "Holding steady while your back settles",
      reason: tight
        ? "This is a tight-but-moving day, so Steady is not suggesting more weight."
        : "This session is flagged as a back day, so Steady is not suggesting more weight.",
      weightLb: null,
      swapExerciseId: null,
      swapName: null,
    };
  }
  const recent = input.sessions.filter((session) => session.reps.length > 0);
  const last = recent[0];
  if (!last || last.weightLb == null) return null;
  const step = 5;
  if (hitTop(last, input.repTop)) {
    const next = last.weightLb + step;
    return {
      kind: "add_weight",
      label: `Try ${step} lb more: ${next} lb`,
      reason: `All ${last.reps.length} sets hit ${input.repTop} last time, the top of the range. Next step is ${next} lb, then build the reps back up.`,
      weightLb: next,
      swapExerciseId: null,
      swapName: null,
    };
  }
  const repeated = recent.length >= 3 && recent.slice(0, 3).every((session) => sameWork(session, last));
  if (repeated) {
    const next = last.weightLb + step;
    return {
      kind: "bump",
      label: `Try ${step} lb more: ${next} lb`,
      reason: `The last 3 sessions were the same ${last.weightLb} lb and the same reps, short of ${input.repTop}. A small bump is enough.`,
      weightLb: next,
      swapExerciseId: null,
      swapName: null,
    };
  }
  const stalled = recent.length >= 3 && recent.slice(0, 3).every((session) => (session.weightLb ?? 0) <= (last.weightLb ?? 0) && Math.max(...session.reps) <= Math.max(...last.reps));
  if (stalled && input.swapExerciseId && input.swapName) {
    return {
      kind: "swap",
      label: `Try ${input.swapName}`,
      reason: `This has stalled for ${Math.min(recent.length, 3)} sessions. A back-safe swap keeps the same muscles without adding load.`,
      weightLb: null,
      swapExerciseId: input.swapExerciseId,
      swapName: input.swapName,
    };
  }
  return null;
}
