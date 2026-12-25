import { createHash, randomUUID } from "crypto";
import express, { Router, type Request, type Response } from "express";
import { rateLimit } from "../auth";
import { authorizationServerMetadata, escapeHtml, pkceEqual, pkceS256, protectedResourceMetadata, publicOrigin, redirectAllowed } from "../oauth-http";
import { HttpError } from "../util";
import type { AbblStore, OauthClient } from "./records";
import { tokenHash as steadyTokenHash, type SteadyStore } from "../steady/store";
import { newPrefixedToken, readPersonName, tokenHash, userFromCode } from "./service";

const ACCESS_SECONDS = 60 * 60;
const REFRESH_MS = 30 * 24 * 60 * 60 * 1000;
const CODE_MS = 5 * 60 * 1000;

export type OauthDeps = {
  store: AbblStore;
  now?: () => Date;
};

export { publicOrigin, redirectAllowed };

const READ_ONLY_CLIENT_PREFIX = "abbl_ro_client_";
const COMBINED_CLIENT_PREFIX = `${READ_ONLY_CLIENT_PREFIX}fitness_`;
export const isCombinedClient = (clientId: string | null) => clientId?.startsWith(COMBINED_CLIENT_PREFIX) ?? false;
function matchesClient(clientId: string, readOnly: boolean, combined: boolean) {
  return isReadOnlyClient(clientId) === readOnly && isCombinedClient(clientId) === combined;
}
export function combinedTokenHash(secret: string): string {
  return createHash("sha256").update(Buffer.from([0xff])).update("fitness-meals-workouts-read-v1\0").update(secret).digest("hex");
}
function grantHash(secret: string, readOnly: boolean, combined: boolean) {
  return combined ? combinedTokenHash(secret) : scopedTokenHash(secret, readOnly);
}

export function isReadOnlyClient(clientId: string | null): boolean {
  return clientId?.startsWith(READ_ONLY_CLIENT_PREFIX) ?? false;
}

// Use a binary domain separator that cannot be represented by a UTF-8 string.
// Even an older deployment hashing arbitrary bearer strings cannot look up
// these credentials as full-access credentials after a rollback.
export function scopedTokenHash(secret: string, readOnly: boolean): string {
  return readOnly
    ? createHash("sha256").update(Buffer.from([0xff])).update("abbl-meals-read-v1\0").update(secret).digest("hex")
    : tokenHash(secret);
}

export function mcpResource(origin: string, readOnly = false, combined = false): string {
  if (combined) return `${origin}/api/fitness/mcp-readonly`;
  return `${origin}/api/abbl/${readOnly ? "mcp-readonly" : "mcp"}`;
}

function scopeFor(readOnly: boolean, combined = false) {
  if (combined) return "fitness.read";
  return readOnly ? "meals.read" : "meals";
}

function oauthPath(origin: string, readOnly: boolean, combined = false) {
  if (combined) return `${origin}/api/fitness/oauth-readonly`;
  return `${origin}/api/abbl/${readOnly ? "oauth-readonly" : "oauth"}`;
}

export function oauthMetadata(req: Request, readOnly = false, combined = false): { resource: Record<string, unknown>; authorization: Record<string, unknown> } {
  const origin = publicOrigin(req);
  const resource = mcpResource(origin, readOnly, combined);
  const path = oauthPath(origin, readOnly, combined);
  const issuer = readOnly ? path : origin;
  const scope = scopeFor(readOnly, combined);
  return {
    resource: protectedResourceMetadata(resource, issuer, scope),
    authorization: authorizationServerMetadata(issuer, {
      authorize: `${path}/authorize`,
      token: `${path}/token`,
      register: `${path}/register`,
      scope,
    }),
  };
}

function readOnlyRedirectAllowed(uri: string): boolean {
  if (!redirectAllowed(uri)) return false;
  const url = new URL(uri);
  return !url.hash && (url.protocol === "https:" || url.protocol === "http:");
}

// The main app denies off-origin form submissions. Some browsers extend
// form-action to redirects, so permit only the validated callback origin on
// the authorization document. Do not alter the rest of the security policy.
function allowReadOnlyCallback(res: Response, redirectUri: string): void {
  const origin = new URL(redirectUri).origin;
  // Avoid interpolating unusual URL host characters into a CSP directive.
  if (!/^https?:\/\/(?:[A-Za-z0-9.-]+|\[[0-9a-fA-F:]+\])(?::\d+)?$/.test(origin)) return;
  const policy = res.getHeader("Content-Security-Policy");
  if (typeof policy !== "string") return;
  res.setHeader("Content-Security-Policy", policy.replace(/(^|;\s*)form-action\s+'self'(?=\s*(?:;|$))/, (_match, prefix: string) =>
    `${prefix}form-action 'self' ${origin}`));
}

