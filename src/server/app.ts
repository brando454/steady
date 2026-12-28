import { coachReply } from "./coach";
import fs from "fs";
import path from "path";
import express, { type NextFunction, type Request, type Response } from "express";
import { fileURLToPath } from "url";
import { attachFitnessReadOnly } from "./fitness/mount";
import { attachAbbl } from "./abbl/mount";
import { PgAbblStore } from "./abbl/pg";
import { attachSteadyPublic, attachSteadyTokens } from "./steady/mount";
import { PgSteadyStore } from "./steady/pg-store";
import { appMobilityCatalog, deleteMobility, editMobility, listDeletedMobility, listMobility, logMobility, mobilityDay, mobilityRepo, restoreMobility, setEveningToday, setMobilitySchedule, updateMobilityRoutine } from "./mobility";
import {
  COOKIE,
  clearCookie,
  rateLimit,
  bearerToken,
  presentedWidgetToken,
  secretsMatch,
  sessionCookie,
  widgetTokenOk,
  signSession,
  verifySession,
} from "./auth";
import {
  addSet,
  clearSamples,
  coachReview,
  deleteSet,
  discardSession,
  exerciseHistory,
  finishSession,
  getProgram,
  getSession,
  getSettings,
  getToday,
  saveDayNote,
  getWidgetToday,
  getWeek,
  getWeights,
  listHistory,
  addRound,
  logRound,
  logSet,
  correctSets,
  removeRound,
  skipExercise,
  skipSet,
  unskipExercise,
  unskipSet,
  saveSettings,
  saveWeight,
  startSession,
  setSessionPlace,
  suggestExercises,
  setBackFeel,
  acceptCatchup,
  dismissCatchup,
  acceptHint,
  logExerciseSets,
  getCoverage,
  startQuickWorkout,
  swapExercise,
  updatePlannedSet,
} from "./data";
import { pool } from "./db";
import {
  backTrend,
  deloadStatus,
  dismissDeloadSuggestion,
  getExerciseSettings,
  postponeDeload,
  pullDeload,
  skipDeload,
  updateExerciseSettings,
  weekGoalSummary,
} from "./weekplan";
import { readGlucose } from "./nightscout";
import { cookieValue, HttpError, readDate, safeError } from "./util";

function clientDir(): string | null {
  const candidates = [path.resolve("dist/client")];
  // esbuild's CJS bundle leaves import.meta.url empty. tsx still provides it.
  const metaUrl = import.meta.url;
  if (metaUrl) {
    const here = path.dirname(fileURLToPath(metaUrl));
    candidates.unshift(path.join(here, "client"));
  }
  return candidates.find((dir) => fs.existsSync(path.join(dir, "index.html"))) ?? null;
}

function asyncRoute(fn: (req: Request, res: Response) => Promise<unknown>) {
  return (req: Request, res: Response, next: NextFunction) => {
    fn(req, res).catch(next);
  };
}

function secureCookie(req: Request): boolean {
  return Boolean(req.secure || process.env.NODE_ENV === "production");
}

function readSession(req: Request): string {
  const bearer = bearerToken(req.get("authorization"));
  if (bearer) return bearer;
  return cookieValue(req.headers.cookie, COOKIE) ?? "";
}

