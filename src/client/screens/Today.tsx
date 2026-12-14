import { useEffect, useState } from "react";
import { api, messageOf } from "../api";
import { msUntilNextCivilMidnight } from "../../shared/dayRollover";
import { shouldCelebrate } from "../../shared/logic";
import { civilDate } from "../../shared/time";
import type { CoverageDTO, SessionDTO, TodayDTO } from "../../shared/types";
import { DayGlucoseChart } from "../DayGlucose";
import { WorkoutGlucoseView } from "../WorkoutGlucose";
import { Banner, useNav } from "../ui";
import { DeloadNote, EarlierWeeks, WeekGoalRow } from "../weekplan";

export function TodayScreen() {
  const { go } = useNav();
  const [today, setToday] = useState<TodayDTO | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [editingNote, setEditingNote] = useState(false);
  const [noteDraft, setNoteDraft] = useState("");
  const [coverage, setCoverage] = useState<CoverageDTO | null>(null);
  const [showWeeks, setShowWeeks] = useState(false);

  useEffect(() => {
    let stop = false;
    let timer = 0;
    const load = () => {
      const day = civilDate(new Date());
      setToday((current) => (current && current.date === day ? current : null));
      api<TodayDTO>("/api/today")
        .then((data) => {
          if (stop || data.date !== civilDate(new Date())) return;
          setToday(data);
          setError(null);
        })
        .catch((err) => {
          if (!stop) setError(messageOf(err));
        });
    };
    const loadCoverage = () => {
      api<CoverageDTO>("/api/coverage")
        .then((data) => {
          if (!stop) setCoverage(data);
        })
        .catch(() => undefined);
    };
    const arm = () => {
      timer = window.setTimeout(() => {
        load();
        loadCoverage();
        arm();
      }, msUntilNextCivilMidnight(new Date()));
    };
    const onVisible = () => {
      if (document.visibilityState === "visible") {
        load();
        loadCoverage();
      }
    };
    document.addEventListener("visibilitychange", onVisible);
    window.addEventListener("pageshow", onVisible);
    arm();
    load();
    loadCoverage();
    return () => {
      stop = true;
      window.clearTimeout(timer);
      document.removeEventListener("visibilitychange", onVisible);
      window.removeEventListener("pageshow", onVisible);
    };
  }, []);

  useEffect(() => {
    if (!today?.suggestion?.glucose?.inProgress) return;
    let stop = false;
    const load = () => {
      api<TodayDTO>("/api/today")
        .then((data) => {
          if (!stop) setToday(data);
        })
        .catch(() => undefined);
    };
    const id = window.setInterval(load, 60_000);
    const onVisible = () => {
      if (document.visibilityState === "visible") load();
    };
    document.addEventListener("visibilitychange", onVisible);
    return () => {
      stop = true;
      window.clearInterval(id);
      document.removeEventListener("visibilitychange", onVisible);
    };
  }, [today?.suggestion?.sessionId, today?.suggestion?.glucose?.inProgress]);

  async function respondCatchup(id: string, action: "accept" | "dismiss") {
    setError(null);
    try {
      await api(`/api/catchups/${id}/${action}`, { method: "POST", body: "{}" });
      setCoverage(await api<CoverageDTO>("/api/coverage"));
    } catch (err) {
      setError(messageOf(err));
    }
  }

  async function reloadToday() {
    const data = await api<TodayDTO>("/api/today");
    setToday(data);
    setCoverage(await api<CoverageDTO>("/api/coverage").catch(() => null));
  }

  async function start(dayId: string, place: "gym" | "home") {
    setBusy(true);
    setError(null);
    try {
      const session = await api<SessionDTO>("/api/sessions", {
        method: "POST",
        body: JSON.stringify({ dayId, place }),
      });
      go(`/workout/session/${session.id}`);
    } catch (err) {
      setError(messageOf(err));
      setBusy(false);
    }
  }

  if (!today) {
    return (
      <>
        <Banner text={error} />
        {!error && <p className="quiet">Loading today…</p>}
      </>
    );
  }

  const suggestion = today.suggestion;
  const startLabel = suggestion?.status === "in_progress" ? "Resume workout" : "Start workout";

  return (
    <>
      <div className="top">
        <span>{today.dateLabel}</span>
        <button type="button" className="linkish" onClick={() => go("/settings")}>
          Settings
        </button>
      </div>
      <h1>{today.greeting}</h1>
      {today.weekGoal && <WeekGoalRow goal={today.weekGoal} onOpen={() => setShowWeeks(true)} />}
      {showWeeks && today.weekGoal && <EarlierWeeks goal={today.weekGoal} onClose={() => setShowWeeks(false)} />}
      <Banner text={error} />
      {today.deload && <DeloadNote deload={today.deload} onChange={() => void reloadToday()} />}
      {today.glucoseDay && <DayGlucoseChart day={today.glucoseDay} />}

      {suggestion?.completedToday ? (
        <CompletedToday suggestion={suggestion} onView={() => suggestion.sessionId && go(`/workout/session/${suggestion.sessionId}`)} />
      ) : suggestion ? (
        <section className="card">
          <p className="kicker">Next workout</p>
          <h2>{suggestion.name}</h2>
          {suggestion.rampNote && <p className="quiet">{suggestion.rampNote}</p>}
          <ul className="lines">
            {suggestion.lines.slice(0, 3).map((line) => {
              const [name, result] = line.split(" · ");
              return (
                <li key={line}>
                  <strong>{name}</strong>
                  {result && <div className="quiet">{result}</div>}
                </li>
              );
            })}
          </ul>
          {suggestion.lines.length > 3 && <p className="quiet">+{suggestion.lines.length - 3} more. {suggestion.summary}</p>}
          <button type="button" className="primary" disabled={busy} onClick={() => start(suggestion.dayId, suggestion.place === "home" ? "home" : "gym")}>
            {startLabel}
          </button>
          {(coverage?.catchups ?? [])
            .filter((offer) => offer.dayId === suggestion.dayId)
            .map((offer) => (
              <div key={offer.id} className="catchup">
                <p>
                  Add {offer.sets} {offer.sets === 1 ? "set" : "sets"} of {offer.exerciseName} for {offer.label.toLowerCase()}. About ten minutes at most.
                </p>
                <div className="catchup-actions">
                  <button type="button" className="linkish" onClick={() => void respondCatchup(offer.id, "accept")}>
                    Add
                  </button>
                  <button type="button" className="linkish" onClick={() => void respondCatchup(offer.id, "dismiss")}>
                    Not now
                  </button>
                </div>
              </div>
            ))}
        </section>
      ) : (
        <section className="card">
          <h2>This week's workouts are done.</h2>
          <button type="button" className="secondary" onClick={() => go("/workout")}>
            This week
          </button>
        </section>
      )}

      <button type="button" className="card meal-open" onClick={() => go("/move")}>
        <p className="kicker">Move today</p>
        <p>{today.move.line}</p>
        <p className="quiet">{today.move.weekLine}</p>
      </button>
      <button type="button" className="linkish" onClick={() => { setNoteDraft(today.dayNote ?? ""); setEditingNote((open) => !open); }}>
        {today.dayNote || "Add a note"}
      </button>
      {editingNote && (
        <form
          onSubmit={(event) => {
            event.preventDefault();
            void api("/api/today/note", { method: "PUT", body: JSON.stringify({ note: noteDraft }) }).then(() => {
              setToday((current) => (current ? { ...current, dayNote: noteDraft.trim() || null } : current));
              setEditingNote(false);
            });
          }}
        >
          <label className="field">
            <span>Today</span>
            <input value={noteDraft} onChange={(event) => setNoteDraft(event.target.value)} />
          </label>
          <button type="submit" className="secondary">Save note</button>
        </form>
      )}
    </>
  );
}

