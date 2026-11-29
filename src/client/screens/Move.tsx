import { useEffect, useState } from "react";
import { api, messageOf } from "../api";
import {
  cueLine,
  doseLine,
  routineSummary,
  routineTitle,
  SWITCH_SIDES_SEC,
  type CatalogMove,
  type Routine,
} from "../../shared/mobility";
import { Banner } from "../ui";

type MenuItem = {
  routineId: string;
  title: string;
  detail: string;
  summary?: string;
  state: "done" | "next" | "todo";
};

type DayView = {
  date: string;
  breaks: MenuItem[];
  evening: MenuItem[];
  middayOptional?: boolean;
  weekLine: string;
  swingSets: number;
};

type Catalog = { routines: Routine[]; switchSidesSec: number };

type LoggedMove = {
  moveId: string;
  name: string;
  completed: boolean;
  sets: number | null;
  reps: number | null;
  durationSec: number | null;
  weightLb: number | null;
  perSide: boolean;
};

const QUICK = [
  ["back_core", "Back & core"],
  ["hips", "Hips"],
  ["swings", "Swings"],
  ["upper_back", "Upper back"],
] as const;

export function MoveScreen({ path }: { path: string }) {
  const routineId = path.startsWith("/move/") ? decodeURIComponent(path.slice("/move/".length)) : "";
  if (routineId) return <RoutineScreen routineId={routineId} />;
  return <MoveDay />;
}

function MoveDay() {
  const [day, setDay] = useState<DayView | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);

  useEffect(() => {
    api<DayView>("/api/mobility")
      .then(setDay)
      .catch((err) => setError(messageOf(err)));
  }, []);

  async function quick(routine: string) {
    setError(null);
    try {
      await api("/api/mobility", { method: "POST", body: JSON.stringify({ routine, quick: true }) });
      setDay(await api<DayView>("/api/mobility"));
      setOpen(false);
    } catch (err) {
      setError(messageOf(err));
    }
  }

  return (
    <>
      <h1>Move</h1>
      <Banner text={error} />
      {!day && !error && <p className="quiet">Loading…</p>}
      {day && (
        <>
          <p className="quiet">{day.weekLine}</p>
          <Block title="Midday" items={day.breaks} optional={day.middayOptional === true} empty="No break scheduled today." />
          <Block title="Evening" items={day.evening} optional={false} empty="Nothing scheduled. Log one if you did it." />
          <button type="button" className="secondary" onClick={() => setOpen((value) => !value)}>
            Log a break you already did
          </button>
          {open && (
            <section className="card">
              <p className="quiet">This marks the whole break done, without the walkthrough.</p>
              {QUICK.map(([id, title]) => (
                <button key={id} type="button" className="secondary" onClick={() => quick(id)}>
                  {title}
                </button>
              ))}
            </section>
          )}
        </>
      )}
    </>
  );
}

function Block({ title, items, optional, empty }: { title: string; items: MenuItem[]; optional: boolean; empty: string }) {
  return (
    <section className="card">
      <h2>{title}</h2>
      {optional && <p className="quiet">Nothing scheduled. A break is here if you want one.</p>}
      {items.length === 0 && !optional && <p className="quiet">{empty}</p>}
      {items.map((item) => (
        <a key={item.routineId} className="meal-row" href={`/move/${item.routineId}`}>
          <span>
            <span className="meal-name">{item.title}</span>
            <small className="quiet">{subtitle(item)}</small>
          </span>
        </a>
      ))}
    </section>
  );
}

function subtitle(item: MenuItem): string {
  const summary = item.summary ?? "";
  if (item.state === "next") return summary ? `Suggested · ${summary}` : "Suggested";
  if (item.state === "done") return summary ? `Done · ${summary}` : "Done";
  return summary || item.detail;
}

