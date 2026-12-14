import { useEffect, useRef, useState, type MutableRefObject } from "react";
import { createPortal } from "react-dom";
import { api, messageOf } from "../api";
import type { CoverageDTO, GlucoseDTO, SessionDTO, SessionExerciseDTO, SetDTO } from "../../shared/types";
import { commitFocusedSetDraft } from "../../shared/logic";
import { exerciseBlocks, restSecondsForRound } from "../../shared/superset";
import { laterOpenExercise, nextOpenSet, setIsOpen } from "../../shared/live";
import { alignToTopOfMain, beginMainScrollHold, reassertMainScroll, rememberMainScroll, restoreArmed, revealCurrentSet, shouldRevealCurrentSet, useRestoreMainScroll } from "../scroll";
import { WorkoutGlucoseView } from "../WorkoutGlucose";
import { BackTrendPanel, MachineButton, MachineSheet, type MachineSetup } from "../weekplan";
import { Back, Banner, Confirm, TrendArrow, useNav, useNow } from "../ui";

type Draft = { weight: string; reps: string; minutes: string; note: string };
type Rest = { ends: number };

function elapsedLabel(started: string, endMs: number): string {
  const seconds = Math.max(0, Math.floor((endMs - new Date(started).getTime()) / 1000));
  const hours = Math.floor(seconds / 3600);
  const minutes = Math.floor((seconds % 3600) / 60);
  const secs = seconds % 60;
  if (hours > 0) return `${hours}:${String(minutes).padStart(2, "0")}:${String(secs).padStart(2, "0")}`;
  return `${minutes}:${String(secs).padStart(2, "0")}`;
}

function clock(total: number): string {
  const minutes = Math.floor(total / 60);
  const seconds = total % 60;
  return `${minutes}:${String(seconds).padStart(2, "0")}`;
}

function fromSet(set: SetDTO, exercise: SessionExerciseDTO): Draft {
  const minutes =
    set.durationSec != null ? String(Math.round(set.durationSec / 60)) : exercise.cardioMin != null ? String(exercise.cardioMin) : "";
  const weight =
    set.weightLb != null
      ? String(set.weightLb)
      : !exercise.isCardio && exercise.lastWeightLb != null
        ? String(exercise.lastWeightLb)
        : "";
  return {
    weight,
    reps: set.reps == null ? "" : String(set.reps),
    minutes,
    note: set.note ?? "",
  };
}

function sanitizeDecimal(raw: string): string {
  let value = raw.replace(/[^\d.]/g, "");
  const dot = value.indexOf(".");
  if (dot >= 0) value = value.slice(0, dot + 1) + value.slice(dot + 1).replace(/\./g, "");
  return value;
}

function commitDecimal(raw: string): string {
  const cleaned = sanitizeDecimal(raw);
  if (cleaned === "" || cleaned === ".") return "";
  const number = Number(cleaned);
  if (!Number.isFinite(number) || number < 0) return "";
  return String(Math.round(number * 10) / 10);
}

function sanitizeInt(raw: string): string {
  return raw.replace(/\D/g, "");
}

function commitInt(raw: string): string {
  const digits = sanitizeInt(raw);
  if (digits === "") return "";
  return String(Number(digits));
}

function firstUnlogged(session: SessionDTO): string | null {
  for (const exercise of session.exercises) {
    const set = exercise.sets.find((item) => setIsOpen(exercise, item));
    if (set) return set.id;
  }
  return null;
}

function findSet(session: SessionDTO, id: string | null): { exercise: SessionExerciseDTO; set: SetDTO } | null {
  if (!id) return null;
  for (const exercise of session.exercises) {
    const set = exercise.sets.find((item) => item.id === id);
    if (set) return { exercise, set };
  }
  return null;
}

function stepNumber(current: string, delta: number, emptyPlus: number): string {
  if (current.trim() === "") return delta > 0 ? String(emptyPlus) : "0";
  const next = Number(current) + delta;
  if (!Number.isFinite(next) || next < 0) return "0";
  return String(Math.round(next * 10) / 10);
}

function weightValue(exercise: SessionExerciseDTO, set: SetDTO, draft: Draft | undefined): string {
  if (exercise.isCardio) {
    if (set.loggedAt) return set.durationSec == null ? "—" : String(Math.round(set.durationSec / 60));
    return draft?.minutes || "—";
  }
  if (set.loggedAt) return set.weightLb == null ? "—" : String(set.weightLb);
  return !draft || draft.weight === "" ? "—" : draft.weight;
}

function repsValue(exercise: SessionExerciseDTO, set: SetDTO, draft: Draft | undefined): string {
  const reps = set.loggedAt ? (set.reps == null ? "" : String(set.reps)) : draft?.reps ?? "";
  if (reps === "") return exercise.measure === "meters" ? "— m" : "x—";
  if (exercise.measure === "meters") return `${reps} m`;
  return exercise.perSide ? `x${reps} /side` : `x${reps}`;
}

