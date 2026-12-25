# Steady MCP

`POST /api/steady/mcp` is a streamable HTTP MCP endpoint for the Steady account. Send `Accept: application/json, text/event-stream` and `Authorization: Bearer`. The response is JSON, or one `event: message` frame when the client accepts only SSE. `GET` is 405.

The bearer is an OAuth access token or a personal access token. The app session token is not accepted. Tokens are SHA-256 hashes in `steady_*` tables, separate from ABBL.

## Discovery

Steady's issuer is `{origin}/api/steady`, so it does not replace ABBL's issuer at the origin root.

- `GET /.well-known/oauth-protected-resource/api/steady/mcp`
- `GET /.well-known/oauth-authorization-server/api/steady`
- `POST /api/steady/oauth/register`
- `GET` and `POST /api/steady/oauth/authorize` (the Steady passcode)
- `POST /api/steady/oauth/token` (`authorization_code` or `refresh_token`)

Access tokens last one hour. Refresh tokens last 30 days and rotate. PKCE S256 is required. There is no client secret.

## Tokens for the app

The signed-in app calls:

- `POST /api/steady/tokens` `{ "name" }` → `{ "token": { "id", "name", "token", "createdAt" } }`. `token` is shown once.
- `GET /api/steady/connections` → `{ "tokens", "connections" }` with `id`, `name`, `createdAt`, `lastUsedAt`.
- `DELETE /api/steady/tokens/:id` revokes a personal access token or an OAuth connection.

## Tools

`list_workouts` takes `date` or `start` and `end`. It returns `{ start, end, workouts }` with `id`, `name`, `date`, `startedAt`, `completedAt`, `source`.

`get_workout` takes `id` and returns `{ workout }` with `exercises` and `sets` (`weightLb`, `reps`, `durationSec`, `note`).

`log_workout` takes `date`, optional `time`, `name`, optional `dayId`, and `exercises`: `{ exerciseId, notes?, sets: [{ weightLb, reps, durationSec?, note?, rpe? }] }`. Strength sets need weight and reps. Cardio sets need `durationSec`. There is no RPE column; a numeric `rpe` is stored as the note when `note` is empty. The workout is marked `source: { kind: "ai", client }`.

`edit_workout` takes `id` and any of `name`, `date`, `time`, `dayId`, and `exercises`. Sending `exercises` replaces the exercise and set list.

`delete_workout` soft-deletes for 30 days. `restore_workout` puts it back. `list_deleted_workouts` lists them. Deleted workouts are left out of Steady's own history, today, and week.

`list_exercises` returns the catalog. `get_plan` takes `date` and returns `{ date, weekStart, dayNote, goals, days, workouts }`. Each day has `completion`: `done`, `in_progress`, or `not_done`, plus `sessionId`, `startedAt`, `completedAt`, and the logged `exercises` when a workout exists. Each planned exercise includes `homeAlternate` (`exerciseId`, `name`, `sets`, `repsLabel`, `repCount`, `perSide`, `detail`) or null. `update_home_alternates` sets or clears those home versions by `dayId` and `exerciseId`. `get_exercise_settings` reads seat, pad, handle, pin, and note for one exercise, or every saved exercise when `exerciseId` is omitted. `update_exercise_settings` writes those fields. They stay with the exercise, including after a swap. `set_weekly_goal` sets how many completed workouts win the week (quick and home count; Move breaks do not). `get_back_trend` returns recent back feel with each session's exercises and a plain `text` summary. `get_deload_status` says whether this week is lighter. `set_deload_schedule` sets `every` (0 turns it off), or `postpone` / `skip` for the current lighter week.

`get_coverage` returns weekly sets per muscle group, plus `catchups` (open suggestions of 1–2 sets on the next workout) and, when `sessionId` is set, `sessionSets` logged in that workout. `get_catchups` returns just those open suggestions. Nothing is added until it is accepted in the app. `update_muscle_tags` sets primary and secondary muscles on an exercise. `update_muscle_target` sets that group's weekly minimum and maximum. `workouts` is that same logged list. `goals` is the same object as `get_goals`. `dayNote` is the note for that date, or null.

