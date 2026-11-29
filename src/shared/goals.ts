/** Brandon's written training goals. Seeded once when the goals table is empty. */
export const DEFAULT_FITNESS_GOALS: { text: string; category: string; target: string | null }[] = [
  {
    text: "Strength, endurance, and general health (not primarily fat loss).",
    category: "fitness",
    target: null,
  },
  {
    text: "Build muscle while keeping weight around 215 lb.",
    category: "weight",
    target: "215 lb",
  },
  {
    text: "Strengthen back and core and improve hip mobility to prevent injury.",
    category: "mobility",
    target: null,
  },
  {
    text: "Functional fitness plus aesthetics with no muscle group neglected.",
    category: "training",
    target: null,
  },
];
