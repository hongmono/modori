// The production build in Cloudflare's local runtime, with Google replaced by a fake.
import assert from "node:assert/strict";
import { generateKeyPairSync, randomBytes, verify } from "node:crypto";
import { readFileSync } from "node:fs";
import { after, before, beforeEach, test } from "node:test";
import { createTestHarness } from "wrangler";
import { deriveKeys, LIFE_DAYS, seal, today } from "../src/handle.ts";
import { LIMITS } from "../src/quota.ts";

const { publicKey, privateKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
const account = {
  project_id: "fake-project",
  client_email: "relay@fake.invalid",
  private_key: privateKey.export({ type: "pkcs8", format: "pem" }) as string,
};
const SEAL_KEY = randomBytes(32).toString("base64");
const ACCESS = "fake-access-" + randomBytes(8).toString("hex");

const server = createTestHarness({
  workers: [{
    configPath: "./wrangler.jsonc",
    prebuiltWorkerDir: "./.build",
    vars: { BACKUP: "off" },
    secrets: { SEAL_KEY, FCM_SERVICE_ACCOUNT: JSON.stringify(account) },
  }],
});

// Fake Google. The harness sends the Worker's outgoing requests through this process's fetch.
type Sent = { authorization: string | null; body: any };
let sent: Sent[] = [];
let signIns = 0;
let reply: () => Response = () => Response.json({ name: "projects/fake-project/messages/1" });
const fcmError = (status: number, detail: object) =>
  () => Response.json({ error: { code: status, details: [detail] } }, { status });
const real = globalThis.fetch;
globalThis.fetch = async (input, init) => {
  const request = new Request(input as RequestInfo, init);
  const url = new URL(request.url);
  if (url.hostname === "oauth2.googleapis.com") {
    signIns++;
    const form = new URLSearchParams(await request.text());
    const [head, claim, signature] = form.get("assertion")!.split(".");
    assert.ok(verify("sha256", Buffer.from(head + "." + claim), publicKey, Buffer.from(signature, "base64url")));
    const { iss, scope, aud, iat, exp } = JSON.parse(Buffer.from(claim, "base64url").toString());
    assert.deepEqual([iss, scope, aud, exp - iat], [
      account.client_email, "https://www.googleapis.com/auth/firebase.messaging", "https://oauth2.googleapis.com/token", 3600,
    ]);
    return Response.json({ access_token: ACCESS, expires_in: 3599 });
  }
  if (url.hostname === "fcm.googleapis.com") {
    assert.equal(url.pathname, "/v1/projects/fake-project/messages:send");
    sent.push({ authorization: request.headers.get("authorization"), body: await request.json() });
    return reply();
  }
  if (url.hostname === "127.0.0.1" || url.hostname === "localhost") return real(input, init);
  throw new Error("unexpected request to " + url.hostname);
};

const worker = () => server.getWorker<any>();
const post = (path: string, body: string, ip = "192.0.2.1", extra: Record<string, string> = {}) =>
  worker().fetch(path, { method: "POST", body, headers: { "cf-connecting-ip": ip, ...extra } });
const token = () => "fake:" + randomBytes(80).toString("base64url");
let nextIp = 1;
async function register(t = token()) {
  const response = await post("/v1/register/android", t, `198.51.100.${nextIp++}`);
  assert.equal(response.status, 201);
  return response.text();
}

before(() => server.listen());
after(() => server.close());
beforeEach(() => {
  sent = [];
  reply = () => Response.json({ name: "projects/fake-project/messages/1" });
});

test("register, then wake: Google gets the token and a constant, nothing else", async () => {
  const t = token();
  const handle = await register(t);
  assert.ok(!handle.includes(t));
  for (const signal of ["message", "reads", "widgets"]) assert.equal((await post(`/v1/wake/${signal}`, handle)).status, 204);
  assert.deepEqual(sent.map((s) => s.body), [
    { message: { token: t, android: { priority: "high" }, data: { messageId: "1" } } },
    { message: { token: t, android: { priority: "normal" }, data: { syncReads: "1" } } },
    { message: { token: t, android: { priority: "normal" }, data: { syncWidgets: "1" } } },
  ]);
  assert.ok(sent.every((s) => s.authorization === `Bearer ${ACCESS}`));
  assert.equal(signIns, 1, "the Google sign-in is reused");
});

test("a request carrying anything besides the handle is refused", async () => {
  const handle = await register();
  for (const body of [
    handle + "\nhello", handle + " ", handle + "hello", "hello" + handle, "hello", "",
    JSON.stringify({ handle }), JSON.stringify({ handle, title: "hello" }), `handle=${handle}&text=hello`, handle + "A".repeat(5000),
  ]) assert.equal((await post("/v1/wake/message", body)).status, 400, body.slice(-30));
  assert.equal((await post("/v1/wake/message?text=hello", handle)).status, 400);
  for (const path of ["/v1/wake", "/v1/wake/hello", "/v1/wake/constructor", "/v1/wake/message/hello", "/v1/revoke/hello", "/v1/register/ios", "/", "/v2/wake/message"]) {
    assert.equal((await post(path, handle)).status, 404, path);
  }
  assert.equal((await worker().fetch("/v1/wake/message")).status, 405);
  assert.deepEqual(sent, []);
  // A header reaches the relay like any other request, but never Google.
  assert.equal((await post("/v1/wake/message", handle, "192.0.2.1", { "x-title": "hello" })).status, 204);
  assert.ok(!JSON.stringify(sent).includes("hello"));
});

test("a tampered, foreign or expired handle is refused", async () => {
  const handle = await register();
  const middle = handle.length >> 1;
  const changed = handle.slice(0, middle) + (handle[middle] === "A" ? "B" : "A") + handle.slice(middle + 1);
  assert.equal((await post("/v1/wake/message", changed)).status, 400);
  const phone = { platform: "android", token: token(), generation: 0, issued: today(Date.now()) } as const;
  const foreign = await seal(await deriveKeys(randomBytes(32).toString("base64")), phone);
  assert.equal((await post("/v1/wake/message", foreign)).status, 400);
  const keys = await deriveKeys(SEAL_KEY);
  const age = async (days: number) => (await post("/v1/wake/message", await seal(keys, { ...phone, issued: phone.issued - days }))).status;
  assert.equal(await age(LIFE_DAYS), 204);
  assert.equal(await age(LIFE_DAYS + 1), 410);
  assert.equal(sent.length, 1);
});

test("the daily limit belongs to the phone, holds under parallel requests and spares other phones", async () => {
  const t = token();
  const [first, second] = [await register(t), await register(t)];
  assert.notEqual(first, second);
  let statuses: number[] = [];
  for (let i = 0; i < LIMITS.loud + 20; i += 20) {
    statuses = statuses.concat(await Promise.all(
      Array.from({ length: 20 }, async (_, n) => (await post("/v1/wake/message", n % 2 ? first : second)).status)));
  }
  assert.equal(statuses.filter((s) => s === 204).length, LIMITS.loud);
  assert.equal(statuses.filter((s) => s === 429).length, 20);
  assert.equal(sent.length, LIMITS.loud);
  const refused = await post("/v1/wake/message", await register(t));
  const wait = Number(refused.headers.get("retry-after"));
  assert.ok(refused.status === 429 && wait > 0 && wait <= 86400);
  assert.equal((await post("/v1/wake/reads", first)).status, 204, "quiet signals are counted apart");
  assert.equal((await post("/v1/wake/message", await register())).status, 204);
});

test("revoking ends every handle of the phone until it registers again", async () => {
  const t = token();
  const [old, current] = [await register(t), await register(t)];
  assert.equal((await post("/v1/revoke", current)).status, 204);
  for (const handle of [old, current]) {
    assert.equal((await post("/v1/wake/message", handle)).status, 410);
    assert.equal((await post("/v1/revoke", handle)).status, 410);
  }
  assert.equal((await post("/v1/wake/message", await register(t))).status, 204);
  assert.equal((await post("/v1/wake/message", old)).status, 410);
  assert.equal(sent.length, 1);
});

test("a refreshed token gets a new handle and the dead one reports gone", async () => {
  const handle = await register();
  const dead = [
    fcmError(404, { errorCode: "UNREGISTERED" }),
    fcmError(403, { errorCode: "SENDER_ID_MISMATCH" }),
    fcmError(400, { fieldViolations: [{ field: "message.token" }] }),
  ];
  for (const answer of dead) {
    reply = answer;
    assert.equal((await post("/v1/wake/message", handle)).status, 410);
  }
});

test("a problem at Google or in the relay's own setup never costs a hub its handle", async () => {
  const handle = await register();
  for (const answer of [
    fcmError(404, {}), fcmError(403, { reason: "SERVICE_DISABLED" }), fcmError(400, { fieldViolations: [{ field: "message.data" }] }),
    fcmError(429, { errorCode: "QUOTA_EXCEEDED" }), fcmError(503, { errorCode: "UNAVAILABLE" }), () => new Response("<html>", { status: 500 }),
  ]) {
    reply = answer;
    const response = await post("/v1/wake/message", handle);
    assert.deepEqual([response.status, response.headers.get("retry-after")], [503, "60"]);
  }
  // A refused sign-in is thrown away, and the next wake signs in again.
  const before = signIns;
  reply = fcmError(401, {});
  assert.equal((await post("/v1/wake/message", handle)).status, 503);
  reply = () => Response.json({});
  assert.equal((await post("/v1/wake/message", handle)).status, 204);
  assert.equal(signIns, before + 1);
});

test("registration refuses what cannot be a token and slows one network down", async () => {
  for (const bad of ["", "short", token() + " hello", "안녕하세요".repeat(10), "a".repeat(1025)]) {
    assert.equal((await post("/v1/register/android", bad, `203.0.113.${nextIp++}`)).status, 400);
  }
  // Ten a minute. Addresses in one IPv6 /64 count together.
  const statuses = [];
  for (let i = 1; i <= 25; i++) statuses.push((await post("/v1/register/android", token(), `2001:db8:0:7::${i.toString(16)}`)).status);
  // A minute boundary can pass in the middle of the loop.
  assert.ok(statuses.includes(429) && statuses.filter((s) => s === 201).length <= 20, statuses.join());
  assert.equal((await post("/v1/register/android", token(), "2001:db8:0:8::1")).status, 201);
});

test("registration stores nothing, and logs and files never hold a secret", async () => {
  // The harness marks every object it has seen with a table of its own. The relay's data sits in _cf_KV.
  const stored = async () => {
    let n = 0;
    for (const id of await worker().listDurableObjectIds("PHONES")) {
      const storage = await worker().getDurableObjectStorage("PHONES", { id });
      n += (await storage.exec("SELECT name FROM sqlite_master WHERE name = '_cf_KV'")).length;
    }
    return n;
  };
  const before = await stored();
  const t = token();
  const handle = await register(t);
  assert.equal(await stored(), before);
  await post("/v1/wake/message", handle);
  assert.equal(await stored(), before + 1);
  reply = fcmError(500, {});
  await post("/v1/wake/message", handle);
  const logs = JSON.stringify(server.getLogs());
  assert.ok(logs.includes("send 500"), "failures are visible to the operator");
  const inner = account.private_key.split("\n")[1];
  for (const secret of [t, "fake:", handle, SEAL_KEY, ACCESS, inner, account.client_email, "192.0.2.1"]) assert.ok(!logs.includes(secret));
  const config = readFileSync("wrangler.jsonc", "utf8");
  assert.match(config, /"observability": \{ "enabled": false \}/);
});
