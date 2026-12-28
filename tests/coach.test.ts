import test from "node:test";
import assert from "node:assert/strict";
import { coachReply } from "../src/server/coach";
import { signSession } from "../src/server/auth";

const body = { approved: true, question: "Review my week", context: "2 logged sets", extra: "excluded" };
const env = { AI_API_KEY: "fixture" };
test("Coach requires explicit review and limits input", async () => {
  for (const bad of [{approved:false}, {question:" "}, {question:"x".repeat(2001)}, {context:"x".repeat(8001)}])
    await assert.rejects(coachReply({...body,...bad}, fetch, env), {status:400});
  await assert.rejects(coachReply(body, fetch, {}), {status:503});
});
test("Coach sends only reviewed content and redacts upstream failures", async () => {
  const answer = await coachReply(body, async (_, options) => {
    const request = JSON.parse(String(options?.body));
    assert.equal(request.store, false);
    assert.deepEqual(JSON.parse(request.messages[1].content), {records: body.context, question: body.question});
    return Response.json({choices:[{message:{content:"Two sets"}}]});
  }, env);
  assert.equal(answer.reply,"Two sets");
  await assert.rejects(coachReply(body,async()=>{throw Error("sensitive")},env),{status:502,message:/could not reply/});
  await assert.rejects(coachReply(body,async()=>Response.json({}),env),{status:502});
});
test("Coach route rejects anonymous and invalid sessions before calling AI", async () => {
  process.env.DATABASE_URL ||= "postgres://localhost/steady_fixture";
  const {createApp} = await import("../src/server/app");
  const server = createApp("fixture").listen(0,"127.0.0.1");
  try {
    await new Promise<void>(resolve=>server.once("listening",resolve));
    const address = server.address();
    assert.ok(address && typeof address !== "string");
    for (const token of ["","invalid",signSession("fixture")]) {
      const response: Response = await fetch("http://127.0.0.1:"+address.port+"/api/coach", {
        method:"POST",headers:{"Content-Type":"application/json",Authorization:"Bearer "+token},body:"{}"
      });
      assert.equal(response.status, token.length>10?400:401);
    }
  } finally { server.close(); }
});
