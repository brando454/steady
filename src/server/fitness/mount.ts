import type { Express } from "express";
import { createMcpRouter } from "../abbl/mcp";
import { createOauthRouter, sendOauthMetadata, type OauthDeps } from "../abbl/oauth";
import type { SteadyDeps } from "../steady/oauth";

// Additive gateway; the original mounts and scopes remain independent.
export function attachFitnessReadOnly(app: Express, abbl: OauthDeps, steady: SteadyDeps): void {
  app.use("/api/fitness/oauth-readonly", createOauthRouter(abbl, true, steady.store));
  app.use("/api/fitness/mcp-readonly", createMcpRouter(abbl, true, steady));
  app.get("/.well-known/oauth-protected-resource/api/fitness/mcp-readonly", (req, res) => sendOauthMetadata(req, res, "resource", true, true));
  app.get("/.well-known/oauth-authorization-server/api/fitness/oauth-readonly", (req, res) => sendOauthMetadata(req, res, "authorization", true, true));
}
