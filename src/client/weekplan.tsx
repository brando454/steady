import { useEffect, useState } from "react";
import { api } from "./api";

export type WeekGoal = {
  done: number;
  target: number;
  hit: boolean;
  weeks: { weekStart: string; done: number; target: number; hit: boolean }[];
};

export type Deload = {
  weekStart: string;
  active: boolean;
  every: number;
  banner: string | null;
  suggestion: { replaceWeek: string } | null;
};

export type MachineSetup = {
  exerciseId: string;
  seat: string | null;
  pad: string | null;
  handle: string | null;
  pin: string | null;
  note: string | null;
  line: string;
};

type BackExercise = { exerciseId: string; name: string; loggedSets: number };
type BackSession = {
  id: string;
  date: string;
  name: string;
  feel: string;
  exercises: BackExercise[];
  previous: null | { id: string; date: string; name: string; feel: string; exercises: BackExercise[] };
};
type BackTrend = { weeks: { weekStart: string; sessions: BackSession[] }[]; text: string };

function dots(done: number, target: number) {
  return Array.from({ length: target }, (_, index) => <i key={index} className={index < Math.min(done, target) ? "on" : ""} />);
}

export function WeekGoalRow({ goal, onOpen }: { goal: WeekGoal; onOpen: () => void }) {
  return (
    <div className="week-goal">
      <button type="button" className="week-goal-hit" onClick={onOpen}>
        <span>This week: {goal.done} of {goal.target}</span>
        <span className="week-dots" aria-hidden="true">{dots(goal.done, goal.target)}</span>
      </button>
      {goal.hit && <p className="quiet">That's the week.</p>}
    </div>
  );
}

export function EarlierWeeks({ goal, onClose }: { goal: WeekGoal; onClose: () => void }) {
  return (
    <div className="muscle-sheet" role="dialog" aria-label="Earlier weeks">
      <div className="muscle-card">
        <div className="split-head">
          <h2>Earlier weeks</h2>
          <button type="button" className="linkish" onClick={onClose}>Close</button>
        </div>
        {goal.weeks.map((week) => (
          <div key={week.weekStart} className="muscle-row">
            <span>{week.weekStart}</span>
            <span className="quiet">{week.done} of {week.target}</span>
          </div>
        ))}
      </div>
    </div>
  );
}

export function DeloadNote({
  deload,
  onChange,
}: {
  deload: Deload;
  onChange: () => void;
}) {
  if (!deload.active && !deload.suggestion) return null;
  return (
    <section className="card deload-note">
      {deload.banner && <p>{deload.banner}</p>}
      {deload.active && (
        <button type="button" className="linkish" onClick={() => void api("/api/deload/postpone", { method: "POST", body: "{}" }).then(onChange).catch(() => undefined)}>
          Postpone
        </button>
      )}
      {deload.suggestion && (
        <>
          <p>A few sessions felt like hurting. Start the lighter week this week?</p>
          <div className="catchup-actions">
            <button type="button" className="linkish" onClick={() => void api("/api/deload/pull", { method: "POST", body: "{}" }).then(onChange).catch(() => undefined)}>
              Start it
            </button>
            <button type="button" className="linkish" onClick={() => void api("/api/deload/dismiss", { method: "POST", body: "{}" }).then(onChange).catch(() => undefined)}>
              Not now
            </button>
          </div>
        </>
      )}
    </section>
  );
}

export function MachineButton({ line, onClick }: { line: string; onClick: () => void }) {
  return (
    <button type="button" className="machine-line" onClick={onClick}>
      {line || "Add machine settings"}
    </button>
  );
}

export function MachineSheet({
  exerciseId,
  name,
  current,
  onClose,
  onSaved,
}: {
  exerciseId: string;
  name: string;
  current: MachineSetup | null | undefined;
  onClose: () => void;
  onSaved: (next: MachineSetup | null) => void;
}) {
  const [seat, setSeat] = useState(current?.seat ?? "");
  const [pad, setPad] = useState(current?.pad ?? "");
  const [handle, setHandle] = useState(current?.handle ?? "");
  const [pin, setPin] = useState(current?.pin ?? "");
  const [note, setNote] = useState(current?.note ?? "");
  const [error, setError] = useState<string | null>(null);

  async function save() {
    setError(null);
    try {
      const saved = await api<{ settings: MachineSetup | null }>(`/api/exercises/${encodeURIComponent(exerciseId)}/settings`, {
        method: "PUT",
        body: JSON.stringify({ seat, pad, handle, pin, note }),
      });
      onSaved(saved.settings);
      onClose();
    } catch {
      setError("Couldn't save those settings");
    }
  }

  return (
    <div className="muscle-sheet" role="dialog" aria-label="Machine settings">
      <div className="muscle-card">
        <div className="split-head">
          <h2>{name}</h2>
          <button type="button" className="linkish" onClick={onClose}>Close</button>
        </div>
        <label className="field">Seat <input value={seat} onChange={(event) => setSeat(event.target.value)} inputMode="text" /></label>
        <label className="field">Pad <input value={pad} onChange={(event) => setPad(event.target.value)} /></label>
        <label className="field">Handle <input value={handle} onChange={(event) => setHandle(event.target.value)} /></label>
        <label className="field">Pin <input value={pin} onChange={(event) => setPin(event.target.value)} /></label>
        <label className="field">Note <input value={note} onChange={(event) => setNote(event.target.value)} /></label>
        {error && <p className="quiet">{error}</p>}
        <button type="button" className="primary" onClick={() => void save()}>Save</button>
      </div>
    </div>
  );
}

function feelClass(feel: string): string {
  if (feel === "hurting") return "feel-hurting";
  if (feel === "tight") return "feel-tight";
  return "feel-ok";
}

export function BackTrendPanel({ onClose }: { onClose: () => void }) {
  const [trend, setTrend] = useState<BackTrend | null>(null);
  const [picked, setPicked] = useState<BackSession | null>(null);
  useEffect(() => {
    let stop = false;
    api<BackTrend>("/api/back-trend")
      .then((data) => {
        if (!stop) setTrend(data);
      })
      .catch(() => undefined);
    return () => {
      stop = true;
    };
  }, []);

  async function share() {
    if (!trend) return;
    if (navigator.share) {
      try {
        await navigator.share({ text: trend.text });
        return;
      } catch {
        /* copy instead */
      }
    }
    await navigator.clipboard?.writeText(trend.text);
  }

  return (
    <div className="muscle-sheet" role="dialog" aria-label="Back feel">
      <div className="muscle-card">
        <div className="split-head">
          <h2>Back feel</h2>
          <button type="button" className="linkish" onClick={onClose}>Close</button>
        </div>
        <p className="quiet">Usual, tight, or hurting on each workout.</p>
        {(trend?.weeks ?? []).map((week) => (
          <div key={week.weekStart} className="back-strip">
            <span className="quiet">{week.weekStart.slice(5)}</span>
            <span className="back-dots">
              {week.sessions.length === 0 && <span className="quiet">—</span>}
              {week.sessions.map((session) => (
                <button key={session.id} type="button" className={feelClass(session.feel)} aria-label={`${session.date} ${session.feel}`} onClick={() => setPicked(session)} />
              ))}
            </span>
          </div>
        ))}
        {picked && (
          <div className="back-detail">
            <p><strong>{picked.date}</strong> {picked.name}</p>
            <ul className="lines">
              {picked.exercises.map((exercise) => (
                <li key={`${picked.id}-${exercise.exerciseId}-${exercise.name}`}>{exercise.name} · {exercise.loggedSets} logged</li>
              ))}
            </ul>
            {picked.previous && (
              <>
                <p className="quiet">Before that, {picked.previous.date} {picked.previous.name} ({picked.previous.feel})</p>
                <ul className="lines">
                  {picked.previous.exercises.map((exercise) => (
                    <li key={`${picked.previous?.id}-${exercise.exerciseId}`}>{exercise.name} · {exercise.loggedSets} logged</li>
                  ))}
                </ul>
              </>
            )}
          </div>
        )}
        <button type="button" className="linkish" onClick={() => void share()}>Share</button>
      </div>
    </div>
  );
}
