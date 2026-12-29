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

test("Coach keeps the prior offer separate from the current question and calendar", async () => {
  const records = "Today Sunday\nQueue Thursday todo\nTomorrow Monday";
  const question = "What do you have in mind?";
  const prior = "Try a warm-up.\nUse the first lift.";
  const context = records + "\nRecent chat\nMe: Tomorrow?\nCoach: " + prior;
  await coachReply({approved:true,context,question}, async (_, options) => {
    const {messages} = JSON.parse(String(options?.body));
    assert.deepEqual(messages.map((m:{role:string})=>m.role), ["system","user","assistant","user"]);
    assert.equal(messages[2].content, prior);
    assert.deepEqual(JSON.parse(messages[3].content), {records,question});
    assert.match(messages[0].content, /weekday template/);
    return Response.json({choices:[{message:{content:"Example"}}]});
  }, env);
});

test("Removing context leaves only the current question", async () => {
  await coachReply({...body,context:""}, async (_, options) => {
    const {messages} = JSON.parse(String(options?.body));
    assert.equal(messages.length,2);
    assert.deepEqual(JSON.parse(messages[1].content),{records:"",question:body.question});
    return Response.json({choices:[{message:{content:"Example"}}]});
  },env);
});
test("Coach receives serving facts and must address both the pending action and advice", async () => {
  const question = "Log my berry bowl and suggest dinner";
  const context = "Saved serving: berry bowl, 280 kcal, 18 g protein. Draft available in Eat.";
  await coachReply({...body,question,context}, async (_, options) => {
    const {messages, tools} = JSON.parse(String(options?.body));
    assert.equal(tools, undefined);
    assert.deepEqual(JSON.parse(messages[1].content), {records:context,question});
    for (const rule of ["every part","nothing has been saved","matching saved serving","incomplete logs"]) {
      assert.ok(messages[0].content.includes(rule));
    }
    return Response.json({choices:[{message:{content:"Ready for review."}}]});
  },env);
});

test("Coach model override is isolated and defaults to the existing model", async () => {
  for (const [override, expected] of [[" coach-test ", "coach-test"], [" ", "shared-test"]]) {
    const reply = await coachReply(body, async (_, options) => {
      const request = JSON.parse(String(options?.body));
      assert.equal(request.model, expected);
      assert.equal(request.store, false);
      for (const rule of ["actual logged sets", "reported outcome", "different equipment", "user correction"]) {
        assert.ok(request.messages[0].content.includes(rule));
      }
      return Response.json({choices:[{message:{content:"Try one rep."}}]});
    }, {...env, AI_MODEL:"shared-test", COACH_MODEL:override});
    assert.equal(reply.reply,"Try one rep.");
  }
});