`get_next_workout` takes an optional `date` (America/Boise today when omitted) and returns `{ workout, loggedToday }`. `loggedToday` is the workouts actually logged that date, each `done` or `in_progress`, with sets. `workout` is the next planned session: `date`, `weekStart`, `dayId`, `name`, `summary`, `sessionId`, `wrapped`, and `exercises`. Each exercise has `exerciseId`, `name`, `targetSets`, `targetWeightLb`, `targetReps`, `repsLabel`, `measure`, `perSide`, `isCardio`, `cardioMin`, `notes`, `lastTime`, `lastWeightLb`, and `lastReps`. The day is the in-progress session if one is open, otherwise the first program day not finished this week, otherwise the first day again next week (`wrapped: true`). `targetWeightLb` is the most recent logged weight, the same value a new session writes into every set. `targetReps` is the program rep count. `repsLabel` is the range the program shows, such as `6–8`. If that day already has an open session, the weight and reps are the next unlogged set's values, which is what the iOS fields are showing. `lastTime` is the same performance line the workout screen prints. Cardio has no weight or rep count; its target is `repsLabel`. This is the server prefill. It was not copied from the iOS app. Soft-deleted workouts are ignored when choosing the last weight.

`get_goals` returns `{ weightGoalLb, goals, nutritionTargets }`. `weightGoalLb` is the goal the Progress screen and settings use. `goals` are `{ id, text, category, target, createdAt, updatedAt }`. `nutritionTargets` is present only when abbl has exactly one target row; it is read-only and is not copied into Steady. `update_goals` takes any of `weightGoalLb`, `add` (`text`, optional `category` and `target`), `edit` (`id` plus fields), and `remove` (ids).

`get_day` takes `date` and returns `{ date, dayNote, goals, mobility, workouts }`. Mobility items include `completion` (`done` or `not_done`), `sessionId`, `completedAt`, and `loggedMoves`. A logged break is `done` with the same values the app saved. `get_day_notes` takes a date or a start and end. `set_day_note` takes `date` and `note`; an empty note clears it. The note is not written to Nightscout, Loop, or HealthKit.

`log_weight` takes `date`, `weightLb`, optional `unit` (`lb` only), and optional `note`. The same date replaces the weigh-in. `list_weights` takes `start` and `end` and returns `entries` plus `average`, `count`, `change`, and `hint` from the same 7-day average Steady shows. `edit_weight` and `delete_weight` take `id`.

`get_mobility_plan` takes an optional `date` and returns the midday and evening menu from the saved catalog. `get_mobility_catalog` returns routines, moves, doses, the midday order, and the Sunday-through-Saturday evening schedule. `update_mobility_routine` takes `id` and can replace `moves` (order, sets, targetReps, durationSec, perSide, weightLb, restSec, maxSets). `set_mobility_schedule` takes `evening` (seven days, Sunday first, routine id or null) and `midday` (routine ids in order). `list_mobility` takes a date or a start and end. `log_mobility` takes `routine` and optional `date`, `note`, `quick`, and `moves`. `edit_mobility`, `delete_mobility`, and `restore_mobility` take `id`. `delete_mobility` hides a session for 30 days. `list_deleted_mobility` lists those. Audit rows use `target_kind` `mobility` and do not store move names or doses.

Each token is limited to 60 MCP requests a minute. Rejected sign-ins are limited to 30 a minute per IP. Writes are audited with the action, target id, and client name. Workout names, set notes, and weight notes are not in the audit row.

`STEADY_PUBLIC_URL` is optional and not a secret. Set it to the public origin when discovery should advertise that host. If it is unset, `ABBL_PUBLIC_URL` is used, then the request host.

This API does not write to Loop, Nightscout, or HealthKit.

## Read-only connection

Use `https://steady-re7n.onrender.com/api/steady/mcp-readonly` with OAuth. Discovery advertises the distinct issuer `/api/steady/oauth-readonly` and scope `workouts.read`. Authorize using a personal access token from Steady Connected tools, not the passcode. The source token is never forwarded to the callback; the separately issued grant is revocable in Connected tools. Only list_workouts, get_workout, list_exercises, list_weights, and list_mobility are exposed. Every other tool is denied before any cleanup or business operation; expired deleted records are not purged by this endpoint. Authentication metadata may update. The separate hash namespace prevents read-only grants from working on legacy MCP or after code rollback. No change to the legacy route.