/** Sessions whose burst already started in this document, so a second effect pass cannot cancel it. */
const dayDoneStarted = new Set<string>();

function CompletedToday({
  suggestion,
  onView,
}: {
  suggestion: NonNullable<TodayDTO["suggestion"]>;
  onView: () => void;
}) {
  const seenKey = suggestion.sessionId ? `steady-day-done:${suggestion.sessionId}` : "";
  const [celebrate, setCelebrate] = useState(false);

  useEffect(() => {
    if (!seenKey || dayDoneStarted.has(seenKey)) return;
    dayDoneStarted.add(seenKey);
    let seen = false;
    try {
      seen = localStorage.getItem(seenKey) === "1";
    } catch {
      seen = true;
    }
    const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    if (!seen) {
      try {
        localStorage.setItem(seenKey, "1");
      } catch {
        /* private mode can refuse storage; the burst still plays this once */
      }
    }
    setCelebrate(shouldCelebrate(seen, reduce));
  }, [seenKey]);

  return (
    <section className={celebrate ? "card celebrate" : "card"}>
      <div className="done-head">
        <span className="day-check" aria-hidden="true">
          <i className="spark s1" />
          <i className="spark s2" />
          <i className="spark s3" />
          <i className="spark s4" />
          <i className="spark s5" />
          <i className="spark s6" />
          <svg viewBox="0 0 24 24">
            <path d="M5 12.5 9.2 17 19 7" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        </span>
        <div>
          <p className="kicker">Day done</p>
          <h2>{suggestion.name}</h2>
        </div>
      </div>
      {suggestion.resultLine && <p className="quiet">{suggestion.resultLine}</p>}
      {suggestion.glucose && <WorkoutGlucoseView summary={suggestion.glucose} />}
      {suggestion.summary && <p className="quiet">{suggestion.summary}</p>}
      {suggestion.sessionId && (
        <button type="button" className="secondary" onClick={onView}>
          View workout
        </button>
      )}
    </section>
  );
}
