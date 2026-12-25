# Steady + Abbl read-only gateway

One OAuth MCP resource: `/api/fitness/mcp-readonly`. Scope: `fitness.read` (read both apps). Discovery: `/.well-known/oauth-protected-resource/api/fitness/mcp-readonly`.

Register a single OAuth client. On the hosted authorization page provide separate personal access tokens generated in Abbl and Steady Connected tools. Steady's existing passcode account is a single shared fitness store; Abbl meals are restricted to the Abbl identity proved during consent. Neither source token is transmitted to the client or retained in the combined credential. The grant is independently revocable from Abbl’s Connected tools. Revoking a source PAT does not revoke an already-authorized grant; revoke the grant itself. One-hour access tokens and rotating 30-day refresh tokens are isolated with a distinct binary hash domain from both legacy and single-app read-only credentials. Existing sessions, tokens, app routes and tool lists are unchanged.

Tools: list_meals, get_totals, get_targets, get_weekly_summary, list_workouts, get_workout, list_exercises, list_weights, list_mobility. Every unlisted tool is rejected prior to any cleanup or domain mutation; auth metadata may update. No schema migration required. Existing endpoints stay available so users can cut over only after their single new connection succeeds.