function RoutineScreen({ routineId }: { routineId: string }) {
  const [routine, setRoutine] = useState<Routine | null>(null);
  const [started, setStarted] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    api<Catalog>("/api/mobility/catalog")
      .then((catalog) => setRoutine(catalog.routines.find((item) => item.id === routineId) ?? null))
      .catch((err) => setError(messageOf(err)));
  }, [routineId]);

  if (!routine) {
    return (
      <>
        <a href="/move">Move</a>
        <Banner text={error} />
        {!error && <p className="quiet">Loading…</p>}
      </>
    );
  }
  if (!started) {
    return (
      <>
        <a href="/move">Move</a>
        <h1>{routineTitle(routine.id, routine.title)}</h1>
        <p className="quiet">{routineSummary(routine)}</p>
        <section className="card">
          {routine.moves.map((move) => (
            <div key={move.id}>
              <p>
                {move.name}, {doseLine(move)}
              </p>
              {cueLine(move) && <p className="quiet">{cueLine(move)}</p>}
            </div>
          ))}
        </section>
        <button type="button" className="primary" onClick={() => setStarted(true)}>
          Start
        </button>
      </>
    );
  }
  return <Walkthrough routine={routine} />;
}

function Walkthrough({ routine }: { routine: Routine }) {
  const [index, setIndex] = useState(0);
  const [phase, setPhase] = useState<"first" | "switch" | "second">("first");
  const [left, setLeft] = useState(0);
  const [running, setRunning] = useState(false);
  const [reps, setReps] = useState(routine.moves[0]?.targetReps == null ? "" : String(routine.moves[0].targetReps));
  const [setNumber, setSetNumber] = useState(0);
  const [logged, setLogged] = useState<LoggedMove[]>([]);
  const [rest, setRest] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const [finished, setFinished] = useState(false);

  useEffect(() => {
    if (!running && rest <= 0) return;
    const id = window.setInterval(() => {
      setLeft((value) => (running && value > 0 ? value - 1 : value));
      setRest((value) => (value > 0 ? value - 1 : value));
    }, 1000);
    return () => window.clearInterval(id);
  }, [running, rest > 0]);

  const move = routine.moves[index];

  useEffect(() => {
    if (!move || move.kind !== "timed" || !running || left > 0) return;
    if (phase === "first" && move.perSide) {
      setPhase("switch");
      setLeft(SWITCH_SIDES_SEC);
      return;
    }
    if (phase === "switch") {
      setPhase("second");
      setLeft(move.durationSec ?? 0);
      setRunning((move.durationSec ?? 0) > 0);
      return;
    }
    setRunning(false);
  }, [left, running, phase, move]);

  function arm(next: CatalogMove) {
    setPhase("first");
    setRunning(false);
    setLeft(0);
    setSetNumber(0);
    setReps(next.targetReps == null ? "" : String(next.targetReps));
  }

  function advance(entry: LoggedMove) {
    const nextLogged = [...logged, entry];
    const following = routine.moves[index + 1];
    if (move?.restSec && setNumber + 1 < (move.sets || 1)) return;
    if (!following) {
      setLogged(nextLogged);
      setFinished(true);
      return;
    }
    setLogged(nextLogged);
    setIndex(index + 1);
    arm(following);
  }

  async function save() {
    if (logged.length === 0) return;
    try {
      await api("/api/mobility", { method: "POST", body: JSON.stringify({ routine: routine.id, moves: logged }) });
      window.history.pushState({}, "", "/move");
      window.dispatchEvent(new PopStateEvent("popstate"));
    } catch (err) {
      setError(messageOf(err));
    }
  }

  if (finished) {
    return (
      <>
        <a href="/move">Move</a>
        <h1>Done</h1>
        <p className="quiet">{routineTitle(routine.id, routine.title)}</p>
        <button type="button" className="primary" disabled={logged.length === 0} onClick={() => void save()}>
          Save
        </button>
        <Banner text={error} />
      </>
    );
  }

  if (!move) return null;

  function clock(seconds: number) {
    return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
  }

  return (
    <>
      <a href="/move">Move</a>
      <Banner text={error} />
      {rest > 0 ? (
        <section className="card">
          <h2>Rest</h2>
          <p className="timer">{clock(rest)}</p>
          <button type="button" className="secondary" onClick={() => setRest(0)}>
            Skip rest
          </button>
        </section>
      ) : (
        <section className="card">
          <div className="title-row">
            <button type="button" className="linkish" disabled={index === 0} onClick={() => { if (index > 0) { setLogged((rows) => rows.slice(0, index - 1)); setIndex(index - 1); arm(routine.moves[index - 1]); } }}>
              Back
            </button>
            <p className="quiet">
              Move {index + 1} of {routine.moves.length}
            </p>
            <button
              type="button"
              className="linkish"
              onClick={() => {
                if (index + 1 >= routine.moves.length) setFinished(true);
                else {
                  setIndex(index + 1);
                  arm(routine.moves[index + 1]);
                }
              }}
            >
              Skip
            </button>
          </div>
          <h1>{move.name}</h1>
          <p>{doseLine(move)}</p>
          {move.kind === "timed" && move.perSide && (
            <p className="quiet">{phase === "second" ? "Right side" : phase === "switch" ? "Switch sides" : "Left side"}</p>
          )}
          {cueLine(move) && phase !== "switch" && <p className="quiet">{cueLine(move)}</p>}
          {move.kind === "timed" && phase === "switch" && (
            <>
              <p className="timer">{clock(left)}</p>
              <button
                type="button"
                className="secondary"
                onClick={() => {
                  setPhase("second");
                  setLeft(move.durationSec ?? 0);
                  setRunning((move.durationSec ?? 0) > 0);
                }}
              >
                Skip switch
              </button>
            </>
          )}
          {move.kind === "timed" && phase !== "switch" && (
            <>
              <p className="timer">{running || left > 0 ? clock(left) : move.durationSec ? clock(move.durationSec) : "Hold"}</p>
              {running ? (
                <button
                  type="button"
                  className="primary"
                  onClick={() => {
                    if (move.perSide && phase === "first") {
                      setPhase("switch");
                      setLeft(SWITCH_SIDES_SEC);
                      setRunning(true);
                      return;
                    }
                    setRunning(false);
                    advance({ moveId: move.id, name: move.name, completed: true, sets: move.sets, reps: null, durationSec: move.durationSec, weightLb: move.weightLb, perSide: move.perSide });
                  }}
                >
                  {move.perSide && phase === "first" ? "Side done" : "Done"}
                </button>
              ) : phase === "first" && (move.durationSec ?? 0) > 0 ? (
                <button
                  type="button"
                  className="primary"
                  onClick={() => {
                    setLeft(move.durationSec ?? 0);
                    setRunning((move.durationSec ?? 0) > 0);
                  }}
                >
                  Start timer
                </button>
              ) : (
                <button
                  type="button"
                  className="primary"
                  onClick={() =>
                    advance({ moveId: move.id, name: move.name, completed: true, sets: move.sets, reps: null, durationSec: move.durationSec, weightLb: move.weightLb, perSide: move.perSide })
                  }
                >
                  Done
                </button>
              )}
            </>
          )}
          {move.kind === "reps" && (
            <>
              {move.sets > 1 && (
                <p className="quiet">
                  Set {setNumber + 1} of {move.sets}
                </p>
              )}
              <label className="field">
                <span>{move.perSide ? "Reps per side" : "Reps"}</span>
                <input inputMode="numeric" value={reps} onChange={(event) => setReps(event.target.value)} />
              </label>
              <button
                type="button"
                className="primary"
                onClick={() => {
                  if (setNumber + 1 < move.sets) {
                    setSetNumber(setNumber + 1);
                    setRest(move.restSec ?? 0);
                    return;
                  }
                  advance({
                    moveId: move.id,
                    name: move.name,
                    completed: true,
                    sets: move.sets,
                    reps: Number(reps) || move.targetReps,
                    durationSec: null,
                    weightLb: move.weightLb,
                    perSide: move.perSide,
                  });
                }}
              >
                Done
              </button>
            </>
          )}
        </section>
      )}
    </>
  );
}
