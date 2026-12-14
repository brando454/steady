export type BackFeel = "ok" | "tight" | "hurting";

/** Heavier or spine-loading lifts lose one set on a tight or hurting day. */
export const SPINE_LOAD_IDS = [
  "leg-press",
  "hip-thrust-machine",
  "suitcase-carry",
  "smith-split-squat",
  "step-up",
  "back-extension-45",
  "cable-pull-through",
];

/** These swap to their gentlest alternate on a tight day. Hurting also swaps anything else that has one. */
export const LESS_BACK_FRIENDLY_IDS = ["suitcase-carry", "back-extension-45", "cable-pull-through", "smith-split-squat"];

export function readBackFeel(value: unknown): BackFeel {
  if (value === "tight" || value === "hurting" || value === "ok") return value;
  return "ok";
}

/** Tight drops a set on spine-loading work and swaps the less back-friendly lifts. Hurting also swaps anything with a gentler alternate. */
export function flareAdjustment(
  exercise: { sets: number; spineLoad: boolean; backFriendly: boolean; gentleId: string | null },
  feel: BackFeel,
): { dropSet: boolean; swapTo: string | null } {
  if (feel === "ok") return { dropSet: false, swapTo: null };
  const swapTo = feel === "hurting" ? exercise.gentleId : exercise.backFriendly ? null : exercise.gentleId;
  return { dropSet: exercise.spineLoad && exercise.sets > 1, swapTo };
}

export function holdsProgression(feel: BackFeel): boolean {
  return feel === "tight" || feel === "hurting";
}