function field(value: unknown): string {
  return typeof value === "string" ? value : "";
}

function authorizePage(fields: Record<string, string>, message: string, readOnly = false, combined = false): string {
  const hidden = ["client_id", "redirect_uri", "state", "code_challenge", "code_challenge_method", "resource", "scope"]
    .map((name) => `<input type="hidden" name="${name}" value="${escapeHtml(fields[name] ?? "")}">`)
    .join("");
  return `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>${combined ? "Authorize Steady + Abbl" : "Sign in to abbl"}</title>
<style>body{font-family:system-ui,sans-serif;background:#f6f4ef;color:#1c1915;margin:0}main{max-width:24rem;margin:4rem auto;padding:1.5rem}label,button,input{display:block;width:100%}input,button{font:inherit;padding:.7rem;margin:.4rem 0 1rem}button{background:#1c1915;color:#fff;border:0}p{color:#6b6258}</style>
</head><body><main><h1>${combined ? "Authorize Steady + Abbl" : "Sign in to abbl"}</h1><p>${escapeHtml(message)}</p>
<form method="post"${combined ? ' action="/api/fitness/oauth-readonly/authorize"' : readOnly ? ' action="/api/abbl/oauth-readonly/authorize"' : ""}><label for="code">${combined ? "Abbl personal access token" : readOnly ? "Personal access token" : "Invite code"}</label><input id="code" name="code" ${readOnly ? 'type="password" autocomplete="off" spellcheck="false" autocapitalize="off"' : 'autocomplete="one-time-code"'} required>${combined ? '<label for="steady_code">Steady personal access token</label><input id="steady_code" name="steady_code" type="password" autocomplete="off" spellcheck="false" autocapitalize="off" required>' : ""}${hidden}
<button type="submit">${readOnly ? "Authorize read-only access" : "Continue"}</button></form></main></body></html>`;
}

async function issueTokens(store: AbblStore, userId: string, client: OauthClient, connectionId: string, now: Date, readOnly: boolean, combined: boolean) {
  const access = newPrefixedToken(combined ? "fitness_ro_at" : readOnly ? "abbl_ro_at" : "abbl_at");
  const refresh = newPrefixedToken(combined ? "fitness_ro_rt" : readOnly ? "abbl_ro_rt" : "abbl_rt");
  const createdAt = now.toISOString();
  await store.saveApiToken({
    id: randomUUID(),
    userId,
    tokenHash: grantHash(access, readOnly, combined),
    kind: "oauth",
    name: client.name,
    clientId: client.id,
    connectionId,
    expiresAt: new Date(now.getTime() + ACCESS_SECONDS * 1000).toISOString(),
    lastUsedAt: null,
    createdAt,
    revokedAt: null,
  });
  await store.saveRefreshToken({
    tokenHash: grantHash(refresh, readOnly, combined),
    userId,
    clientId: client.id,
    connectionId,
    expiresAt: new Date(now.getTime() + REFRESH_MS).toISOString(),
  });
  return { access_token: access, token_type: "Bearer" as const, expires_in: ACCESS_SECONDS, refresh_token: refresh, scope: scopeFor(readOnly, combined) };
}

