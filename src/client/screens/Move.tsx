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
  eveningAlternate?: { routineId: string; title: string } | null;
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

  async function swap(routine: string) {
    setError(null);
    try {
      setDay(await api<DayView>("/api/mobility/evening", { method: "POST", body: JSON.stringify({ routine }) }));
    } catch (err) {
      setError(messageOf(err));
    }
  }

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
          {day.eveningAlternate && (
            <button type="button" className="linkish" onClick={() => void swap(day.eveningAlternate!.routineId)}>
              Swap to {day.eveningAlternate.title}
            </button>
          )}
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
            <span className="meal-name">
              {item.title}
              {item.state === "next" ? " · Suggested" : item.state === "done" ? " · Done" : ""}
            </span>
            <small className="quiet">{item.detail}</small>
          </span>
        </a>
      ))}
    </section>
  );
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

function Ring({ seconds, total, caption }: { seconds: number; total: number; caption: string }) {
  const frac = total <= 0 ? 0 : Math.min(1, seconds / total);
  const label = `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
  return (
    <div className="ring-wrap">
      <div className="ring" style={{ background: `conic-gradient(var(--accent) ${frac * 360}deg, var(--fill) 0)` }}>
        <span>{label}</span>
      </div>
      <p className="quiet">{caption}</p>
    </div>
  );
}

function Walkthrough({ routine }: { routine: Routine }) {
  const [index, setIndex] = useState(0);
  const [phase, setPhase] = useState<"first" | "switch" | "second">("first");
  const [left, setLeft] = useState(0);
  const [budget, setBudget] = useState(0);
  const [running, setRunning] = useState(false);
  const [restPaused, setRestPaused] = useState(false);
  const [note, setNote] = useState("");
  const [addingNote, setAddingNote] = useState(false);
  const [reading, setReading] = useState<{ mgdl: number; arrow?: string; label?: string } | null>(null);
  const [reps, setReps] = useState(routine.moves[0]?.targetReps == null ? "" : String(routine.moves[0].targetReps));
  const [setNumber, setSetNumber] = useState(0);
  const [logged, setLogged] = useState<LoggedMove[]>([]);
  const [rest, setRest] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const [finished, setFinished] = useState(false);
  const [sessionId, setSessionId] = useState<string | null>(null);
  const [editingId, setEditingId] = useState<string | null>(null);

  useEffect(() => {
    if (!running && rest <= 0) return;
    const id = window.setInterval(() => {
      setLeft((value) => (running && value > 0 ? value - 1 : value));
      setRest((value) => (!restPaused && value > 0 ? value - 1 : value));
    }, 1000);
    return () => window.clearInterval(id);
  }, [running, restPaused, rest > 0]);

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

  useEffect(() => {
    if (!finished) return;
    api<{ mgdl?: number; arrow?: string; label?: string; available?: boolean; reason?: string }>("/api/glucose")
      .then((data) => {
        if (data.mgdl != null && (data.available || data.reason === "stale")) {
          setReading({ mgdl: data.mgdl, arrow: data.arrow, label: data.label });
        }
      })
      .catch(() => undefined);
  }, [finished]);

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
    const body = JSON.stringify({ routine: routine.id, moves: logged, note: note.trim() || undefined });
    try {
      if (sessionId) {
        await api(`/api/mobility/${sessionId}`, { method: "PUT", body: JSON.stringify({ moves: logged, note: note.trim() }) });
      } else {
        const saved = await api<{ id: string }>("/api/mobility", { method: "POST", body });
        setSessionId(saved.id);
      }
    } catch (err) {
      setError(messageOf(err));
    }
  }

  function resultOf(entry: LoggedMove): string {
    if (entry.durationSec != null) return `${entry.durationSec}s${entry.perSide ? " per side" : ""}`;
    if (entry.reps == null) return entry.perSide ? "Per side" : "Done";
    const sets = (entry.sets ?? 1) > 1 ? `${entry.sets} × ` : "";
    const weight = entry.weightLb ? ` · ${entry.weightLb} lb` : "";
    return `${sets}${entry.reps}${entry.perSide ? " per side" : ""}${weight}`;
  }

  if (finished) {
    return (
      <>
        <a href="/move">Move</a>
        <h1>{routineTitle(routine.id, routine.title)} done</h1>
        <p className="quiet">{routineSummary(routine)}</p>
        {reading && (
          <p className="quiet">
            {Math.round(reading.mgdl)} mg/dL {reading.arrow ?? ""} {reading.label ?? ""}
          </p>
        )}
        <section className="card">
          {logged.map((entry, entryIndex) => (
            <div key={`${entry.moveId}-${entryIndex}`}>
              <div className="title-row">
                <span>{entry.name}</span>
                <span className="quiet">{resultOf(entry)}</span>
                <button
                  type="button"
                  className="linkish"
                  onClick={() => {
                    const closing = editingId === `${entryIndex}`;
                    setEditingId(closing ? null : `${entryIndex}`);
                    if (closing && sessionId) void save();
                  }}
                >
                  {editingId === `${entryIndex}` ? "Done" : "Edit"}
                </button>
              </div>
              {editingId === `${entryIndex}` &&
                (entry.durationSec != null ? (
                  <label className="field">
                    <span>Seconds</span>
                    <input
                      inputMode="numeric"
                      value={String(entry.durationSec)}
                      onChange={(event) =>
                        setLogged((rows) => rows.map((row, index) => (index === entryIndex ? { ...row, durationSec: Number(event.target.value) || 0 } : row)))
                      }
                    />
                  </label>
                ) : (
                  <label className="field">
                    <span>{entry.perSide ? "Reps per side" : "Reps"}</span>
                    <input
                      inputMode="numeric"
                      value={entry.reps == null ? "" : String(entry.reps)}
                      onChange={(event) =>
                        setLogged((rows) => rows.map((row, index) => (index === entryIndex ? { ...row, reps: Number(event.target.value) } : row)))
                      }
                    />
                  </label>
                ))}
            </div>
          ))}
        </section>
        {addingNote ? (
          <label className="field">
            <span>Note</span>
            <input value={note} onChange={(event) => setNote(event.target.value)} />
          </label>
        ) : (
          <button type="button" className="linkish" onClick={() => setAddingNote(true)}>
            Add a note
          </button>
        )}
        <button type="button" className="primary" disabled={logged.length === 0} onClick={() => void save()}>
          {sessionId ? "Save changes" : "Save"}
        </button>
        {sessionId && (
          <button
            type="button"
            className="secondary"
            onClick={() => {
              window.history.pushState({}, "", "/move");
              window.dispatchEvent(new PopStateEvent("popstate"));
            }}
          >
            Done
          </button>
        )}
        <Banner text={error} />
      </>
    );
  }

  if (!move) return null;

  function clock(seconds: number) {
    return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
  }

  function nudge(delta: number) {
    setLeft((value) => Math.max(0, value + delta));
    setBudget((value) => Math.max(0, value + delta));
  }

  return (
    <>
      <a href="/move">Move</a>
      <Banner text={error} />
      {rest > 0 ? (
        <section className="card">
          <h2>Rest</h2>
          <Ring seconds={rest} total={Math.max(rest, 60)} caption={`of ${clock(60)}`} />
          <div className="split">
            <button type="button" className="secondary" onClick={() => setRest((value) => Math.max(0, value - 15))}>
              −15s
            </button>
            <button type="button" className="secondary" onClick={() => setRestPaused((value) => !value)}>
              {restPaused ? "Resume" : "Pause"}
            </button>
            <button type="button" className="secondary" onClick={() => setRest((value) => value + 15)}>
              +15s
            </button>
          </div>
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
              <Ring seconds={left} total={SWITCH_SIDES_SEC} caption="Switch sides" />
              <button
                type="button"
                className="secondary"
                onClick={() => {
                  const duration = move.durationSec ?? 0;
                  setPhase("second");
                  setLeft(duration);
                  setBudget(duration);
                  setRunning(duration > 0);
                }}
              >
                Skip switch
              </button>
            </>
          )}
          {move.kind === "timed" && phase !== "switch" && (
            <>
              <Ring
                seconds={running || left > 0 ? left : (move.durationSec ?? 0)}
                total={Math.max(budget, left, move.durationSec ?? 1)}
                caption={move.perSide ? (phase === "second" ? "Right side" : "Left side") : doseLine(move)}
              />
              {running && (
                <div className="split">
                  <button type="button" className="secondary" onClick={() => nudge(-15)}>
                    −15s
                  </button>
                  <button type="button" className="secondary" onClick={() => setRunning(false)}>
                    Pause
                  </button>
                  <button type="button" className="secondary" onClick={() => nudge(15)}>
                    +15s
                  </button>
                </div>
              )}
              {running ? (
                <button
                  type="button"
                  className="primary"
                  onClick={() => {
                    if (move.perSide && phase === "first") {
                      setPhase("switch");
                      setLeft(SWITCH_SIDES_SEC);
                      setBudget(SWITCH_SIDES_SEC);
                      setRunning(true);
                      return;
                    }
                    setRunning(false);
                    advance({ moveId: move.id, name: move.name, completed: true, sets: move.sets, reps: null, durationSec: move.durationSec, weightLb: move.weightLb, perSide: move.perSide });
                  }}
                >
                  {move.perSide && phase === "first" ? "Side done" : "Done"}
                </button>
              ) : phase === "first" && left === 0 && (move.durationSec ?? 0) > 0 ? (
                <button
                  type="button"
                  className="primary"
                  onClick={() => {
                    const duration = move.durationSec ?? 0;
                    setLeft(duration);
                    setBudget(duration);
                    setRunning(duration > 0);
                  }}
                >
                  Start timer
                </button>
              ) : (
                <>
                  {left > 0 && (
                    <div className="split">
                      <button type="button" className="secondary" onClick={() => nudge(-15)}>
                        −15s
                      </button>
                      <button type="button" className="secondary" onClick={() => setRunning(true)}>
                        Resume
                      </button>
                      <button type="button" className="secondary" onClick={() => nudge(15)}>
                        +15s
                      </button>
                    </div>
                  )}
                  <button
                    type="button"
                    className="primary"
                    onClick={() =>
                      advance({ moveId: move.id, name: move.name, completed: true, sets: move.sets, reps: null, durationSec: move.durationSec, weightLb: move.weightLb, perSide: move.perSide })
                    }
                  >
                    Done
                  </button>
                </>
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
