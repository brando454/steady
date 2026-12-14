export type CatchupPick = { muscle: string; exerciseId: string; sets: number };

/**
 * Suggest at most two added sets, about ten minutes, for the groups furthest behind.
 * An exercise already on the next day gets the extra sets. Otherwise the menu's back-safe pick is used.
 */
export function planCatchups(input: {
  groups: { muscle: string; sets: number; minSets: number; behind: boolean }[];
  menu: { muscle: string; exerciseId: string }[];
  onDay: { exerciseId: string; primary: string[] }[];
  capSets?: number;
}): CatchupPick[] {
  const cap = input.capSets ?? 2;
  const picks: CatchupPick[] = [];
  let used = 0;
  const behind = [...input.groups]
    .filter((group) => group.behind)
    .sort((a, b) => a.sets / Math.max(1, a.minSets) - b.sets / Math.max(1, b.minSets));
  for (const group of behind) {
    if (used >= cap) break;
    const programmed = input.onDay.find((item) => item.primary.includes(group.muscle));
    const menu = input.menu.find((item) => item.muscle === group.muscle);
    const exerciseId = programmed?.exerciseId ?? menu?.exerciseId;
    if (!exerciseId || picks.some((pick) => pick.exerciseId === exerciseId)) continue;
    const deficit = Math.max(1, Math.ceil(group.minSets - group.sets));
    const sets = Math.min(2, deficit, cap - used);
    if (sets < 1) continue;
    picks.push({ muscle: group.muscle, exerciseId, sets });
    used += sets;
  }
  return picks;
}
