export type HomeSeed = {
  dayId: string;
  exerciseId: string;
  name: string;
  sets: number;
  repsLabel: string;
  repCount: number;
  perSide: boolean;
  detail: string;
  measure?: "reps" | "meters" | "cardio";
  isCardio?: boolean;
  cardioMin?: number;
};

/** Mon–Fri home versions. Day ids match the program: a Monday through e Friday. */
export const HOME_ALTERNATES: HomeSeed[] = [
  { dayId: "a", exerciseId: "back-squat", name: "KB goblet squat", sets: 4, repsLabel: "10", repCount: 10, perSide: false, detail: "3-second lower, 1-second pause at the bottom. 35 lb kettlebell." },
  { dayId: "a", exerciseId: "bench-press", name: "Tempo push-up", sets: 4, repsLabel: "8–12", repCount: 8, perSide: false, detail: "3-second lower. Hands on the couch if reps drop below 8." },
  { dayId: "a", exerciseId: "rdl", name: "Single-leg KB RDL", sets: 3, repsLabel: "8 / side", repCount: 8, perSide: true, detail: "Hold a doorframe for balance. Hinge at the hips, flat back." },
  { dayId: "a", exerciseId: "barbell-row", name: "One-arm KB row", sets: 4, repsLabel: "10 / side", repCount: 10, perSide: true, detail: "Free hand on a chair." },
  { dayId: "a", exerciseId: "lateral-raise", name: "DB lateral raise", sets: 3, repsLabel: "15", repCount: 15, perSide: false, detail: "12 lb dumbbells. 2-second hold at the top." },
  { dayId: "a", exerciseId: "hanging-leg-raise", name: "Dead bug", sets: 3, repsLabel: "8 / side", repCount: 8, perSide: true, detail: "Slow, low back pressed down, exhale as you reach." },
  { dayId: "a", exerciseId: "easy-cardio", name: "Brisk walk", sets: 1, repsLabel: "10–15 min", repCount: 12, perSide: false, detail: "Around the block, or marching and easy jacks indoors.", measure: "cardio", isCardio: true, cardioMin: 12 },
  { dayId: "b", exerciseId: "bulgarian-split-squat", name: "Bulgarian split squat, 12 lb DBs", sets: 3, repsLabel: "10 / side", repCount: 10, perSide: true, detail: "Rear foot on the couch. 3-second lower." },
  { dayId: "b", exerciseId: "db-incline-press", name: "Band chest press", sets: 3, repsLabel: "12–15", repCount: 12, perSide: false, detail: "Anchor the band low in a door. 2-second squeeze." },
  { dayId: "b", exerciseId: "lat-pulldown", name: "Band lat pulldown", sets: 3, repsLabel: "12–15", repCount: 12, perSide: false, detail: "Anchor the band high in a door. Back to back with the press." },
  { dayId: "b", exerciseId: "farmer-carry", name: "KB suitcase carry", sets: 3, repsLabel: "40 m / side", repCount: 40, perSide: true, detail: "One side at a time. Stand tall, don't lean.", measure: "meters" },
  { dayId: "b", exerciseId: "bike-intervals", name: "KB swing intervals", sets: 1, repsLabel: "20 min", repCount: 20, perSide: false, detail: "5 min easy march, 6 rounds of 20 s swings and 100 s easy march, 3 min cooldown. Fast step-ups if your back is grumpy.", measure: "cardio", isCardio: true, cardioMin: 20 },
  { dayId: "c", exerciseId: "overhead-press", name: "Half-kneeling one-arm KB press", sets: 4, repsLabel: "6–8 / side", repCount: 6, perSide: true, detail: "Kneeling keeps the low back from arching. 3-second lower." },
  { dayId: "c", exerciseId: "weighted-pull-up", name: "Kneeling band lat pulldown", sets: 4, repsLabel: "12–15", repCount: 12, perSide: false, detail: "Anchor high in a door. 2-second pause with elbows at your ribs." },
  { dayId: "c", exerciseId: "leg-press", name: "Pause goblet squat", sets: 3, repsLabel: "12", repCount: 12, perSide: false, detail: "35 lb kettlebell. Pause at the bottom." },
  { dayId: "c", exerciseId: "leg-curl", name: "Single-leg glute bridge", sets: 3, repsLabel: "12 / side", repCount: 12, perSide: true, detail: "2-second hold at the top." },
  { dayId: "c", exerciseId: "face-pull", name: "Band face pull", sets: 3, repsLabel: "15", repCount: 15, perSide: false, detail: "Back to back with the raise." },
  { dayId: "c", exerciseId: "lateral-raise", name: "DB lateral raise", sets: 3, repsLabel: "15", repCount: 15, perSide: false, detail: "12 lb dumbbells." },
  { dayId: "c", exerciseId: "db-curl", name: "DB curl", sets: 3, repsLabel: "12–15", repCount: 12, perSide: false, detail: "12 lb dumbbells. 3-second lower." },
  { dayId: "c", exerciseId: "pushdown", name: "Band triceps pushdown", sets: 3, repsLabel: "12–15", repCount: 12, perSide: false, detail: "Anchor the band high." },
  { dayId: "c", exerciseId: "easy-cardio", name: "Brisk walk or easy step-ups", sets: 1, repsLabel: "8–10 min", repCount: 9, perSide: false, detail: "Easy pace.", measure: "cardio", isCardio: true, cardioMin: 9 },
  { dayId: "d", exerciseId: "goblet-or-lunge", name: "KB goblet squat or DB reverse lunge", sets: 3, repsLabel: "10", repCount: 10, perSide: false, detail: "Lunges are 8 a side, holding the 12s." },
  { dayId: "d", exerciseId: "pushup-or-press", name: "Push-up", sets: 3, repsLabel: "to near failure", repCount: 8, perSide: false, detail: "Stop 2 short of failure." },
  { dayId: "d", exerciseId: "sa-db-row", name: "One-arm KB row", sets: 3, repsLabel: "10 / side", repCount: 10, perSide: true, detail: "Free hand on a chair." },
  { dayId: "d", exerciseId: "pallof-or-crunch", name: "Band Pallof press", sets: 3, repsLabel: "10 / side", repCount: 10, perSide: true, detail: "2-second hold. Bird dog 3 × 6 a side after." },
  { dayId: "d", exerciseId: "steady-cardio", name: "Brisk walk", sets: 1, repsLabel: "20–30 min", repCount: 25, perSide: false, detail: "Or march, jacks, and step-ups in 5-minute blocks.", measure: "cardio", isCardio: true, cardioMin: 25 },
  { dayId: "e", exerciseId: "trap-bar-deadlift", name: "B-stance KB deadlift", sets: 4, repsLabel: "8 / side", repCount: 8, perSide: true, detail: "Most weight on the front leg. 3-second lower, flat back." },
  { dayId: "e", exerciseId: "front-squat", name: "1½-rep goblet squat", sets: 3, repsLabel: "8", repCount: 8, perSide: false, detail: "Down, halfway up, down, all the way up counts as 1." },
  { dayId: "e", exerciseId: "dip", name: "Close-grip push-up", sets: 3, repsLabel: "8–12", repCount: 8, perSide: false, detail: "Elbows tight. Easier on the shoulders than chair dips." },
  { dayId: "e", exerciseId: "chest-supported-row", name: "Band seated row", sets: 3, repsLabel: "15", repCount: 15, perSide: false, detail: "Sit tall." },
  { dayId: "e", exerciseId: "calf-raise", name: "Single-leg calf raise", sets: 3, repsLabel: "12 / side", repCount: 12, perSide: true, detail: "On a step, holding a 12 lb dumbbell." },
  { dayId: "e", exerciseId: "farmer-carry", name: "KB front-rack carry", sets: 3, repsLabel: "40 m / side", repCount: 40, perSide: true, detail: "Bell at the shoulder, ribs down.", measure: "meters" },
  { dayId: "e", exerciseId: "optional-intervals", name: "KB swing EMOM", sets: 1, repsLabel: "10 min", repCount: 10, perSide: false, detail: "10–15 swings at the top of each minute.", measure: "cardio", isCardio: true, cardioMin: 10 },
];

export function homeExerciseId(dayId: string, exerciseId: string): string {
  return `home-${dayId}-${exerciseId}`;
}
