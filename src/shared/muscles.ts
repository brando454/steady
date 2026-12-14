export const MUSCLE_IDS = [
  "quads",
  "glutes",
  "hamstrings",
  "chest",
  "upper_back",
  "shoulders",
  "biceps",
  "triceps",
  "core",
  "calves",
] as const;

export type MuscleId = (typeof MUSCLE_IDS)[number];

export const MUSCLE_LABELS: Record<MuscleId, string> = {
  quads: "Quads",
  glutes: "Glutes",
  hamstrings: "Hamstrings",
  chest: "Chest",
  upper_back: "Upper back / lats",
  shoulders: "Shoulders",
  biceps: "Biceps",
  triceps: "Triceps",
  core: "Core",
  calves: "Calves",
};

export type MuscleTarget = { muscle: MuscleId; minSets: number; maxSets: number };

/** Rough weekly working-set targets. Small groups sit a bit lower. */
export const DEFAULT_MUSCLE_TARGETS: MuscleTarget[] = [
  { muscle: "quads", minSets: 8, maxSets: 12 },
  { muscle: "glutes", minSets: 8, maxSets: 12 },
  { muscle: "hamstrings", minSets: 8, maxSets: 12 },
  { muscle: "chest", minSets: 8, maxSets: 12 },
  { muscle: "upper_back", minSets: 8, maxSets: 12 },
  { muscle: "shoulders", minSets: 8, maxSets: 12 },
  { muscle: "biceps", minSets: 6, maxSets: 10 },
  { muscle: "triceps", minSets: 6, maxSets: 10 },
  { muscle: "core", minSets: 8, maxSets: 12 },
  { muscle: "calves", minSets: 4, maxSets: 6 },
];

export function isMuscleId(value: string): value is MuscleId {
  return (MUSCLE_IDS as readonly string[]).includes(value);
}

export type CoverageGroup = {
  muscle: MuscleId;
  label: string;
  sets: number;
  minSets: number;
  maxSets: number;
  behind: boolean;
  daysSince: number | null;
};

export function coverageFromSets(
  logged: { exerciseId: string; at: string; primary: string[]; secondary: string[] }[],
  targets: MuscleTarget[],
  asOf: string,
): CoverageGroup[] {
  const totals = new Map<MuscleId, number>();
  const last = new Map<MuscleId, string>();
  for (const muscle of MUSCLE_IDS) totals.set(muscle, 0);
  for (const row of logged) {
    const day = row.at.slice(0, 10);
    for (const id of row.primary) {
      if (!isMuscleId(id)) continue;
      totals.set(id, (totals.get(id) ?? 0) + 1);
      if (!last.get(id) || day > (last.get(id) ?? "")) last.set(id, day);
    }
    for (const id of row.secondary) {
      if (!isMuscleId(id)) continue;
      totals.set(id, (totals.get(id) ?? 0) + 0.5);
      if (!last.get(id) || day > (last.get(id) ?? "")) last.set(id, day);
    }
  }
  const asOfMs = Date.parse(`${asOf}T00:00:00Z`);
  return targets.map((target) => {
    const sets = Math.round((totals.get(target.muscle) ?? 0) * 10) / 10;
    const trained = last.get(target.muscle);
    const daysSince = trained ? Math.round((asOfMs - Date.parse(`${trained}T00:00:00Z`)) / 86_400_000) : null;
    return {
      muscle: target.muscle,
      label: MUSCLE_LABELS[target.muscle],
      sets,
      minSets: target.minSets,
      maxSets: target.maxSets,
      behind: sets < target.minSets,
      daysSince,
    };
  });
}
