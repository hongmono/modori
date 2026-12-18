// iPhones on a relay without Apple's key, the signed token over time, and the backup's HTTP/2.
import assert from "node:assert/strict";
import { generateKeyPairSync, randomBytes, verify } from "node:crypto";
import { createServer, type Http2Session, type ServerHttp2Stream } from "node:http2";
import type { AddressInfo } from "node:net";
import { after, before, mock, test } from "node:test";
import { createTestHarness } from "wrangler";
import { type Apple, forgetToken, type Post, sendApple } from "../src/apns.ts";
import { Failure } from "../src/fcm.ts";
import { deriveKeys, seal, today } from "../src/handle.ts";
import { viaHttp2 } from "../src/server.ts";

const { privateKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
const SEAL_KEY = randomBytes(32).toString("base64");
const ec = generateKeyPairSync("ec", { namedCurve: "P-256" });
const apple: Apple = { key: ec.privateKey.export({ type: "pkcs8", format: "pem" }) as string, keyId: "FAKEKEY123", team: "FAKETEAM45", topic: "net.modori.assistant" };

// Only a key id: as good as nothing.
const server = createTestHarness({
  workers: [{
    configPath: "./wrangler.jsonc", prebuiltWorkerDir: "./.build", vars: { BACKUP: "off" },
    secrets: {
      SEAL_KEY, APNS_KEY_ID: "FAKEKEY123",
      FCM_SERVICE_ACCOUNT: JSON.stringify({
        project_id: "fake-project", client_email: "relay@fake.invalid", private_key: privateKey.export({ type: "pkcs8", format: "pem" }),
      }),
    },
  }],
});
let google = 0;
let asked: string[] = [];
const real = globalThis.fetch;
globalThis.fetch = async (input, init) => {
  const url = new URL(new Request(input as RequestInfo, init).url);
  asked.push(url.hostname);
  if (url.hostname === "oauth2.googleapis.com") return Response.json({ access_token: "fake", expires_in: 3599 });
  if (url.hostname === "fcm.googleapis.com") return google++, Response.json({ name: "fake" });
  if (url.hostname === "127.0.0.1" || url.hostname === "localhost") return real(input, init);
  throw new Error("unexpected request to " + url.hostname);
};
before(() => server.listen());
after(() => server.close());
const post = (path: string, body: string) =>
  server.getWorker<any>().fetch(path, { method: "POST", body, headers: { "cf-connecting-ip": "192.0.2." + (1 + (google % 200)) } });

test("without Apple's key the relay serves Android and turns only iPhones away", async () => {
  const ios = await post("/v1/register/ios", randomBytes(32).toString("hex"));
  assert.deepEqual([ios.status, await ios.text()], [503, "not set up"]);
  const android = await post("/v1/register/android", "fake:" + randomBytes(80).toString("base64url"));
  assert.equal(android.status, 201);
  assert.equal((await post("/v1/wake/message", await android.text())).status, 204);
  const handle = await seal(await deriveKeys(SEAL_KEY), {
    platform: "ios", token: randomBytes(32).toString("hex"), sandbox: false, generation: 0, issued: today(Date.now()),
  });
  for (const signal of ["message", "reads", "widgets"]) {
    const woken = await post(`/v1/wake/${signal}`, handle);
    assert.deepEqual([woken.status, await woken.text()], [503, "not set up"]);
  }
  assert.equal((await post("/v1/revoke", handle)).status, 204, "a phone can still leave");
  // Asked before the records, so that nothing is counted for a push that cannot go out.
  assert.equal((await post("/v1/wake/message", handle)).status, 503);
  assert.equal(google, 1);
  assert.ok(!asked.some((host) => host.endsWith("apple.com")));
});

test("the signed token lasts 50 minutes, and a refused one is replaced no sooner than 20 minutes after it was made", async () => {
  forgetToken();
  const MINUTE = 60_000;
  mock.timers.enable({ apis: ["Date"], now: 1_800_000_000_000 });
  const tokens: string[] = [];
  let status = 200;
  let reason: string | undefined;
  const fake: Post = async (_url, headers) => (tokens.push(headers.authorization.slice(7)), { status, reason });
  const send = () => sendApple(apple, fake, "ab".repeat(32), false, "message");
  const at = (minutes: number) => mock.timers.setTime(1_800_000_000_000 + minutes * MINUTE);
  await send();
  at(49);
  await send();
  at(51);
  await send();
  assert.equal(tokens[0], tokens[1]);
  assert.notEqual(tokens[1], tokens[2]);
  const [head, claim, signature] = tokens[2].split(".");
  assert.ok(verify("sha256", Buffer.from(head + "." + claim), { key: ec.publicKey, dsaEncoding: "ieee-p1363" }, Buffer.from(signature, "base64url")));
  assert.deepEqual(JSON.parse(Buffer.from(claim, "base64url").toString()), { iss: "FAKETEAM45", iat: 1_800_000_000 + 51 * 60 });
  // Apple refuses it nine minutes later.
  at(60);
  [status, reason] = [403, "ExpiredProviderToken"];
  await assert.rejects(send(), (e: unknown) => e instanceof Failure && e.message === "apns 403");
  [status, reason] = [200, undefined];
  at(70);
  await assert.rejects(send(), (e: unknown) => e instanceof Failure && e.message === "apns-token 403");
  assert.equal(tokens.length, 4, "Apple is not asked meanwhile");
  at(72);
  await send();
  assert.notEqual(tokens[4], tokens[2]);
  // Any other refusal keeps the token.
  [status, reason] = [403, "Forbidden"];
  await assert.rejects(send());
  [status, reason] = [200, undefined];
  await send();
  assert.equal(tokens[6], tokens[4]);
  // A broken key is reported by step, never by content.
  forgetToken();
  await assert.rejects(sendApple({ ...apple, key: ["-----BEGIN", "PRIVATE KEY-----\nAAAA\n-----END", "PRIVATE KEY-----"].join(" ") }, fake, "ab".repeat(32), false, "message"),
    (e: unknown) => e instanceof Failure && e.message === "apns-key 0");
  mock.timers.reset();
  forgetToken();
});

test("the backup reaches Apple over HTTP/2, on one connection that it opens again when Apple closes it", async () => {
  const seen: { path: string; headers: Record<string, unknown>; body: string }[] = [];
  const sessions = new Set<Http2Session>();
  let answer = { status: 200, body: "" };
  const apns = createServer();
  apns.on("session", (s) => sessions.add(s));
  apns.on("stream", (stream: ServerHttp2Stream, headers) => {
    let body = "";
    stream.setEncoding("utf8");
    stream.on("data", (chunk) => (body += chunk));
    stream.on("end", () => {
      seen.push({ path: String(headers[":path"]), headers, body });
      stream.respond({ ":status": answer.status, "apns-id": "fake" });
      stream.end(answer.body);
    });
  });
  await new Promise<void>((done) => apns.listen(0, "127.0.0.1", done));
  const hosts: string[] = [];
  const transport = viaHttp2((host) => (hosts.push(host), `http://127.0.0.1:${(apns.address() as AddressInfo).port}`));
  const token = "cd".repeat(32);
  try {
    assert.deepEqual(await sendApple(apple, transport, token, true, "widgets"), "sent");
    assert.deepEqual(await sendApple(apple, transport, token, true, "message"), "sent");
    assert.deepEqual(hosts, ["api.sandbox.push.apple.com"], "one connection for both");
    assert.deepEqual(seen.map((s) => [s.path, s.headers[":method"], s.headers["apns-push-type"], s.headers["apns-priority"], s.headers["apns-topic"]]), [
      [`/3/device/${token}`, "POST", "background", "5", "net.modori.assistant"],
      [`/3/device/${token}`, "POST", "alert", "10", "net.modori.assistant"],
    ]);
    assert.deepEqual(JSON.parse(seen[0].body), { aps: { "content-available": 1 }, syncWidgets: "1" });
    assert.match(String(seen[1].headers.authorization), /^bearer [\w-]+\.[\w-]+\.[\w-]+$/);
    answer = { status: 400, body: JSON.stringify({ reason: "BadDeviceToken" }) };
    assert.equal(await sendApple(apple, transport, token, false, "message"), "gone");
    answer = { status: 429, body: JSON.stringify({ reason: "TooManyRequests" }) };
    await assert.rejects(sendApple(apple, transport, token, false, "message"), (e: unknown) => e instanceof Failure && e.message === "apns 429");
    // Apple ends the connection, as it does after an hour or so.
    for (const s of sessions) s.close();
    await new Promise((done) => setTimeout(done, 50));
    answer = { status: 200, body: "" };
    assert.equal(await sendApple(apple, transport, token, false, "reads"), "sent");
    assert.deepEqual(hosts, ["api.sandbox.push.apple.com", "api.push.apple.com", "api.push.apple.com"]);
    // Nobody answers: a Failure, not a hang.
    const dead = viaHttp2(() => "http://127.0.0.1:1");
    await assert.rejects(sendApple(apple, dead, token, false, "reads"), (e: unknown) => e instanceof Failure && e.message === "apns 0");
  } finally {
    transport.close();
    for (const s of sessions) s.destroy();
    apns.close();
  }
});
