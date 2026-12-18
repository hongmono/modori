// The production build in Cloudflare's local runtime, with Google and Apple replaced by fakes.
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
const apple = generateKeyPairSync("ec", { namedCurve: "P-256" });
const APNS = { key: apple.privateKey.export({ type: "pkcs8", format: "pem" }) as string, id: "FAKEKEY123", team: "FAKETEAM45" };

const server = createTestHarness({
  workers: [{
    configPath: "./wrangler.jsonc",
    prebuiltWorkerDir: "./.build",
    vars: { BACKUP: "off" },
    secrets: {
      SEAL_KEY, FCM_SERVICE_ACCOUNT: JSON.stringify(account),
      APNS_KEY: APNS.key, APNS_KEY_ID: APNS.id, APNS_TEAM_ID: APNS.team,
    },
  }],
});

// Fake Google. The harness sends the Worker's outgoing requests through this process's fetch.
type Sent = { authorization: string | null; body: any };
let sent: Sent[] = [];
let signIns = 0;
let reply: () => Response = () => Response.json({ name: "projects/fake-project/messages/1" });
const fcmError = (status: number, detail: object) =>
  () => Response.json({ error: { code: status, details: [detail] } }, { status });
// Fake APNs. Its answers are a status and Apple's JSON reason.
type Pushed = { host: string; path: string; headers: Record<string, string>; body: any };
let pushed: Pushed[] = [];
let apns: () => Response = () => new Response(null, { status: 200 });
const appleError = (status: number, reason: string) => () => Response.json({ reason }, { status });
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
  if (url.hostname === "api.push.apple.com" || url.hostname === "api.sandbox.push.apple.com") {
    pushed.push({ host: url.hostname, path: url.pathname, headers: Object.fromEntries(request.headers), body: await request.json() });
    return apns();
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
  pushed = [];
  apns = () => new Response(null, { status: 200 });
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
  for (const path of ["/v1/wake", "/v1/wake/hello", "/v1/wake/constructor", "/v1/wake/message/hello", "/v1/revoke/hello", "/v1/register/iphone", "/v1/register/ios/sandbox", "/", "/v2/wake/message"]) {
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
  // The same for an iPhone.
  const device = hex();
  const iphone = await registerIos(device);
  apns = appleError(500, "InternalServerError");
  await post("/v1/wake/message", iphone);
  const after = JSON.stringify(server.getLogs());
  assert.ok(after.includes("apns 500"));
  const appleInner = APNS.key.split("\n")[1];
  for (const secret of [device, iphone, appleInner, "bearer "]) assert.ok(!after.includes(secret));
  const config = readFileSync("wrangler.jsonc", "utf8");
  assert.match(config, /"observability": \{ "enabled": false \}/);
});

// iPhones. The token is hex, and Apple gets it in the path of an HTTP/2 request.
const hex = (bytes = 32) => randomBytes(bytes).toString("hex");
async function registerIos(body: string) {
  const response = await post("/v1/register/ios", body, `198.51.100.${nextIp++}`);
  assert.equal(response.status, 201);
  return response.text();
}
/** Checks the JWT the way Apple does, and returns its claims. */
function bearer(header: string) {
  const [scheme, jwt] = header.split(" ");
  assert.equal(scheme, "bearer");
  const [head, claim, signature] = jwt.split(".");
  assert.ok(verify("sha256", Buffer.from(head + "." + claim), { key: apple.publicKey, dsaEncoding: "ieee-p1363" }, Buffer.from(signature, "base64url")));
  return { head: JSON.parse(Buffer.from(head, "base64url").toString()), claim: JSON.parse(Buffer.from(claim, "base64url").toString()) };
}

test("an iPhone registers, and each wake is one constant push to Apple", async () => {
  const device = hex();
  const handle = await registerIos(device.toUpperCase());
  assert.ok(!handle.toLowerCase().includes(device));
  const start = Math.floor(Date.now() / 1000);
  for (const signal of ["message", "reads", "widgets"]) assert.equal((await post(`/v1/wake/${signal}`, handle)).status, 204);
  assert.deepEqual(sent, [], "Google hears nothing");
  assert.ok(pushed.every((p) => p.host === "api.push.apple.com" && p.path === `/3/device/${device}`));
  const [message, reads, widgets] = pushed;
  assert.deepEqual(message.body, { aps: { alert: { body: "새 소식이 있어요" }, sound: "default", "mutable-content": 1 }, messageId: "1" });
  assert.deepEqual(reads.body, { aps: { "content-available": 1 }, syncReads: "1" });
  assert.deepEqual(widgets.body, { aps: { "content-available": 1 }, syncWidgets: "1" });
  const pick = ({ headers }: Pushed) => [headers["apns-topic"], headers["apns-push-type"], headers["apns-priority"]];
  assert.deepEqual(pushed.map(pick), [
    ["net.modori.assistant", "alert", "10"], ["net.modori.assistant", "background", "5"], ["net.modori.assistant", "background", "5"],
  ]);
  const keep = Number(message.headers["apns-expiration"]) - start;
  assert.ok(keep >= 86_390 && keep <= 86_410, String(keep));
  assert.deepEqual([reads.headers["apns-expiration"], widgets.headers["apns-expiration"]], ["0", "0"]);
  // One signed token, reused, with the key id and team.
  assert.equal(new Set(pushed.map((p) => p.headers.authorization)).size, 1);
  const { head, claim } = bearer(message.headers.authorization);
  assert.deepEqual(head, { alg: "ES256", kid: APNS.id });
  assert.equal(claim.iss, APNS.team);
  assert.ok(Math.abs(claim.iat - start) < 60);
  // Nothing from the hub reaches Apple.
  assert.equal((await post("/v1/wake/message", handle, "192.0.2.1", { "x-title": "hello" })).status, 204);
  assert.ok(!JSON.stringify(pushed).includes("hello"));
});

