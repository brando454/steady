import assert from "node:assert/strict";
import { createHash, randomBytes } from "node:crypto";
import { createServer } from "node:http";
import test from "node:test";
import express from "express";
import { MemoryAbblStore } from "../src/server/abbl/memory";
import { attachAbbl } from "../src/server/abbl/mount";
import type { AbblStore, NewMeal } from "../src/server/abbl/records";
import { newToken, tokenHash } from "../src/server/abbl/service";
import { HttpError } from "../src/server/util";

function listen(store: AbblStore, now: () => Date) {
  const app = express();
  // Match the production app's security policy, including form-action.
  app.use((_req, res, next) => {
    res.setHeader("Content-Security-Policy", "default-src 'self'; img-src 'self' data:; style-src 'self' 'unsafe-inline'; script-src 'self'; font-src 'self'; connect-src 'self'; manifest-src 'self'; worker-src 'self'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'");
    next();
  });
  app.use(express.json({ limit: "1mb" }));
  attachAbbl(app, { store, now });
  app.use((error: unknown, _req: express.Request, res: express.Response, _next: express.NextFunction) => {
    if (error instanceof HttpError) {
      res.status(error.status).json({ error: error.message });
      return;
    }
    res.status(500).json({ error: "Something went wrong" });
  });
  const server = createServer(app);
  return new Promise<{ base: string; close: () => Promise<void> }>((resolve) => {
    server.listen(0, "127.0.0.1", () => {
      const address = server.address();
      if (!address || typeof address === "string") throw new Error("no port");
      resolve({ base: `http://127.0.0.1:${address.port}`, close: () => new Promise((done) => server.close(() => done())) });
    });
  });
}

async function json(response: Response) {
  return { status: response.status, body: await response.json() as Record<string, unknown> };
}