export function createOauthRouter(deps: OauthDeps, readOnly = false, steadyStore?: SteadyStore): Router {
  const combined = !!steadyStore;
  if (combined && !readOnly) throw new Error("Combined connections must be read-only");
  const store = deps.store;
  const now = deps.now ?? (() => new Date());
  const router = Router();
  router.use(express.urlencoded({ extended: false }));
  if (readOnly) {
    router.use((_req, res, next) => {
      res.set("Cache-Control", "no-store");
      res.set("Referrer-Policy", "no-referrer");
      res.set("X-Frame-Options", "DENY");
      next();
    });
  }

  router.post("/register", (req, res, next) => {
    void (async () => {
      const name = typeof req.body?.client_name === "string" ? req.body.client_name.trim() : "";
      const redirects = Array.isArray(req.body?.redirect_uris) ? req.body.redirect_uris : [];
      if (!name || name.length > 80) throw new HttpError(400, "client_name looks off");
      if (redirects.length < 1 || redirects.length > 8 || redirects.some((uri: unknown) => typeof uri !== "string" || !(readOnly ? readOnlyRedirectAllowed(uri) : redirectAllowed(uri)))) {
        throw new HttpError(400, "redirect_uris looks off");
      }
      if (readOnly && req.body?.scope != null && req.body.scope !== scopeFor(true, combined)) throw new HttpError(400, `Only ${scopeFor(true, combined)} is supported`);
      const authMethod = req.body?.token_endpoint_auth_method;
      if (authMethod != null && authMethod !== "none") throw new HttpError(400, "Public clients only");
      const client: OauthClient = {
        id: `${combined ? COMBINED_CLIENT_PREFIX : readOnly ? READ_ONLY_CLIENT_PREFIX : "abbl_client_"}${randomUUID()}`,
        name,
        redirectUris: redirects.map((uri: string) => uri),
        createdAt: now().toISOString(),
      };
      await store.saveOauthClient(client);
      res.status(201).json({
        client_id: client.id,
        client_name: client.name,
        redirect_uris: client.redirectUris,
        grant_types: ["authorization_code", "refresh_token"],
        response_types: ["code"],
        token_endpoint_auth_method: "none",
        client_id_issued_at: Math.floor(Date.parse(client.createdAt) / 1000),
      });
    })().catch(next);
  });

  router.get("/authorize", (req, res, next) => {
    void (async () => {
      const fields = {
        client_id: field(req.query.client_id),
        redirect_uri: field(req.query.redirect_uri),
        state: field(req.query.state),
        code_challenge: field(req.query.code_challenge),
        code_challenge_method: field(req.query.code_challenge_method),
        resource: field(req.query.resource),
        scope: field(req.query.scope),
      };
      if (!readOnly) {
        res.type("html").send(authorizePage(fields, "Enter the invite code for your abbl account."));
        return;
      }
      const client = await store.oauthClient(fields.client_id);
      if (!client || !matchesClient(client.id, true, combined) || !client.redirectUris.includes(fields.redirect_uri)) {
        res.status(400).type("html").send("This read-only app is not registered.");
        return;
      }
      if (!fields.state || fields.state.length > 200 || fields.code_challenge_method !== "S256" ||
          !/^[A-Za-z0-9_-]{43,128}$/.test(fields.code_challenge) ||
          (fields.scope && fields.scope !== scopeFor(true, combined)) ||
          (fields.resource && fields.resource !== mcpResource(publicOrigin(req), true, combined))) {
        res.status(400).type("html").send("Invalid read-only authorization request.");
        return;
      }
      allowReadOnlyCallback(res, fields.redirect_uri);
      res.type("html").send(authorizePage(fields, combined ? `Authorize ${client.name} (${new URL(fields.redirect_uri).origin}) to read your own Abbl meals, totals and targets AND the Steady account’s workouts, exercises, weigh-ins and mobility. Enter a personal access token from each app’s Connected tools. Both proofs are required. Nothing can be changed. Revoke the combined connection in Abbl’s Connected tools.` : `Authorize ${client.name} (${new URL(fields.redirect_uri).origin}) to read your own meals, nutrition totals and targets. Create a personal access token in abbl (Me → Connected tools) and enter it here. This connection cannot modify your nutrition data.`, true, combined));
    })().catch(next);
  });

  router.post("/authorize", (req, res, next) => {
    void (async () => {
      const fields = {
        client_id: field(req.body?.client_id),
        redirect_uri: field(req.body?.redirect_uri),
        state: field(req.body?.state),
        code_challenge: field(req.body?.code_challenge),
        code_challenge_method: field(req.body?.code_challenge_method),
        resource: field(req.body?.resource),
        scope: field(req.body?.scope),
      };
      const fail = (message: string) => {
        res.status(400).type("html").send(authorizePage(fields, message, readOnly, combined));
      };
      const client = await store.oauthClient(fields.client_id);
      if (!client || !matchesClient(client.id, readOnly, combined) || !client.redirectUris.includes(fields.redirect_uri)) return fail("This app is not registered.");
      if (readOnly) allowReadOnlyCallback(res, fields.redirect_uri);
      if (!fields.state || fields.state.length > 200) return fail("The sign-in request is missing state.");
      if (fields.code_challenge_method !== "S256" || !/^[A-Za-z0-9_-]{43,128}$/.test(fields.code_challenge)) {
        return fail("This app must use PKCE S256.");
      }
      const resource = mcpResource(publicOrigin(req), readOnly, combined);
      if (fields.resource && fields.resource !== resource) return fail("This app asked for the wrong resource.");
      if (fields.scope && fields.scope !== scopeFor(readOnly, combined)) return fail(`The only scope is ${scopeFor(readOnly, combined)}.`);
      const ip = req.ip || "unknown";
      if (!rateLimit(`abbl-oauth${combined ? "-fitness-readonly" : readOnly ? "-readonly" : ""}:${ip}`, 8, 15 * 60 * 1000, now().getTime())) return fail("Too many tries. Wait a few minutes.");
      let user;
      if (readOnly) {
        const credential = field(req.body?.code).trim();
        const pat = /^abbl_pat_[A-Za-z0-9_-]{43}$/.test(credential) ? await store.apiTokenForHash(tokenHash(credential), now()) : null;
        user = pat?.kind === "pat" && pat.clientId === null ? await store.userById(pat.userId) : null;
        if (!user || user.disabled) return fail("That personal access token is not valid.");
        if (steadyStore) {
          const steadyCredential = field(req.body?.steady_code).trim();
          const proof = /^steady_pat_[A-Za-z0-9_-]{43}$/.test(steadyCredential) ? await steadyStore.apiTokenForHash(steadyTokenHash(steadyCredential), now()) : null;
          if (!proof || proof.kind !== "pat" || proof.clientId !== null) return fail("Both apps require valid personal access tokens.");
        }
      } else {
        try {
          user = await userFromCode(store, field(req.body?.code), readPersonName(req.body?.name, false), now());
        } catch (error) {
          if (error instanceof HttpError) return fail("That code is not valid.");
          throw error;
        }
      }
      const plain = newPrefixedToken(combined ? "fitness_ro_ac" : readOnly ? "abbl_ro_ac" : "abbl_ac");
      await store.saveAuthCode({
        codeHash: grantHash(plain, readOnly, combined),
        clientId: client.id,
        userId: user.id,
        redirectUri: fields.redirect_uri,
        codeChallenge: fields.code_challenge,
        expiresAt: new Date(now().getTime() + CODE_MS).toISOString(),
      });
      const target = new URL(fields.redirect_uri);
      target.searchParams.set("code", plain);
      target.searchParams.set("state", fields.state);
      // 303 explicitly changes the browser navigation to GET; never forward the PAT body.
      res.redirect(readOnly ? 303 : 302, target.toString());
    })().catch(next);
  });

  router.post("/token", (req, res, next) => {
    void (async () => {
      res.set("Cache-Control", "no-store");
      const client = await store.oauthClient(field(req.body?.client_id));
      if (!client || !matchesClient(client.id, readOnly, combined)) {
        res.status(400).json({ error: "invalid_client" });
        return;
      }
      if (readOnly && ((req.body?.scope && req.body.scope !== scopeFor(true, combined)) ||
          (req.body?.resource && req.body.resource !== mcpResource(publicOrigin(req), true, combined)))) {
        res.status(400).json({ error: "invalid_scope" });
        return;
      }
      const grant = field(req.body?.grant_type);
      if (grant === "authorization_code") {
        const clock = now();
        const codeHash = grantHash(field(req.body?.code), readOnly, combined);
        const code = await store.peekAuthCode(codeHash, clock);
        const verifier = field(req.body?.code_verifier);
        const redirect = field(req.body?.redirect_uri);
        const matches = code && code.clientId === client.id && code.redirectUri === redirect && /^[A-Za-z0-9._~-]{43,128}$/.test(verifier) && pkceEqual(pkceS256(verifier), code.codeChallenge);
        if (!code || !matches || !(await store.takeAuthCode(codeHash, clock))) {
          res.status(400).json({ error: "invalid_grant" });
          return;
        }
        if (readOnly) {
          const user = await store.userById(code.userId);
          if (!user || user.disabled) {
            res.status(400).json({ error: "invalid_grant" });
            return;
          }
        }
        const connectionId = randomUUID();
        await store.saveConnection({ id: connectionId, userId: code.userId, clientId: client.id, name: client.name, createdAt: now().toISOString(), revokedAt: null });
        res.json(await issueTokens(store, code.userId, client, connectionId, now(), readOnly, combined));
        return;
      }
      if (grant === "refresh_token") {
        const current = await store.takeRefreshToken(grantHash(field(req.body?.refresh_token), readOnly, combined), now());
        if (!current || current.clientId !== client.id) {
          res.status(400).json({ error: "invalid_grant" });
          return;
        }
        const user = await store.userById(current.userId);
        if (!user || user.disabled) {
          res.status(400).json({ error: "invalid_grant" });
          return;
        }
        await store.revokeAccessForConnection(user.id, current.connectionId);
        res.json(await issueTokens(store, user.id, client, current.connectionId, now(), readOnly, combined));
        return;
      }
      res.status(400).json({ error: "unsupported_grant_type" });
    })().catch(next);
  });

  return router;
}

export function sendOauthMetadata(req: Request, res: Response, kind: "resource" | "authorization", readOnly = false, combined = false): void {
  const metadata = oauthMetadata(req, readOnly, combined);
  res.json(kind === "resource" ? metadata.resource : metadata.authorization);
}