test("a build from Xcode registers with sandbox: and is pushed through Apple's sandbox", async () => {
  const device = hex();
  const handle = await registerIos("sandbox:" + device);
  assert.equal((await post("/v1/wake/reads", handle)).status, 204);
  assert.deepEqual(pushed.map((p) => [p.host, p.path]), [["api.sandbox.push.apple.com", `/3/device/${device}`]]);
  // The flag lives in the seal: a handle cannot be moved to the other host.
  const keys = await deriveKeys(SEAL_KEY);
  const production = await seal(keys, { platform: "ios", token: device, sandbox: false, generation: 0, issued: today(Date.now()) });
  assert.equal((await post("/v1/wake/reads", production)).status, 204);
  assert.equal(pushed[1].host, "api.push.apple.com");
});

test("an iPhone registration refuses what cannot be a device token", async () => {
  for (const bad of ["", hex(16), hex() + "a", hex() + "zz", "sandbox:", "sandbox:" + hex(16), "SANDBOX:" + hex(), "production:" + hex(),
    hex() + " ", " " + hex(), "fake:" + randomBytes(80).toString("base64url"), hex(600)]) {
    assert.equal((await post("/v1/register/ios", bad, `203.0.113.${nextIp++}`)).status, 400, bad.slice(0, 20));
  }
  assert.equal((await post("/v1/register/ios", hex(100), `203.0.113.${nextIp++}`)).status, 201, "longer tokens are fine");
  // The same ten a minute as Android, in one count.
  const statuses = [];
  for (let i = 1; i <= 25; i++) {
    const path = i % 2 ? "/v1/register/ios" : "/v1/register/android";
    statuses.push((await post(path, i % 2 ? hex() : token(), `2001:db8:0:9::${i.toString(16)}`)).status);
  }
  assert.ok(statuses.includes(429) && statuses.filter((s) => s === 201).length <= 20, statuses.join());
});

test("an iPhone has the same daily limit, revocation and expiry as Android", async () => {
  const device = hex();
  const [first, second] = [await registerIos(device), await registerIos(device)];
  let ok = 0;
  for (let i = 0; i < LIMITS.quiet + 3; i++) if ((await post("/v1/wake/widgets", i % 2 ? first : second)).status === 204) ok++;
  assert.equal(ok, LIMITS.quiet);
  assert.equal((await post("/v1/wake/reads", await registerIos(device))).status, 429, "registering again does not raise it");
  assert.equal((await post("/v1/wake/message", first)).status, 204, "messages are counted apart");
  assert.equal((await post("/v1/revoke", second)).status, 204);
  assert.equal((await post("/v1/wake/message", first)).status, 410);
  assert.equal((await post("/v1/wake/message", await registerIos(device))).status, 204);
  const keys = await deriveKeys(SEAL_KEY);
  const old = await seal(keys, { platform: "ios", token: hex(), sandbox: false, generation: 0, issued: today(Date.now()) - LIFE_DAYS - 1 });
  assert.equal((await post("/v1/wake/message", old)).status, 410);
  assert.equal(pushed.length, LIMITS.quiet + 2);
});

test("Apple's answers: a dead token is gone, everything else keeps the handle", async () => {
  const handle = await registerIos(hex());
  for (const answer of [appleError(410, "Unregistered"), appleError(400, "BadDeviceToken"), appleError(400, "DeviceTokenNotForTopic")]) {
    apns = answer;
    assert.equal((await post("/v1/wake/message", handle)).status, 410);
  }
  for (const answer of [
    appleError(400, "BadTopic"), appleError(400, "PayloadTooLarge"), appleError(403, "BadCertificate"), appleError(404, "BadPath"),
    appleError(413, "PayloadTooLarge"), appleError(429, "TooManyRequests"), appleError(500, "InternalServerError"),
    appleError(503, "ServiceUnavailable"), () => new Response("<html>", { status: 502 }), () => new Response(null, { status: 400 }),
  ]) {
    apns = answer;
    const response = await post("/v1/wake/message", handle);
    assert.deepEqual([response.status, response.headers.get("retry-after")], [503, "60"]);
  }
});

// Last, because the refused token stays refused in the Worker's memory for 20 minutes.
test("a refused Apple sign-in fails without costing the handle, and is not replaced too soon", async () => {
  const handle = await registerIos(hex());
  apns = appleError(403, "InvalidProviderToken");
  assert.equal((await post("/v1/wake/message", handle)).status, 503);
  apns = () => new Response(null, { status: 200 });
  assert.equal((await post("/v1/wake/message", handle)).status, 503);
  assert.equal(pushed.length, 1, "Apple is not asked again with the same token, and a new one would come too soon");
  assert.equal((await post("/v1/wake/message", await register())).status, 204, "Android does not mind");
  assert.ok(JSON.stringify(server.getLogs()).includes("apns-token 403"));
});