function mcp(base: string, token: string, method: string, params?: unknown, readOnly = true) {
  return fetch(`${base}/api/abbl/${readOnly ? "mcp-readonly" : "mcp"}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json", Accept: "application/json, text/event-stream" },
    body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }),
  });
}
type ToolResult = { isError: boolean; structuredContent?: Record<string, unknown>; content: Array<{ text: string }> };
async function call(base: string, token: string, name: string, args: unknown = {}) {
  const response = await json(await mcp(base, token, "tools/call", { name, arguments: args }));
  assert.equal(response.status, 200);
  return response.body.result as ToolResult;
}

const redirect = "http://127.0.0.1/callback";
const chatgptRedirect = "https://chatgpt.com/connector/oauth/callback";
const totals = { kcal: 240, protein_g: 30, carbs_g: 20, fat_g: 5, fiber_g: 3 };
const fixture: NewMeal = {
  date: "2026-11-14", time: "12:00", meal: "lunch", note: null, name: "Synthetic lunch",
  source: { kind: "app", client: null }, deletedAt: null,
  items: [{ name: "Fixture", quantity: null, unit: null, grams: 100, source: "manual", edited: false, foodRef: null, nutrients: totals }],
};

async function exerciseReadOnly(store: AbblStore, start: string) {
  let clock = new Date(start);
  const now = () => clock;
  const server = await listen(store, now);
  const { base } = server;
  const endpoint = `${base}/api/abbl/mcp-readonly`;
  const oauth = `${base}/api/abbl/oauth-readonly`;
  const legacyOauth = `${base}/api/abbl/oauth`;
  try {
    const owner = await store.createUser({ name: "Read-only fixture owner", email: null, admin: false });
    const other = await store.createUser({ name: "Isolated fixture", email: null, admin: false });
    const session = newToken();
    await store.saveToken(owner.id, tokenHash(session));
    const sessionHeaders = { Authorization: `Bearer ${session}`, "Content-Type": "application/json" };
    const patResponse = await json(await fetch(`${base}/api/abbl/v1/tokens`, {
      method: "POST", headers: sessionHeaders, body: JSON.stringify({ name: "Fixture source token" }),
    }));
    assert.equal(patResponse.status, 201);
    const pat = (patResponse.body.token as { id: string; token: string }).token;
    const ownMeal = await store.insertMeal(owner.id, fixture);
    await store.insertMeal(other.id, { ...fixture, name: "Other user's private meal" });
    const deleted = await store.insertMeal(owner.id, { ...fixture, name: "Expired deleted fixture" });
    assert.equal(await store.deleteMeal(owner.id, deleted.id, new Date("2026-09-01T00:00:00Z")), true);
    await store.putTargets(owner.id, totals);
    const snapshot = await store.getMeal(owner.id, ownMeal.id);
    const marker = await json(await fetch(`${base}/api/abbl/v1/days/${fixture.date}/status`, {method:"PUT",headers:sessionHeaders,body:JSON.stringify({status:"complete"})}));
    assert.equal(marker.status,200);
    assert.equal(marker.body.status,"complete");
    await store.putLoggingStatus(other.id, fixture.date, "partial", now());
    assert.equal((await fetch(`${base}/api/abbl/v1/days/${fixture.date}/status`, {method:"PUT",headers:sessionHeaders,body:JSON.stringify({status:"invalid"})})).status,400);
    const history = await json(await fetch(`${base}/api/abbl/v1/meal-history?start=2026-11-13&end=2026-11-14`, {headers:sessionHeaders}));
    assert.deepEqual((history.body.meals as {id:string}[]).map(m=>m.id),[ownMeal.id]);
    assert.equal((await fetch(`${base}/api/abbl/v1/meal-history?start=2026-01-01&end=2026-11-14`, {headers:sessionHeaders})).status,400);

    const resource = await json(await fetch(`${base}/.well-known/oauth-protected-resource/api/abbl/mcp-readonly`));
    assert.equal(resource.status, 200);
    assert.equal(resource.body.resource, endpoint);
    assert.deepEqual(resource.body.authorization_servers, [oauth]);
    assert.deepEqual(resource.body.scopes_supported, ["meals.read"]);
    const metadata = await json(await fetch(`${base}/.well-known/oauth-authorization-server/api/abbl/oauth-readonly`));
    assert.equal(metadata.body.issuer, oauth);
    assert.equal(metadata.body.authorization_endpoint, `${oauth}/authorize`);
    assert.equal(metadata.body.token_endpoint, `${oauth}/token`);
    assert.deepEqual(metadata.body.scopes_supported, ["meals.read"]);
    const legacy = await json(await fetch(`${base}/.well-known/oauth-authorization-server`));
    assert.deepEqual(legacy.body.scopes_supported, ["meals"]);
    const anonymous = await mcp(base, "", "initialize");
    assert.equal(anonymous.status, 401);
    assert.match(anonymous.headers.get("www-authenticate") ?? "", /mcp-readonly/);
    assert.equal((await mcp(base, pat, "tools/list")).status, 401);
    assert.equal((await mcp(base, session, "tools/list")).status, 401);

    const register = async (origin: string) => json(await fetch(`${origin}/register`, {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ client_name: "Read-only CI fixture", redirect_uris: [redirect, chatgptRedirect], token_endpoint_auth_method: "none" }),
    }));
    const roReg = await register(oauth);
    assert.equal(roReg.status, 201);
    const client = roReg.body.client_id as string;
    const oldReg = await register(legacyOauth);
    assert.equal(oldReg.status, 201);
    const oldClient = oldReg.body.client_id as string;
    const verifier = randomBytes(32).toString("base64url");
    const challenge = createHash("sha256").update(verifier).digest("base64url");
    const fields = {
      client_id: client, redirect_uri: redirect, state: "state-1", code_challenge: challenge,
      code_challenge_method: "S256", resource: endpoint, scope: "meals.read",
    };
    const form = await fetch(`${oauth}/authorize?${new URLSearchParams(fields)}`);
    assert.equal(form.status, 200);
    assert.equal(form.headers.get("cache-control"), "no-store");
    const html = await form.text();
    assert.match(html, /Personal access token/);
    assert.match(html, /type="password"/);
    assert.match(html, /action="\/api\/abbl\/oauth-readonly\/authorize"/);
    assert.match(form.headers.get("content-security-policy") ?? "", /form-action 'self' http:\/\/127\.0\.0\.1;/);
    assert.match(form.headers.get("content-security-policy") ?? "", /frame-ancestors 'none'/);
    const chatgptForm = await fetch(`${oauth}/authorize?${new URLSearchParams({ ...fields, redirect_uri: chatgptRedirect })}`);
    assert.equal(chatgptForm.status, 200);
    assert.match(chatgptForm.headers.get("content-security-policy") ?? "", /form-action 'self' https:\/\/chatgpt\.com;/);
    const wrongRedirect = await fetch(`${oauth}/authorize?${new URLSearchParams({ ...fields, redirect_uri: "https://unregistered.invalid/callback" })}`);
    assert.equal(wrongRedirect.status, 400);
    assert.match(wrongRedirect.headers.get("content-security-policy") ?? "", /form-action 'self';/);
    const legacyForm = await fetch(`${legacyOauth}/authorize?${new URLSearchParams({ ...fields, client_id: oldClient })}`);
    assert.match(legacyForm.headers.get("content-security-policy") ?? "", /form-action 'self';/);
    assert.equal(html.includes(pat), false);
    const authorize = (changes: Record<string, string> = {}, origin = oauth) => fetch(`${origin}/authorize`, {
      method: "POST", redirect: "manual", headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ ...fields, code: pat, ...changes }),
    });
    assert.equal((await authorize({ scope: "meals" })).status, 400);
    assert.equal((await authorize({ client_id: oldClient })).status, 400);
    assert.equal((await authorize({}, legacyOauth)).status, 400);
    assert.equal((await authorize({ code: session })).status, 400);
    const invalidPat = await authorize({ code: "not-a-token" });
    assert.equal(invalidPat.status, 400);
    assert.match(invalidPat.headers.get("content-security-policy") ?? "", /form-action 'self' http:\/\/127\.0\.0\.1;/);
    const signed = await authorize();
    assert.equal(signed.status, 303);
    const location = new URL(signed.headers.get("location")!);
    assert.equal(location.searchParams.get("state"), fields.state);
    assert.equal(location.toString().includes(pat), false);
    const code = location.searchParams.get("code")!;
    const exchange = (changes: Record<string, string> = {}, origin = oauth) => fetchToken(origin, {
      grant_type: "authorization_code", client_id: client, redirect_uri: redirect, code, code_verifier: verifier, ...changes,
    }).then(json);
    function fetchToken(origin: string, body: Record<string, string>): Promise<Response> {
      return fetch(`${origin}/token`, { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body: new URLSearchParams(body) });
    }

    // The OAuth exchange helpers use separate route and hash namespaces.
    assert.equal(await store.peekAuthCode(tokenHash(code), now()), null);
    assert.equal((await exchange({}, legacyOauth)).status, 400);
    assert.equal((await exchange({ client_id: oldClient }, legacyOauth)).status, 400);
    assert.equal((await exchange({ code_verifier: "a".repeat(43) })).status, 400);
    assert.equal((await exchange({ scope: "meals" })).status, 400);
    const grant = await exchange();
    assert.equal(grant.status, 200);
    assert.equal(grant.body.scope, "meals.read");
    assert.equal((await exchange()).status, 400);
    const access = grant.body.access_token as string;
    const refresh = grant.body.refresh_token as string;
    assert.equal(await store.apiTokenForHash(tokenHash(access), now()), null);
    assert.equal(await store.takeRefreshToken(tokenHash(refresh), now()), null);
    assert.equal((await mcp(base, access, "tools/list", undefined, false)).status, 401);
    assert.equal((await fetch(`${base}/api/abbl/v1/connections`, { headers: { Authorization: `Bearer ${access}` } })).status, 401);

    const initialized = await json(await mcp(base, access, "initialize", { protocolVersion: "2025-11-25" }));
    assert.equal(initialized.status, 200);
    const listed = await json(await mcp(base, access, "tools/list"));
    const tools = (listed.body.result as { tools: Array<{ name: string; annotations: { readOnlyHint: boolean } }> }).tools;
    assert.deepEqual(tools.map(t => t.name), ["list_meals", "get_totals", "get_targets", "get_weekly_summary"]);
    assert.ok(tools.every(t => t.annotations.readOnlyHint));
    const day = await call(base, access, "list_meals", { date: fixture.date, userId: other.id });
    assert.equal(day.isError, false);
    const meals = day.structuredContent?.meals as Array<{ id: string; name: string }>;
    assert.deepEqual(meals.map(m => m.id), [ownMeal.id]);
    const range = await call(base, access, "get_totals", { start: "2026-11-13", end: "2026-11-14" });
    assert.equal((range.structuredContent?.totals as { protein_g: number }).protein_g, totals.protein_g);
    const weekly = await call(base, access, "get_weekly_summary", {start:"2026-11-13"});
    assert.equal(weekly.isError,false);
    const weekDays = weekly.structuredContent?.days as {date:string;loggingStatus:string;mealCount:number;totals:unknown}[];
    assert.equal(weekDays.length,7);
    assert.deepEqual(weekDays[0], {date:"2026-11-13", loggingStatus:"unmarked", statusUpdatedAt:null, mealCount:0, totals:null});
    assert.equal(weekDays[1].loggingStatus,"complete");
    assert.equal(weekDays[1].mealCount,1);
    assert.equal(weekly.structuredContent?.daysWithEntries,1);
    assert.equal(weekly.structuredContent?.reportedCompleteDays,1);
    assert.equal((await fetch(`${base}/api/abbl/v1/days/${fixture.date}/status`, {method:"PUT", headers:{Authorization:`Bearer ${access}`,"Content-Type":"application/json"},body:JSON.stringify({status:"partial"})})).status,401);
    assert.equal((await store.listLoggingStatuses(owner.id,fixture.date,fixture.date))[0].status,"complete");
    const targets = await call(base, access, "get_targets");
    assert.equal((targets.structuredContent?.targets as { protein_g: number }).protein_g, totals.protein_g);
    for (const name of ["log_meal", "edit_meal", "delete_meal", "restore_meal", "unknown"]) {
      const denied = await call(base, access, name, { id: ownMeal.id, date: fixture.date, totals });
      assert.equal(denied.isError, true, name);
      assert.match(denied.content[0].text, /read-only/i);
    }
    assert.deepEqual(await store.getMeal(owner.id, ownMeal.id), snapshot);
    assert.equal((await store.listMeals(owner.id, fixture.date)).length, 1);
    assert.equal((await store.listMeals(other.id, fixture.date)).length, 1);
    assert.ok(await store.getMeal(owner.id, deleted.id), "read-only calls must not purge expired deleted meals");
    assert.equal((await store.listAudits(owner.id)).length, 0);

    function refreshAt(origin: string, clientId: string, changes: Record<string, string> = {}) {
      return fetchToken(origin, { grant_type: "refresh_token", client_id: clientId, refresh_token: refresh, ...changes }).then(json);
    }
    assert.equal((await refreshAt(legacyOauth, client)).status, 400);
    assert.equal((await refreshAt(legacyOauth, oldClient)).status, 400);
    assert.equal((await refreshAt(oauth, client, { scope: "meals" })).status, 400);
    clock = new Date(clock.getTime() + 61 * 60 * 1000);
    assert.equal((await mcp(base, access, "tools/list")).status, 401);
    const rotated = await refreshAt(oauth, client);
    assert.equal(rotated.status, 200);
    assert.equal(rotated.body.scope, "meals.read");
    assert.equal((await refreshAt(oauth, client)).status, 400);
    const fresh = rotated.body.access_token as string;
    assert.equal((await mcp(base, fresh, "tools/list", undefined, false)).status, 401);
    assert.equal((await mcp(base, fresh, "tools/list")).status, 200);
    const credentials = await store.listCredentials(owner.id);
    const connection = credentials.connections.find(x => x.name === "Read-only CI fixture");
    assert.ok(connection);
    assert.equal(await store.revokeCredential(owner.id, connection.id), true);
    assert.equal((await mcp(base, fresh, "tools/list")).status, 401);
    const revRefresh = await refreshAt(oauth, client, { refresh_token: rotated.body.refresh_token as string });
    assert.equal(revRefresh.status, 400);

    // Existing PAT keeps its original API; new authentication cannot expand it.
    const full = await json(await mcp(base, pat, "tools/list", undefined, false));
    assert.equal(full.status, 200);
    assert.equal((full.body.result as { tools: unknown[] }).tools.length, 6);
    await store.disableUser(owner.id);
    assert.equal((await authorize()).status, 400);
  } finally {
    await server.close();
  }
}

test("read-only MCP enforces isolated OAuth, denies all writes and skips cleanup (memory)", async () => {
  await exerciseReadOnly(new MemoryAbblStore(), "2026-11-22T18:00:00.000Z");
});

const isolated = process.env.DATABASE_URL === "postgres://postgres:test@127.0.0.1:5432/steady_ci";
test("read-only MCP enforces the same gates on disposable PostgreSQL", { skip: !isolated }, async () => {
  const { pool } = await import("../src/server/db");
  try {
    const { PgAbblStore } = await import("../src/server/abbl/pg");
    await exerciseReadOnly(new PgAbblStore(), "2026-11-24T18:00:00.000Z");
  } finally {
    await pool.end();
  }
});