export function SessionScreen({ sessionId }: { sessionId: string }) {
  const { go } = useNav();
  const now = useNow(1000);
  const [session, setSession] = useState<SessionDTO | null>(null);
  const [drafts, setDrafts] = useState<Record<string, Draft>>({});
  const [currentId, setCurrentId] = useState<string | null>(null);
  const [workingId, setWorkingId] = useState<string | null>(null);
  const [glucose, setGlucose] = useState<GlucoseDTO | null>(null);
  const [flash, setFlash] = useState<string[]>([]);
  const [rest, setRest] = useState<Rest | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [logPressed, setLogPressed] = useState(false);
  const logging = useRef(false);
  const [ask, setAsk] = useState<null | "finish" | "discard">(null);
  const [muscles, setMuscles] = useState<CoverageDTO | null>(null);
  const [showMuscles, setShowMuscles] = useState(false);
  const [showBack, setShowBack] = useState(false);
  const [settingsFor, setSettingsFor] = useState<SessionExerciseDTO | null>(null);
  const patchTimer = useRef<number | null>(null);
  const revealedSession = useRef<string | null>(null);
  const buzzed = useRef(false);
  const glucoseCard = useRef<HTMLElement | null>(null);
  const [glucosePinned, setGlucosePinned] = useState(false);
  const [glucoseReady, setGlucoseReady] = useState(false);
  const sessionKey = `/workout/session/${sessionId}`;

  useEffect(() => {
    let stop = false;
    api<SessionDTO>(`/api/sessions/${sessionId}`)
      .then((data) => {
        if (stop) return;
        setSession(data);
        const next: Record<string, Draft> = {};
        for (const exercise of data.exercises) {
          for (const set of exercise.sets) {
            if (!set.loggedAt) next[set.id] = fromSet(set, exercise);
          }
        }
        setDrafts(next);
        const first = firstUnlogged(data);
        setCurrentId(first);
        setWorkingId(findSet(data, first)?.exercise.id ?? null);
      })
      .catch((err) => {
        if (!stop) setError(messageOf(err));
      });
    return () => {
      stop = true;
    };
  }, [sessionId]);

  const loggedSets = session?.exercises.reduce((sum, exercise) => sum + exercise.sets.filter((set) => set.loggedAt).length, 0) ?? 0;
  useEffect(() => {
    if (!showMuscles) return;
    let stop = false;
    api<CoverageDTO>(`/api/coverage?sessionId=${encodeURIComponent(sessionId)}`)
      .then((data) => {
        if (!stop) setMuscles(data);
      })
      .catch(() => undefined);
    return () => {
      stop = true;
    };
  }, [showMuscles, sessionId, loggedSets]);

  useEffect(() => {
    document.body.classList.toggle("logging", Boolean(session && !session.completedAt));
    return () => document.body.classList.remove("logging");
  }, [session]);

  useEffect(() => {
    if (!session) return;
    if (session.completedAt) {
      setGlucoseReady(true);
      return;
    }
    let stop = false;
    const load = (first = false) => {
      api<GlucoseDTO>("/api/glucose")
        .then((data) => {
          if (!stop) setGlucose(data);
        })
        .catch(() => undefined)
        .finally(() => {
          if (!stop && first) setGlucoseReady(true);
        });
    };
    load(true);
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
  }, [session?.id, session?.completedAt]);

  useEffect(() => {
    if (!session?.completedAt || !session.glucose?.inProgress) return;
    let stop = false;
    const load = () => {
      api<SessionDTO>(`/api/sessions/${session.id}`)
        .then((data) => {
          if (!stop) setSession(data);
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
  }, [session?.id, session?.completedAt, session?.glucose?.inProgress]);

  useEffect(() => {
    if (!currentId) return;
    const alreadyShown = revealedSession.current === sessionKey;
    if (!alreadyShown) revealedSession.current = sessionKey;
    if (shouldRevealCurrentSet(alreadyShown, restoreArmed(sessionKey))) revealCurrentSet(currentId);
  }, [currentId, sessionKey]);

  useRestoreMainScroll(sessionKey, Boolean(session) && glucoseReady);

  useEffect(() => {
    const main = document.querySelector(".main");
    if (!(main instanceof HTMLElement)) return;
    let top = main.scrollTop;
    let setId: string | null = null;
    const place = () => {
      if (!setId) return;
      const node = document.querySelector(`[data-set="${CSS.escape(setId)}"]`);
      if (!(node instanceof HTMLElement)) return;
      const viewport = window.visualViewport;
      const bottom = viewport ? viewport.offsetTop + viewport.height : window.innerHeight;
      main.scrollTop = top;
      const box = node.getBoundingClientRect();
      if (box.bottom > bottom - 16) main.scrollTop += box.bottom - (bottom - 16);
      else if (box.top < 8) main.scrollTop -= 8 - box.top;
    };
    const onFocusIn = (event: FocusEvent) => {
      const input = event.target;
      if (!(input instanceof HTMLInputElement) || !input.dataset.setId) return;
      setId = input.dataset.setId;
      top = main.scrollTop;
    };
    const onFocusOut = () => {
      const saved = top;
      window.setTimeout(() => {
        if (document.activeElement instanceof HTMLInputElement && document.activeElement.dataset.setId) return;
        if (Math.abs(main.scrollTop - saved) > 24) main.scrollTop = saved;
      }, 40);
    };
    const onViewport = () => window.requestAnimationFrame(place);
    main.addEventListener("focusin", onFocusIn);
    main.addEventListener("focusout", onFocusOut);
    window.visualViewport?.addEventListener("resize", onViewport);
    return () => {
      main.removeEventListener("focusin", onFocusIn);
      main.removeEventListener("focusout", onFocusOut);
      window.visualViewport?.removeEventListener("resize", onViewport);
    };
  }, [sessionKey]);

  useEffect(() => {
    return () => {
      if (patchTimer.current) window.clearTimeout(patchTimer.current);
    };
  }, []);

  function remember(next: SessionDTO, prefer?: string | null) {
    setSession(next);
    setDrafts((prev) => {
      const merged: Record<string, Draft> = {};
      for (const exercise of next.exercises) {
        for (const set of exercise.sets) {
          if (set.loggedAt) continue;
          merged[set.id] = prev[set.id] ?? fromSet(set, exercise);
        }
      }
      return merged;
    });
    const preferred = prefer ? findSet(next, prefer) : null;
    if (preferred && setIsOpen(preferred.exercise, preferred.set)) {
      setWorkingId(preferred.exercise.id);
      setCurrentId(preferred.set.id);
      return;
    }
    if (typeof prefer === "string" && prefer.startsWith("stay:")) {
      const exerciseId = prefer.slice(5);
      setWorkingId(exerciseId);
      const exercise = next.exercises.find((item) => item.id === exerciseId);
      setCurrentId(exercise ? nextOpenSet(exercise)?.id ?? null : null);
      return;
    }
    const found = findSet(next, currentId);
    if (found && setIsOpen(found.exercise, found.set)) {
      setWorkingId(found.exercise.id);
      setCurrentId(currentId);
      return;
    }
    const first = firstUnlogged(next);
    setWorkingId(findSet(next, first)?.exercise.id ?? null);
    setCurrentId(first);
  }

  function changeDraft(exercise: SessionExerciseDTO, setId: string, next: Draft) {
    setDrafts((prev) => ({ ...prev, [setId]: next }));
    if (session?.completedAt) return;
    if (patchTimer.current) window.clearTimeout(patchTimer.current);
    patchTimer.current = window.setTimeout(() => {
      const body = exercise.isCardio
        ? { minutes: next.minutes === "" ? null : Number(next.minutes), note: next.note }
        : {
            weightLb: next.weight === "" ? null : Number(next.weight),
            reps: next.reps === "" ? null : Number(next.reps),
          };
      api(`/api/sets/${setId}`, { method: "PATCH", body: JSON.stringify(body) }).catch(() => undefined);
    }, 450);
  }

  async function logCurrent() {
    if (logging.current || !session || !current) return;
    const active = document.activeElement;
    const focused =
      active instanceof HTMLInputElement
        ? {
            setId: active.dataset.setId || current.set.id,
            label: active.getAttribute("aria-label") ?? "",
            value: active.value,
          }
        : null;
    const members = current.exercise.supersetGroup
      ? session.exercises
          .filter((exercise) => exercise.supersetGroup === current.exercise.supersetGroup)
          .sort((a, b) => (a.supersetOrder ?? 0) - (b.supersetOrder ?? 0) || a.sortOrder - b.sortOrder)
      : [current.exercise];
    const pending = members.flatMap((exercise) => {
      const set = exercise.sets.find((item) => item.setIndex === current.set.setIndex && setIsOpen(exercise, item));
      if (!set) return [];
      const base = drafts[set.id];
      if (!base) return [];
      const draft = focused && focused.setId === set.id ? commitFocusedSetDraft(base, focused) : base;
      return [{ exercise, set, draft }];
    });
    if (!pending.length) return;
    const ready = pending.every(({ exercise, draft }) =>
      exercise.isCardio
        ? Number(draft.minutes) > 0
        : draft.weight !== "" && Number.isFinite(Number(draft.weight)) && Number(draft.reps) > 0,
    );
    if (!ready) {
      setError(current.exercise.isCardio ? "Enter the minutes" : "Enter the weight and reps");
      return;
    }
    logging.current = true;
    beginMainScrollHold();
    if (active instanceof HTMLElement) active.blur();
    setDrafts((prev) => {
      const next = { ...prev };
      for (const item of pending) next[item.set.id] = item.draft;
      return next;
    });
    setBusy(true);
    setError(null);
    if (patchTimer.current) window.clearTimeout(patchTimer.current);
    const before = new Set(session.exercises.flatMap((exercise) => exercise.sets.filter((set) => set.isPr).map((set) => set.id)));
    const superset = Boolean(current.exercise.supersetGroup);
    const path = superset ? `/api/sessions/${session.id}/rounds` : `/api/sets/${pending[0].set.id}/log`;
    const body = superset
      ? {
          sets: pending.map(({ set, draft }) => ({
            id: set.id,
            weightLb: Number(draft.weight),
            reps: Number(draft.reps),
          })),
        }
      : current.exercise.isCardio
        ? { minutes: Number(pending[0].draft.minutes), note: pending[0].draft.note }
        : { weightLb: Number(pending[0].draft.weight), reps: Number(pending[0].draft.reps) };
    try {
      const next = await api<SessionDTO>(path, { method: "POST", body: JSON.stringify(body) });
      const fresh = next.exercises
        .flatMap((exercise) => exercise.sets)
        .filter((set) => set.isPr && !before.has(set.id))
        .map((set) => set.id);
      if (fresh.length) {
        setFlash((items) => [...items, ...fresh]);
        window.setTimeout(() => {
          setFlash((items) => items.filter((id) => !fresh.includes(id)));
        }, 4000);
      }
      if (!current.exercise.isCardio) {
        const seconds = restSecondsForRound(pending.map((item) => Number(item.draft.reps)));
        buzzed.current = false;
        setRest({ ends: Date.now() + seconds * 1000 });
      }
      remember(next, `stay:${current.exercise.id}`);
      navigator.vibrate?.(12);
      reassertMainScroll();
    } catch (err) {
      setError(messageOf(err));
    } finally {
      logging.current = false;
      setBusy(false);
      setLogPressed(false);
      reassertMainScroll();
    }
  }

  async function mutate(path: string, method: string, prefer?: string | null, body?: unknown) {
    beginMainScrollHold();
    setBusy(true);
    setError(null);
    try {
      const next = await api<SessionDTO>(path, { method, body: body == null ? undefined : JSON.stringify(body) });
      remember(next, prefer);
      reassertMainScroll();
    } catch (err) {
      setError(messageOf(err));
    } finally {
      setBusy(false);
      reassertMainScroll();
    }
  }

  function skipSetRow(setId: string) {
    void mutate(`/api/sets/${setId}/skip`, "POST");
  }

  function unskipSetRow(setId: string) {
    void mutate(`/api/sets/${setId}/unskip`, "POST");
  }

  function skipExerciseRow(exerciseId: string, scope: "movement" | "pair") {
    if (!session) return;
    void mutate(`/api/session-exercises/${exerciseId}/skip`, "POST", null, { sessionId: session.id, scope });
  }

  function unskipExerciseRow(exerciseId: string, scope: "movement" | "pair") {
    if (!session) return;
    void mutate(`/api/session-exercises/${exerciseId}/unskip`, "POST", null, { sessionId: session.id, scope });
  }

  async function finish() {
    if (!session) return;
    setBusy(true);
    setError(null);
    try {
      await api(`/api/sessions/${session.id}/finish`, { method: "POST" });
      go("/workout");
    } catch (err) {
      setError(messageOf(err));
      setAsk(null);
      setBusy(false);
    }
  }

  async function discard() {
    if (!session) return;
    setBusy(true);
    try {
      await api(`/api/sessions/${session.id}`, { method: "DELETE" });
      go("/workout");
    } catch (err) {
      setError(messageOf(err));
      setAsk(null);
      setBusy(false);
    }
  }

  const current = session ? findSet(session, currentId) : null;
  const draft = current ? drafts[current.set.id] : undefined;
  const finished = Boolean(session?.completedAt);
  const cardioLeft = session?.exercises.some((exercise) => exercise.isCardio && exercise.sets.every((set) => !set.loggedAt));
  const reading = glucose && glucose.mgdl != null && (glucose.available || glucose.reason === "stale") ? glucose : null;
  const showGlucose = Boolean(reading && session);
  const low = Boolean(glucose?.available && glucose.mgdl != null && glucose.mgdl < 120 && cardioLeft);
  const mgdl = reading?.mgdl;
  const glucoseTone = mgdl == null ? "" : mgdl < 120 ? " low" : mgdl > 180 ? " high" : "";
  const snack = "Under 120 with cardio ahead, grab a quick snack";

  useEffect(() => {
    const card = glucoseCard.current;
    if (!showGlucose || !card) return;
    const root = document.querySelector(".main");
    const scroller = root instanceof HTMLElement ? root : null;
    let stop = false;
    const pinIfClear = () => {
      if (stop) return;
      const edge = scroller ? scroller.getBoundingClientRect().top : 0;
      setGlucosePinned(card.getBoundingClientRect().bottom <= edge + 4);
    };
    const observer = new IntersectionObserver(pinIfClear, {
      root: scroller,
      rootMargin: "-4px 0px 0px 0px",
      threshold: [0, 0.25, 0.5, 0.75, 1],
    });
    observer.observe(card);
    pinIfClear();
    scroller?.addEventListener("scroll", pinIfClear, { passive: true });
    window.addEventListener("resize", pinIfClear);
    return () => {
      stop = true;
      observer.disconnect();
      scroller?.removeEventListener("scroll", pinIfClear);
      window.removeEventListener("resize", pinIfClear);
    };
  }, [showGlucose, session?.id]);

  if (!session) {
    return (
      <>
        <Back to="/workout" label="This week" />
        <Banner text={error} />
        {!error && <p className="quiet">Loading workout…</p>}
      </>
    );
  }

  const endMs = session.completedAt ? new Date(session.completedAt).getTime() : now;

  return (
    <>
      <div className="session-tools">
        <Back to={session.dayId ? `/workout/day/${session.dayId}` : "/workout"} label="Back" />
        {!finished && (
          <button type="button" className="linkish" onClick={() => setAsk("finish")}>
            Finish
          </button>
        )}
      </div>
      {!finished && (
        <div className="mode-toggle" role="group" aria-label="Gym or home">
          <button
            type="button"
            className={session.place === "home" ? "" : "on"}
            onClick={() => {
              void api<SessionDTO>(`/api/sessions/${session.id}/place`, { method: "POST", body: JSON.stringify({ place: "gym" }) }).then(remember).catch((err) => setError(messageOf(err)));
            }}
          >
            Gym
          </button>
          <button
            type="button"
            className={session.place === "home" ? "on" : ""}
            onClick={() => {
              void api<SessionDTO>(`/api/sessions/${session.id}/place`, { method: "POST", body: JSON.stringify({ place: "home" }) }).then(remember).catch((err) => setError(messageOf(err)));
            }}
          >
            Home
          </button>
        </div>
      )}
      {!finished && (
        <div className="mode-toggle" role="group" aria-label="How your back feels">
          {(["ok", "tight", "hurting"] as const).map((feel) => (
            <button
              key={feel}
              type="button"
              className={(session.backFeel ?? (session.backHurting ? "hurting" : "ok")) === feel ? "on" : ""}
              onClick={() => {
                void api<SessionDTO>(`/api/sessions/${session.id}/back`, { method: "POST", body: JSON.stringify({ feel }) })
                  .then((next) => remember(next, workingId ? `stay:${workingId}` : null))
                  .catch((err) => setError(messageOf(err)));
              }}
            >
              {feel === "ok" ? "Usual" : feel === "tight" ? "Tight" : "Hurting"}
            </button>
          ))}
        </div>
      )}
      {!finished && (session.backFeel === "tight" || session.backFeel === "hurting" || session.backHurting) && (
        <p className="quiet feel-note">
          {session.backFeel === "tight" && !session.backHurting
            ? "One less set on the heavier lifts, and the gentler swap where it matters. No extra weight today."
            : "The gentler version of this session. No extra weight today."}
        </p>
      )}
      {!finished && (
        <button type="button" className="linkish muscle-open" onClick={() => setShowMuscles(true)}>
          Muscles
        </button>
      )}
      <div className="session-title">
        <div>
          <p className="quiet">{finished ? "Finished" : "In progress"}</p>
          <h1>{session.name}</h1>
        </div>
        <div className="timer-chip">
          <i />
          {elapsedLabel(session.startedAt, endMs)}
        </div>
      </div>
      {session.rampNote && <p className="ramp">{session.rampNote}</p>}
      <Banner text={error} />
      {settingsFor && (
        <MachineSheet
          exerciseId={settingsFor.exerciseId}
          name={settingsFor.name}
          current={settingsFor.machine}
          onClose={() => setSettingsFor(null)}
          onSaved={(next: MachineSetup | null) => {
            const exerciseId = settingsFor.exerciseId;
            setSession((current) =>
              current
                ? {
                    ...current,
                    exercises: current.exercises.map((exercise) => (exercise.exerciseId === exerciseId ? { ...exercise, machine: next } : exercise)),
                  }
                : current,
            );
          }}
        />
      )}
      {showBack && <BackTrendPanel onClose={() => setShowBack(false)} />}
      {showMuscles && (
        <div className="muscle-sheet" role="dialog" aria-label="This week's muscles">
          <div className="muscle-card">
            <div className="split-head">
              <h2>This week</h2>
              <button type="button" className="linkish" onClick={() => setShowMuscles(false)}>
                Close
              </button>
            </div>
            <button type="button" className="linkish" onClick={() => { setShowMuscles(false); setShowBack(true); }}>
              Back feel
            </button>
            <p className="quiet">Sets so far, including this workout.</p>
            {(muscles?.groups ?? []).map((group) => (
              <div key={group.muscle} className="muscle-row">
                <div>
                  <strong>{group.label}</strong>
                  {group.sessionSets ? <div className="quiet">{group.sessionSets} in this workout</div> : null}
                </div>
                <span className="quiet">
                  {group.sets} of {group.minSets}
                </span>
              </div>
            ))}
          </div>
        </div>
      )}

      {finished && session.glucose && (
        <section className="card">
          <WorkoutGlucoseView summary={session.glucose} />
        </section>
      )}

      {reading && !finished && (
        <section className={`card glucose-card${glucoseTone}`} id="glucose" ref={glucoseCard}>
          <div className="split-head">
            <p className="quiet">Glucose from Nightscout</p>
            <p className="quiet">{reading.minutesAgo === 0 ? "just now" : `${reading.minutesAgo} min ago`}</p>
          </div>
          <p className="glucose-num">
            <strong>{reading.mgdl}</strong>
            <span className="unit">mg/dL</span>
            <TrendArrow arrow={reading.arrow} />
          </p>
          <p className="quiet">{reading.label}</p>
          {!reading.available && reading.reason === "stale" && <p className="quiet">Older than 15 minutes.</p>}
          {low && <p className="snack">{snack}</p>}
        </section>
      )}
      {reading && !finished && createPortal(
        <div className={`glucose-pin${glucosePinned ? " on" : ""}`} aria-hidden={glucosePinned ? undefined : true}>
          <div className="glucose-pin-row">
            <button
              type="button"
              className={`glucose-pill${glucoseTone}`}
              tabIndex={glucosePinned ? 0 : -1}
              onClick={() => {
                const card = document.getElementById("glucose");
                if (card) alignToTopOfMain(card);
              }}
            >
              <strong>{reading.mgdl}</strong>
              <TrendArrow arrow={reading.arrow} />
              <span className="ago">{reading.minutesAgo === 0 ? "now" : `${reading.minutesAgo}m`}</span>
            </button>
            <div className="glucose-pin-name">{session.name}</div>
            <div className="timer-chip slim">
              <i />
              {elapsedLabel(session.startedAt, endMs)}
            </div>
          </div>
        </div>,
        document.body,
      )}

      {exerciseBlocks(session.exercises).map((block) => {
        if (block.kind === "superset") {
          const members = block.exercises;
          if (members.every((exercise) => exercise.skipped)) {
            return (
              <section className="card skipped-card" key={block.group} data-scroll-anchor={members[0]?.id}>
                <div className="skipped-row">
                  <div>
                    <div className="ex-name struck">{block.title}</div>
                    <p className="quiet">Skipped</p>
                  </div>
                  {!finished && (
                    <button type="button" className="quiet-hit" onClick={() => unskipExerciseRow(members[0].id, "pair")}>
                      Undo
                    </button>
                  )}
                </div>
              </section>
            );
          }
          const indexes = [...new Set(members.flatMap((exercise) => exercise.sets.map((set) => set.setIndex)))].sort((a, b) => a - b);
          return (
            <section className={members.some((item) => item.id === workingId || item.sets.some((set) => set.id === currentId && !set.loggedAt)) ? "card superset-card working" : "card superset-card"} key={block.group} data-scroll-anchor={members[0]?.id}>
              <div className="ex-head">
                <h2 className="ex-name ss-title">{block.title}</h2>
                {!finished && (
                  <button type="button" className="quiet-hit" onClick={() => skipExerciseRow(members[0].id, "pair")}>
                    Skip pair
                  </button>
                )}
              </div>
              <div className="ss-identities">
                {members.map((exercise) => (
                  <div key={exercise.id} className="ss-identity" data-scroll-anchor={exercise.id}>
                    <div className="ex-head">
                      <div>
                        <button
                          type="button"
                          className="ex-name"
                          onClick={() => {
                            rememberMainScroll(sessionKey, exercise.id);
                            go(`/exercise/${exercise.exerciseId}?from=${encodeURIComponent(`/workout/session/${session.id}`)}`);
                          }}
                        >
                          {exercise.name}
                        </button>
                        <p className="quiet ss-meta">Last time: {exercise.lastTime}. PR {exercise.prLine}</p>
                        <MachineButton line={exercise.machine?.line ?? ""} onClick={() => setSettingsFor(exercise)} />
                      </div>
                      {!finished && !exercise.skipped && (
                        <div className="ex-actions">
                          <button type="button" className="quiet-hit" onClick={() => skipExerciseRow(exercise.id, "movement")}>
                            Skip
                          </button>
                          <button
                            type="button"
                            className="pill"
                            onClick={() => {
                              rememberMainScroll(sessionKey, exercise.id);
                              go(`/workout/session/${session.id}/swap/${exercise.id}`);
                            }}
                          >
                            Swap
                          </button>
                        </div>
                      )}
                      {!finished && exercise.skipped && (
                        <button type="button" className="quiet-hit" onClick={() => unskipExerciseRow(exercise.id, "movement")}>
                          Undo
                        </button>
                      )}
                    </div>
                  </div>
                ))}
              </div>
              {indexes.map((index) => {
                const roundSets = members.flatMap((exercise) => {
                  const set = exercise.sets.find((item) => item.setIndex === index);
                  return set ? [{ exercise, set }] : [];
                });
                const currentRound = roundSets.some((item) => item.set.id === currentId && !item.set.loggedAt);
                const anyPr = roundSets.some((item) => item.set.isPr || flash.includes(item.set.id));
                return (
                  <div key={index} className={currentRound ? "ss-round now" : "ss-round"}>
                    <div className="set-label">
                      {roundSets.every((item) => item.set.loggedAt) ? `Set ${index} done` : `Set ${index}`}
                      {currentRound ? <span className="up-next">Up next</span> : null}
                      {roundSets.some((item) => flash.includes(item.set.id)) ? <span className="pr fresh">New PR</span> : anyPr && roundSets.some((item) => item.set.isPr) ? <span className="pr">PR</span> : null}
                    </div>
                    {roundSets.map(({ exercise, set }) => {
                      if (exercise.skipped || set.skipped) {
                        return (
                          <div key={set.id} className="ss-move skipped">
                            <div className="ss-move-name">
                              <span className="struck">{exercise.name}</span>
                              <span className="quiet">Skipped</span>
                            </div>
                            {!finished && !exercise.skipped && (
                              <button type="button" className="quiet-hit" onClick={() => unskipSetRow(set.id)}>Undo</button>
                            )}
                          </div>
                        );
                      }
                      const row = drafts[set.id];
                      const locked = Boolean(set.loggedAt) || finished;
                      const select = () => {
                        if (!locked) {
                          setWorkingId(exercise.id);
                          setCurrentId(set.id);
                        }
                      };
                      return (
                        <div key={set.id} data-set={set.id} className="ss-move">
                          <div className="ss-move-name">
                            <span>{exercise.name}</span>
                            {set.migrated ? <span className="migrated">Migrated</span> : null}
                            {flash.includes(set.id) ? <span className="pr fresh">New PR</span> : set.isPr ? <span className="pr">PR</span> : null}
                            {!finished && !locked && (
                              <details className="mini-menu">
                                <summary aria-label={`Options for ${exercise.name} set ${set.setIndex}`}>···</summary>
                                <button type="button" onClick={() => skipSetRow(set.id)}>Skip</button>
                              </details>
                            )}
                          </div>
                          <div className="ss-controls">
                            <MiniStepper
                              label={`${exercise.name} weight`}
                              setId={set.id}
                              value={row?.weight ?? ""}
                              display={weightValue(exercise, set, row)}
                              disabled={locked || !row}
                              decimal
                              placeholder="—"
                              onFocus={select}
                              onCommit={(next) => {
                                if (!row) return;
                                select();
                                changeDraft(exercise, set.id, { ...row, weight: next });
                              }}
                              onStep={(delta, currentValue) => {
                                if (!row) return;
                                select();
                                changeDraft(exercise, set.id, { ...row, weight: stepNumber(currentValue, delta * 5, 5) });
                              }}
                            />
                            <MiniStepper
                              label={exercise.measure === "meters" ? `${exercise.name} meters` : `${exercise.name} reps`}
                              setId={set.id}
                              value={row?.reps ?? ""}
                              display={repsValue(exercise, set, row)}
                              disabled={locked || !row}
                              suffix={exercise.measure === "meters" ? "m" : exercise.perSide ? "/side" : undefined}
                              placeholder="—"
                              onFocus={select}
                              onCommit={(next) => {
                                if (!row) return;
                                select();
                                changeDraft(exercise, set.id, { ...row, reps: next });
                              }}
                              onStep={(delta, currentValue) => {
                                if (!row) return;
                                select();
                                const jump = exercise.measure === "meters" ? 5 : 1;
                                changeDraft(exercise, set.id, { ...row, reps: stepNumber(currentValue, delta * jump, jump) });
                              }}
                            />
                          </div>
                        </div>
                      );
                    })}
                  </div>
                );
              })}
              {!finished && (
                <div className="row-actions">
                  <button
                    type="button"
                    onClick={() => mutate(`/api/sessions/${session.id}/rounds/remove`, "POST", members[0]?.id, { sessionExerciseId: members[0]?.id })}
                  >
                    Remove set
                  </button>
                  <button
                    type="button"
                    onClick={() => mutate(`/api/sessions/${session.id}/rounds/add`, "POST", members[0]?.id, { sessionExerciseId: members[0]?.id })}
                  >
                    Add set
                  </button>
                </div>
              )}
            </section>
          );
        }
        const exercise = block.exercise;
        if (exercise.skipped) {
          return (
            <section className="card skipped-card" key={exercise.id} data-scroll-anchor={exercise.id}>
              <div className="skipped-row">
                <div>
                  <div className="ex-name struck">{exercise.name}</div>
                  <p className="quiet">Skipped</p>
                </div>
                {!finished && (
                  <button type="button" className="quiet-hit" onClick={() => unskipExerciseRow(exercise.id, "movement")}>
                    Undo
                  </button>
                )}
              </div>
            </section>
          );
        }
        return (
        <section className={exercise.id === workingId || exercise.sets.some((set) => set.id === currentId && !set.loggedAt) ? "card working" : "card"} key={exercise.id} data-scroll-anchor={exercise.id}>
          <div className="ex-head">
            <div>
              <button
                type="button"
                className="ex-name"
                onClick={() => {
                  rememberMainScroll(sessionKey, exercise.id);
                  go(`/exercise/${exercise.exerciseId}?from=${encodeURIComponent(`/workout/session/${session.id}`)}`);
                }}
              >
                {exercise.name}
              </button>
              <p className="quiet">
                {exercise.isCardio
                  ? exercise.repsLabel
                  : `Last time: ${exercise.lastTime}. PR ${exercise.prLine}`}
              </p>
              <MachineButton line={exercise.machine?.line ?? ""} onClick={() => setSettingsFor(exercise)} />
            </div>
            {!finished && (
              <div className="ex-actions">
                <button type="button" className="quiet-hit" onClick={() => skipExerciseRow(exercise.id, "movement")}>
                  Skip
                </button>
                {!exercise.isCardio && (
                  <button
                    type="button"
                    className="pill"
                    onClick={() => {
                      rememberMainScroll(sessionKey, exercise.id);
                      go(`/workout/session/${session.id}/swap/${exercise.id}`);
                    }}
                  >
                    Swap
                  </button>
                )}
              </div>
            )}
          </div>
          {exercise.notes && <p className="quiet">{exercise.notes}</p>}
          {exercise.sets.map((set) => {
            if (set.skipped) {
              return (
                <div key={set.id} className="set-row skipped">
                  <span className="set-label struck">Set {set.setIndex}</span>
                  <span className="quiet">Skipped</span>
                  {!finished && (
                    <button type="button" className="quiet-hit" onClick={() => unskipSetRow(set.id)}>Undo</button>
                  )}
                </div>
              );
            }
            const row = drafts[set.id];
            const locked = Boolean(set.loggedAt) || finished;
            const select = () => {
              if (!locked) {
                setWorkingId(exercise.id);
                setCurrentId(set.id);
              }
            };
            return (
              <div key={set.id} data-set={set.id} className={set.id === currentId && !set.loggedAt ? "set-row now" : "set-row"}>
                <button type="button" className="set-label" onClick={select}>
                  {set.loggedAt ? `Set ${set.setIndex} done` : `Set ${set.setIndex}`}
                  {set.id === currentId && !set.loggedAt ? <span className="up-next">Up next</span> : null}
                  {flash.includes(set.id) ? <span className="pr fresh">New PR</span> : set.isPr ? <span className="pr">PR</span> : null}
                  {set.migrated ? <span className="migrated">Migrated</span> : null}
                </button>
                {!finished && !locked && (
                  <details className="mini-menu">
                    <summary aria-label={`Options for set ${set.setIndex}`}>···</summary>
                    <button type="button" onClick={() => skipSetRow(set.id)}>Skip</button>
                  </details>
                )}
                <MiniStepper
                  setId={set.id}
                  label={exercise.isCardio ? "minutes" : "weight"}
                  value={exercise.isCardio ? (row?.minutes ?? "") : (row?.weight ?? "")}
                  display={weightValue(exercise, set, row)}
                  disabled={locked || !row}
                  decimal={!exercise.isCardio}
                  placeholder="—"
                  onFocus={select}
                  onCommit={(next) => {
                    if (!row) return;
                    select();
                    if (exercise.isCardio) changeDraft(exercise, set.id, { ...row, minutes: next });
                    else changeDraft(exercise, set.id, { ...row, weight: next });
                  }}
                  onStep={(delta, current) => {
                    if (!row) return;
                    select();
                    if (exercise.isCardio) {
                      changeDraft(exercise, set.id, { ...row, minutes: stepNumber(current, delta, 1) });
                    } else {
                      changeDraft(exercise, set.id, { ...row, weight: stepNumber(current, delta * 5, 5) });
                    }
                  }}
                />
                {!exercise.isCardio && (
                  <MiniStepper
                    setId={set.id}
                    label={exercise.measure === "meters" ? "meters" : "reps"}
                    value={row?.reps ?? ""}
                    display={repsValue(exercise, set, row)}
                    disabled={locked || !row}
                    suffix={exercise.measure === "meters" ? "m" : exercise.perSide ? "/side" : undefined}
                    placeholder="—"
                    onFocus={select}
                    onCommit={(next) => {
                      if (!row) return;
                      select();
                      changeDraft(exercise, set.id, { ...row, reps: next });
                    }}
                    onStep={(delta, current) => {
                      if (!row) return;
                      select();
                      const jump = exercise.measure === "meters" ? 5 : 1;
                      changeDraft(exercise, set.id, { ...row, reps: stepNumber(current, delta * jump, jump) });
                    }}
                  />
                )}
              </div>
            );
          })}
          {!finished && exercise.isCardio && current?.exercise.id === exercise.id && draft && (
            <label className="field">
              <span>Note</span>
              <textarea
                rows={2}
                value={draft.note}
                onChange={(event) => changeDraft(exercise, current.set.id, { ...draft, note: event.target.value })}
              />
            </label>
          )}
          {!finished && (
            <div className="row-actions">
              <button
                type="button"
                onClick={() => {
                  const target = [...exercise.sets].reverse().find((set) => !set.loggedAt) ?? exercise.sets[exercise.sets.length - 1];
                  if (target) void mutate(`/api/sets/${target.id}`, "DELETE");
                }}
              >
                Remove set
              </button>
              <button type="button" onClick={() => mutate(`/api/session-exercises/${exercise.id}/sets`, "POST")}>
                Add set
              </button>
            </div>
          )}
        </section>
        );
      })}

      {!finished && (
        <button type="button" className="ghost" onClick={() => setAsk("discard")}>
          Discard workout
        </button>
      )}

      {!finished && createPortal(
        <div className="log-dock">
          <div className="dock-rest">
            {rest ? (
              <RestBar rest={rest} buzzed={buzzed} onChange={setRest} />
            ) : (
              <>
                <span className="quiet">Rest</span>
                <strong className="rest-time">—</strong>
              </>
            )}
          </div>
          {current && draft ? (
            <button
              type="button"
              className={logPressed ? "primary dock-log pressed" : "primary dock-log"}
              disabled={busy}
              onPointerDown={(event) => {
                event.preventDefault();
                setLogPressed(true);
              }}
              onPointerUp={() => void logCurrent()}
              onPointerCancel={() => setLogPressed(false)}
              onClick={() => void logCurrent()}
            >
              {current.exercise.isCardio ? "Log cardio" : `Log set ${current.set.setIndex}`}
            </button>
          ) : workingId && laterOpenExercise(session.exercises, workingId) ? (
            <button
              type="button"
              className="primary dock-log"
              onClick={() => {
                const next = laterOpenExercise(session.exercises, workingId);
                if (!next) return;
                setWorkingId(next.exercise.id);
                setCurrentId(next.set.id);
                const node = document.querySelector(`[data-scroll-anchor="${CSS.escape(next.exercise.id)}"]`);
                if (node instanceof HTMLElement) alignToTopOfMain(node);
              }}
            >
              Next exercise
            </button>
          ) : (
            <button type="button" className="primary dock-log" onClick={() => setAsk("finish")}>
              Finish
            </button>
          )}
        </div>,
        document.body,
      )}

      {ask === "finish" && (
        <Confirm
          title="Finish this workout?"
          body="It will count for this week."
          confirmLabel="Finish"
          busy={busy}
          onCancel={() => setAsk(null)}
          onConfirm={() => void finish()}
        />
      )}
      {ask === "discard" && (
        <Confirm
          title="Discard this workout?"
          body="Logged sets in it will be removed."
          confirmLabel="Discard"
          danger
          busy={busy}
          onCancel={() => setAsk(null)}
          onConfirm={() => void discard()}
        />
      )}
    </>
  );
}

function MiniStepper({
  label,
  setId,
  value,
  display,
  disabled,
  decimal,
  suffix,
  placeholder,
  onFocus,
  onCommit,
  onStep,
}: {
  label: string;
  setId?: string;
  value: string;
  display: string;
  disabled?: boolean;
  decimal?: boolean;
  suffix?: string;
  placeholder?: string;
  onFocus?: () => void;
  onCommit: (next: string) => void;
  onStep: (delta: number, current: string) => void;
}) {
  const [text, setText] = useState(value);
  useEffect(() => setText(value), [value]);
  const clean = decimal ? sanitizeDecimal : sanitizeInt;
  const commit = decimal ? commitDecimal : commitInt;

  function finish(next: string) {
    const saved = commit(next);
    setText(saved);
    if (saved !== value) onCommit(saved);
  }

  return (
    <div className="mini-step">
      <button type="button" aria-label={`Decrease ${label}`} disabled={disabled} onClick={() => onStep(-1, commit(text))}>
        −
      </button>
      <input
        aria-label={label}
        data-set-id={setId}
        inputMode={decimal ? "decimal" : "numeric"}
        pattern="[0-9]*"
        enterKeyHint="done"
        placeholder={placeholder}
        value={text}
        disabled={disabled}
        hidden={disabled}
        onChange={(event) => setText(clean(event.target.value))}
        onFocus={(event) => {
          onFocus?.();
          event.currentTarget.select();
        }}
        onBlur={() => finish(text)}
        onKeyDown={(event) => {
          if (event.key === "Enter") {
            event.preventDefault();
            event.currentTarget.blur();
          }
        }}
      />
      {disabled ? <strong>{display}</strong> : null}
      {suffix && !disabled ? <span className="mini-unit">{suffix}</span> : null}
      <button type="button" aria-label={`Increase ${label}`} disabled={disabled} onClick={() => onStep(1, commit(text))}>
        +
      </button>
    </div>
  );
}

function RestBar({
  rest,
  buzzed,
  onChange,
}: {
  rest: Rest;
  buzzed: MutableRefObject<boolean>;
  onChange: (rest: Rest | null) => void;
}) {
  const [, setTick] = useState(0);
  useEffect(() => {
    const id = window.setInterval(() => setTick((value) => value + 1), 250);
    return () => window.clearInterval(id);
  }, []);
  const left = Math.max(0, Math.ceil((rest.ends - Date.now()) / 1000));
  useEffect(() => {
    if (left === 0 && !buzzed.current) {
      buzzed.current = true;
      navigator.vibrate?.(180);
    }
  }, [left, buzzed]);
  return (
    <>
      <span className="quiet">{left === 0 ? "Rest done" : "Rest"}</span>
      <strong className="rest-time">{left === 0 ? "0:00" : clock(left)}</strong>
      <span className="rest-links">
        <button type="button" onClick={() => onChange({ ends: Math.max(rest.ends, Date.now()) + 30_000 })}>
          +30
        </button>
        <button type="button" onClick={() => onChange(null)}>
          Skip
        </button>
      </span>
    </>
  );
}
