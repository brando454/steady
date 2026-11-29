import { useEffect, useState } from "react";
import { api, messageOf } from "../api";
import { nextSidePhase, SWITCH_SIDES_SEC, type CatalogMove, type Routine } from "../../shared/mobility";
import { Banner } from "../ui";

type MenuItem = {
  routineId: string;
  title: string;
  detail: string;
  state: "done" | "next" | "todo";
};

type DayView = {
  date: string;
  breaks: MenuItem[];
  evening: MenuItem[];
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

export function MoveScreen({ path }: { path: string }) {
  const routineId = path.startsWith("/move/") ? decodeURIComponent(path.slice("/move/".length)) : "";
  if (routineId) return <Walkthrough routineId={routineId} />;
  return <MoveDay />;
}

function MoveDay() {
  const [day, setDay] = useState<DayView | null>(null);
  const [error, setError] = useState<string | null>(null);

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
          <Block title="Midday" items={day.breaks} empty="No break scheduled today." />
          <Block title="Evening" items={day.evening} empty="Nothing scheduled. Log one if you did it." />
          <section className="card">
            <h2>Already did a break</h2>
            <div className="stack">
              {["back_core", "hips", "swings", "upper_back"].map((id) => (
                <button key={id} type="button" className="secondary" onClick={() => quick(id)}>
                  {id.replaceAll("_", " ")}
                </button>
              ))}
            </div>
          </section>
        </>
      )}
    </>
  );
}

function Block({ title, items, empty }: { title: string; items: MenuItem[]; empty: string }) {
  return (
    <section className="card">
      <h2>{title}</h2>
      {items.length === 0 && <p className="quiet">{empty}</p>}
      {items.map((item) => (
        <a key={item.routineId} className="meal-row" href={`/move/${item.routineId}`}>
          <span>
            <span className="meal-name">{item.title}</span>
            <small className="quiet">{item.state === "next" ? "Suggested" : item.state === "done" ? "Done" : item.detail}</small>
          </span>
        </a>
      ))}
    </section>
  );
}

function Walkthrough({ routineId }: { routineId: string }) {
  const [routine, setRoutine] = useState<Routine | null>(null);
  const [index, setIndex] = useState(0);
  const [phase, setPhase] = useState<"first" | "switch" | "second" | "done">("first");
  const [left, setLeft] = useState(0);
  const [reps, setReps] = useState("");
  const [logged, setLogged] = useState<LoggedMove[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [rest, setRest] = useState(0);

  useEffect(() => {
    api<Catalog>("/api/mobility/catalog")
      .then((catalog) => {
        const found = catalog.routines.find((item) => item.id === routineId) ?? null;
        setRoutine(found);
        const first = found?.moves[0];
        setLeft(first?.durationSec ?? 0);
        setPhase("first");
      })
      .catch((err) => setError(messageOf(err)));
  }, [routineId]);

  useEffect(() => {
    if (left <= 0 && rest <= 0) return;
    const id = window.setInterval(() => {
      setLeft((value) => (value > 0 ? value - 1 : value));
      setRest((value) => (value > 0 ? value - 1 : value));
    }, 1000);
    return () => window.clearInterval(id);
  }, [left > 0, rest > 0]);

  useEffect(() => {
    const current = routine?.moves[index];
    if (!current || current.kind !== "timed" || left > 0) return;
    if (phase === "first" && current.perSide && current.durationSec != null) {
      setPhase("switch");
      setLeft(SWITCH_SIDES_SEC);
      return;
    }
    if (phase === "switch") {
      setPhase("second");
      setLeft(current.durationSec ?? 0);
    }
  }, [phase, left, routine, index]);

  const move = routine?.moves[index];

  function beginSwitch() {
    setPhase("switch");
    setLeft(SWITCH_SIDES_SEC);
  }

  function finishMove(entry: LoggedMove) {
    const next = [...logged, entry];
    const following = routine?.moves[index + 1];
    if (move?.restSec && following) {
      setRest(move.restSec);
    }
    if (!following) {
      void save(next);
      return;
    }
    setLogged(next);
    setIndex(index + 1);
    setPhase("first");
    setLeft(following.durationSec ?? 0);
    setReps(following.targetReps == null ? "" : String(following.targetReps));
  }

  async function save(moves: LoggedMove[]) {
    try {
      await api("/api/mobility", { method: "POST", body: JSON.stringify({ routine: routineId, moves }) });
      window.history.pushState({}, "", "/move");
      window.dispatchEvent(new PopStateEvent("popstate"));
    } catch (err) {
      setError(messageOf(err));
    }
  }

  if (!move || !routine) {
    return (
      <>
        <a href="/move">Move</a>
        <Banner text={error} />
        {!error && <p className="quiet">Loading…</p>}
      </>
    );
  }

  const sideLabel = move.perSide && move.kind === "timed" ? (phase === "second" ? "Right side" : phase === "switch" ? "Switch sides" : "Left side") : null;

  return (
    <>
      <a href="/move">Move</a>
      <h1>{routine.title}</h1>
      <Banner text={error} />
      {rest > 0 ? (
        <section className="card">
          <h2>Rest</h2>
          <p>{rest}s</p>
          <button type="button" className="secondary" onClick={() => setRest(0)}>
            Skip rest
          </button>
        </section>
      ) : (
        <section className="card">
          <h2>{move.name}</h2>
          {move.note && <p className="quiet">{move.note}</p>}
          {move.perSide && <p className="quiet">Per side</p>}
          {sideLabel && <p>{sideLabel}</p>}
          {move.kind === "timed" && phase === "switch" && (
            <button type="button" className="primary" onClick={() => setPhase(nextSidePhase("switch", "skipSwitch"))}>
              {left}s · tap to skip
            </button>
          )}
          {move.kind === "timed" && phase !== "switch" && (
            <>
              <p>{left > 0 ? `${left}s` : "Hold"}</p>
              <button
                type="button"
                className="primary"
                onClick={() => {
                  if (move.perSide && phase === "first") {
                    beginSwitch();
                    return;
                  }
                  finishMove({
                    moveId: move.id,
                    name: move.name,
                    completed: true,
                    sets: move.sets,
                    reps: null,
                    durationSec: move.durationSec,
                    weightLb: move.weightLb,
                    perSide: move.perSide,
                  });
                }}
              >
                {move.perSide && phase === "first" ? "Side done" : "Done"}
              </button>
            </>
          )}
          {move.kind === "reps" && (
            <>
              <label className="field">
                <span>{move.perSide ? "Reps per side" : "Reps"}</span>
                <input inputMode="numeric" value={reps} onChange={(event) => setReps(event.target.value)} />
              </label>
              <button
                type="button"
                className="primary"
                onClick={() =>
                  finishMove({
                    moveId: move.id,
                    name: move.name,
                    completed: true,
                    sets: move.sets,
                    reps: Number(reps) || move.targetReps,
                    durationSec: null,
                    weightLb: move.weightLb,
                    perSide: move.perSide,
                  })
                }
              >
                Log
              </button>
            </>
          )}
        </section>
      )}
    </>
  );
}