export function createApp(passcode: string) {
  const app = express();
  app.disable("x-powered-by");
  app.set("trust proxy", 1);
  app.use((_req, res, next) => {
    res.setHeader("X-Content-Type-Options", "nosniff");
    res.setHeader("Referrer-Policy", "no-referrer");
    res.setHeader("X-Frame-Options", "DENY");
    res.setHeader("X-Robots-Tag", "noindex");
    res.setHeader(
      "Content-Security-Policy",
      "default-src 'self'; img-src 'self' data:; style-src 'self' 'unsafe-inline'; script-src 'self'; font-src 'self'; connect-src 'self'; manifest-src 'self'; worker-src 'self'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'",
    );
    next();
  });
  app.use((req, res, next) => {
    const limit = req.path === "/api/abbl/v1/estimate" ? "32mb" : "6mb";
    express.json({ limit })(req, res, next);
  });
  const abbl = { store: new PgAbblStore() };
  attachAbbl(app, abbl);
  const steady = { store: new PgSteadyStore(), passcode, mobility: mobilityRepo };
  attachSteadyPublic(app, steady);
  attachFitnessReadOnly(app, abbl, steady);

  app.get("/health", async (_req, res) => {
    try {
      await pool.query("SELECT 1");
      res.json({ ok: true });
    } catch {
      res.status(500).json({ ok: false });
    }
  });

  app.post(
    "/api/auth/login",
    asyncRoute(async (req, res) => {
      if (!rateLimit(`login:${req.ip}`, 8, 15 * 60 * 1000)) {
        res.status(429).json({ error: "Too many tries. Wait a few minutes." });
        return;
      }
      const given = typeof req.body?.passcode === "string" ? req.body.passcode : "";
      if (!given || !secretsMatch(given, passcode)) {
        res.status(401).json({ error: "Wrong passcode" });
        return;
      }
      const token = signSession(passcode);
      res.setHeader("Set-Cookie", sessionCookie(token, secureCookie(req)));
      res.json({ ok: true, token });
    }),
  );

  app.post("/api/auth/logout", (req, res) => {
    res.setHeader("Set-Cookie", clearCookie(secureCookie(req)));
    res.json({ ok: true });
  });

  app.get("/api/auth/me", (req, res) => {
    const token = readSession(req);
    if (!token || !verifySession(token, passcode)) {
      res.status(401).json({ error: "Locked" });
      return;
    }
    res.json({ ok: true });
  });

  app.get(
    "/api/coach/review",
    asyncRoute(async (req, res) => {
      const configured = process.env.COACH_API_TOKEN?.trim();
      if (!configured) {
        res.status(503).json({ error: "Coach API is not configured" });
        return;
      }
      const header = req.get("authorization") ?? "";
      const token = header.startsWith("Bearer ") ? header.slice("Bearer ".length).trim() : "";
      if (!token || !secretsMatch(token, configured)) {
        const allowed = rateLimit(`coach:${req.ip}`, 20, 15 * 60 * 1000);
        res.status(allowed ? 401 : 429).json({ error: allowed ? "Unauthorized" : "Too many tries" });
        return;
      }
      const from = readDate(req.query.from);
      const to = readDate(req.query.to);
      res.setHeader("Cache-Control", "no-store");
      res.json(await coachReview(from, to));
    }),
  );

  app.get(
    "/api/widget/today",
    asyncRoute(async (req, res) => {
      res.setHeader("Cache-Control", "no-store");
      const presented = presentedWidgetToken(req.get("authorization"), req.query.token);
      if (!widgetTokenOk(presented, process.env.WIDGET_TOKEN)) {
        const allowed = rateLimit(`widget:${req.ip}`, 20, 15 * 60 * 1000);
        res.status(allowed ? 401 : 429).json({ error: allowed ? "Unauthorized" : "Too many tries" });
        return;
      }
      res.json(await getWidgetToday());
    }),
  );

  app.use("/api", (req, res, next) => {
    const token = readSession(req);
    if (!token || !verifySession(token, passcode)) {
      res.status(401).json({ error: "Locked" });
      return;
    }
    res.setHeader("Cache-Control", "no-store");
    next();
  });

  attachSteadyTokens(app, steady);

  app.post("/api/coach", asyncRoute(async (req, res) => {
    if (!bearerToken(req.get("authorization"))) {
      res.status(401).json({ error: "Sign in to Steady" });
      return;
    }
    res.json(await coachReply(req.body));
  }));

  app.get("/api/today", asyncRoute(async (_req, res) => res.json(await getToday())));
  app.put("/api/today/note", asyncRoute(async (req, res) => res.json(await saveDayNote(req.body?.date, req.body?.note))));
  app.get("/api/program", asyncRoute(async (_req, res) => res.json(await getProgram())));
  app.get("/api/week", asyncRoute(async (_req, res) => res.json(await getWeek())));
  app.get("/api/settings", asyncRoute(async (_req, res) => res.json(await getSettings())));
  app.put("/api/settings", asyncRoute(async (req, res) => res.json(await saveSettings(req.body ?? {}))));
  app.post("/api/samples/clear", asyncRoute(async (_req, res) => {
    await clearSamples();
    res.json({ ok: true });
  }));

  app.post("/api/sessions", asyncRoute(async (req, res) => {
    const dayId = typeof req.body?.dayId === "string" ? req.body.dayId : "";
    if (!dayId) throw new HttpError(400, "Pick a day");
    const place = req.body?.place === "home" ? "home" : "gym";
    res.json(await startSession(dayId, place, req.body ?? {}));
  }));
  app.post("/api/sessions/:id/place", asyncRoute(async (req, res) => res.json(await setSessionPlace(req.params.id, req.body?.place))));
  app.post("/api/sessions/:id/back", asyncRoute(async (req, res) => {
    const feel = req.body?.feel === "tight" || req.body?.feel === "hurting" || req.body?.feel === "ok"
      ? req.body.feel
      : req.body?.hurting === true
        ? "hurting"
        : "ok";
    res.json(await setBackFeel(req.params.id, feel));
  }));
  app.post("/api/sessions/:id/hint", asyncRoute(async (req, res) => res.json(await acceptHint(req.params.id, req.body ?? {}))));
  app.post("/api/session-exercises/:id/log-all", asyncRoute(async (req, res) => res.json(await logExerciseSets(req.params.id))));
  app.get("/api/sessions/:id", asyncRoute(async (req, res) => {
    const session = await getSession(req.params.id);
    if (!session) throw new HttpError(404, "Workout not found");
    res.json(session);
  }));
  app.post("/api/sessions/:id/finish", asyncRoute(async (req, res) => res.json(await finishSession(req.params.id, req.body?.completedAt))));
  app.delete("/api/sessions/:id", asyncRoute(async (req, res) => {
    await discardSession(req.params.id);
    res.json({ ok: true });
  }));
  app.post("/api/sessions/:id/swap", asyncRoute(async (req, res) => res.json(await swapExercise(req.params.id, req.body ?? {}))));
  app.post("/api/session-exercises/:id/sets", asyncRoute(async (req, res) => res.json(await addSet(req.params.id))));
  app.patch("/api/sets/:id", asyncRoute(async (req, res) => res.json(await updatePlannedSet(req.params.id, req.body ?? {}))));
  app.post("/api/sessions/:id/corrections", asyncRoute(async (req, res) => res.json(await correctSets(req.params.id, req.body ?? {}))));
  app.post("/api/sets/:id/log", asyncRoute(async (req, res) => res.json(await logSet(req.params.id, req.body ?? {}))));
  app.post("/api/sets/:id/skip", asyncRoute(async (req, res) => res.json(await skipSet(req.params.id))));
  app.post("/api/sets/:id/unskip", asyncRoute(async (req, res) => res.json(await unskipSet(req.params.id))));
  app.post("/api/session-exercises/:id/skip", asyncRoute(async (req, res) => {
    const sessionId = typeof req.body?.sessionId === "string" ? req.body.sessionId : "";
    if (!sessionId) throw new HttpError(400, "Workout not found");
    res.json(await skipExercise(sessionId, req.params.id, req.body?.scope === "pair"));
  }));
  app.post("/api/session-exercises/:id/unskip", asyncRoute(async (req, res) => {
    const sessionId = typeof req.body?.sessionId === "string" ? req.body.sessionId : "";
    if (!sessionId) throw new HttpError(400, "Workout not found");
    res.json(await unskipExercise(sessionId, req.params.id, req.body?.scope === "pair"));
  }));
  app.post("/api/sessions/:id/rounds", asyncRoute(async (req, res) => res.json(await logRound(req.params.id, req.body ?? {}))));
  app.post("/api/sessions/:id/rounds/add", asyncRoute(async (req, res) => res.json(await addRound(req.params.id, req.body ?? {}))));
  app.post("/api/sessions/:id/rounds/remove", asyncRoute(async (req, res) => res.json(await removeRound(req.params.id, req.body ?? {}))));
  app.delete("/api/sets/:id", asyncRoute(async (req, res) => res.json(await deleteSet(req.params.id))));

  app.get("/api/exercises/suggest", asyncRoute(async (req, res) => res.json(await suggestExercises(req.query.q, req.query.exerciseId))));
  app.get("/api/coverage", asyncRoute(async (req, res) => res.json(await getCoverage(
    typeof req.query.date === "string" ? req.query.date : undefined,
    typeof req.query.sessionId === "string" ? req.query.sessionId : undefined,
  ))));
  app.post("/api/catchups/:id/accept", asyncRoute(async (req, res) => res.json(await acceptCatchup(req.params.id))));
  app.post("/api/catchups/:id/dismiss", asyncRoute(async (req, res) => res.json(await dismissCatchup(req.params.id))));
  app.get("/api/exercises/:id/settings", asyncRoute(async (req, res) => res.json(await getExerciseSettings(req.params.id))));
  app.put("/api/exercises/:id/settings", asyncRoute(async (req, res) => res.json({ settings: await updateExerciseSettings(req.params.id, req.body ?? {}) })));
  app.get("/api/week-goal", asyncRoute(async (_req, res) => res.json(await weekGoalSummary())));
  app.get("/api/deload", asyncRoute(async (_req, res) => res.json(await deloadStatus())));
  app.post("/api/deload/postpone", asyncRoute(async (_req, res) => res.json(await postponeDeload())));
  app.post("/api/deload/skip", asyncRoute(async (_req, res) => res.json(await skipDeload())));
  app.post("/api/deload/pull", asyncRoute(async (_req, res) => res.json(await pullDeload())));
  app.post("/api/deload/dismiss", asyncRoute(async (_req, res) => res.json(await dismissDeloadSuggestion())));
  app.get("/api/back-trend", asyncRoute(async (req, res) => res.json(await backTrend(typeof req.query.weeks === "string" ? Number(req.query.weeks) : 12))));
  app.post("/api/quick", asyncRoute(async (req, res) => res.status(201).json(await startQuickWorkout(req.body ?? {}))));
  app.get("/api/history", asyncRoute(async (_req, res) => res.json(await listHistory())));
  app.get("/api/exercises/:id/history", asyncRoute(async (req, res) => res.json(await exerciseHistory(req.params.id))));

  app.get("/api/mobility", asyncRoute(async (req, res) => res.json(await mobilityDay(req.query.date))));
  app.get("/api/mobility/catalog", asyncRoute(async (_req, res) => res.json(await appMobilityCatalog())));
  app.get("/api/mobility/sessions", asyncRoute(async (req, res) => res.json(await listMobility(req.query.from, req.query.to))));
  app.get("/api/mobility/deleted", asyncRoute(async (_req, res) => res.json(await listDeletedMobility())));
  app.put("/api/mobility/schedule", asyncRoute(async (req, res) => res.json(await setMobilitySchedule(req.body ?? {}))));
  app.post("/api/mobility/evening", asyncRoute(async (req, res) => res.json(await setEveningToday(req.body ?? {}))));
  app.put("/api/mobility/routines/:id", asyncRoute(async (req, res) => res.json(await updateMobilityRoutine(req.params.id, req.body ?? {}))));
  app.post("/api/mobility", asyncRoute(async (req, res) => res.status(201).json(await logMobility(req.body ?? {}))));
  app.post("/api/mobility/:id/restore", asyncRoute(async (req, res) => res.json(await restoreMobility(req.params.id))));
  app.put("/api/mobility/:id", asyncRoute(async (req, res) => res.json(await editMobility(req.params.id, req.body ?? {}))));
  app.delete("/api/mobility/:id", asyncRoute(async (req, res) => {
    await deleteMobility(req.params.id);
    res.json({ ok: true });
  }));

  app.get("/api/weights", asyncRoute(async (_req, res) => res.json(await getWeights())));
  app.post("/api/weights", asyncRoute(async (req, res) => res.json(await saveWeight(req.body ?? {}))));
  app.get("/api/glucose", asyncRoute(async (_req, res) => res.json(await readGlucose())));

  app.use("/api", (_req, res) => {
    res.status(404).json({ error: "Not found" });
  });

  const client = clientDir();
  if (client) {
    app.use(
      express.static(client, {
        index: false,
        setHeaders(res, filePath) {
          if (filePath.endsWith("index.html") || filePath.endsWith("sw.js") || filePath.endsWith(".webmanifest")) {
            res.setHeader("Cache-Control", "no-store");
          }
        },
      }),
    );
    app.get("*", (req, res, next) => {
      if (req.path.startsWith("/api") || req.path === "/health" || req.path.startsWith("/.well-known/")) {
        next();
        return;
      }
      res.setHeader("Cache-Control", "no-store");
      res.sendFile(path.join(client, "index.html"));
    });
  }

  app.use((error: unknown, _req: Request, res: Response, _next: NextFunction) => {
    if (error instanceof HttpError) {
      res.status(error.status).json({ error: error.message });
      return;
    }
    const message = safeError(error);
    if (message.includes("entity.too.large") || message.includes("request entity too large")) {
      res.status(413).json({ error: "That upload is too large" });
      return;
    }
    console.error(message);
    res.status(500).json({ error: "Something went wrong" });
  });

  return app;
}
