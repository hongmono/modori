// The real hub and the real relay on this computer, with Google replaced by a fake.
// Build the hub first: cargo build -p modori-hub --features test-serve
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import { generateKeyPairSync, randomBytes } from "node:crypto";
import { mkdtempSync, rmSync } from "node:fs";
import { request } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { after, before, test } from "node:test";
import { createTestHarness } from "wrangler";

const BINARY = process.env.MODORI_TEST_BINARY ?? join(import.meta.dirname, "../../target/debug/modori");
const OWNER = "owner@example.invalid";
const PHONE = "11111111-1111-4111-8111-111111111111";
const TOKEN = "fake:" + randomBytes(80).toString("base64url");
const WORDS = "비밀 이야기";

const { privateKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
const relay = createTestHarness({
  workers: [{
    configPath: "./wrangler.jsonc",
    prebuiltWorkerDir: "./.build",
    vars: { BACKUP: "off" },
    secrets: {
      SEAL_KEY: randomBytes(32).toString("base64"),
      FCM_SERVICE_ACCOUNT: JSON.stringify({
        project_id: "fake-project", client_email: "relay@fake.invalid", private_key: privateKey.export({ type: "pkcs8", format: "pem" }),
      }),
    },
  }],
});

const google: string[] = [];
let googleDown = false;
const real = globalThis.fetch;
globalThis.fetch = async (input, init) => {
  const sent = new Request(input as RequestInfo, init);
  const host = new URL(sent.url).hostname;
  if (host === "oauth2.googleapis.com") return Response.json({ access_token: "fake", expires_in: 3599 });
  if (host === "fcm.googleapis.com") {
    google.push(await sent.text());
    return googleDown ? new Response("", { status: 503 }) : Response.json({ name: "fake" });
  }
  if (host === "127.0.0.1" || host === "localhost") return real(input, init);
  throw Error("unexpected request to " + host);
};

const root = mkdtempSync(join(tmpdir(), "modori-e2e-"));
const socket = join(root, "engine.sock");
let hub: ReturnType<typeof spawn>;
let log = "";
let relayUrl = "";
let hubUrl = "";

before(async () => {
  relayUrl = (await relay.listen()).url.origin;
  hub = spawn(BINARY, ["serve"], {
    env: { HOME: root, PATH: process.env.PATH, MODORI_PORT: "0", MODORI_SOCKET: socket, MODORI_OWNER: OWNER,
      MODORI_DB: join(root, "hub.sqlite"), MODORI_PUSH_RELAY: relayUrl },
    stdio: ["ignore", "pipe", "pipe"],
  });
  hub.stderr!.on("data", (data) => (log += data));
  for await (const line of createInterface({ input: hub.stdout! })) {
    hubUrl = line.match(/http:\/\/127\.0\.0\.1:\d+/)?.[0] ?? "";
    if (hubUrl) break;
  }
  hub.stdout!.resume();
  assert.ok(hubUrl, log);
});
after(async () => {
  hub?.kill();
  await relay.close();
  rmSync(root, { recursive: true, force: true });
});

const app = async (path: string, body?: object) => {
  const response = await real(`${hubUrl}/v1/${path}`, {
    method: body ? "POST" : "GET", body: body && JSON.stringify(body), headers: { "tailscale-user-login": OWNER, "x-modori-app": "1" },
  });
  return (await response.json()) as any;
};
/** A message from the assistant. */
const say = () => new Promise<void>((done, fail) =>
  request({ socketPath: socket, path: "/rooms/chat/send", method: "POST" }, (response) => {
    response.resume().on("end", () => (response.statusCode === 200 ? done() : fail(Error(`send: ${response.statusCode}`))));
  }).on("error", fail).end(JSON.stringify({ text: WORDS })));
const until = async (what: string, ready: () => unknown) => {
  for (let i = 0; i < 100; i++) {
    if (await ready()) return;
    await new Promise((next) => setTimeout(next, 50));
  }
  assert.fail(`${what}\n${log}`);
};
const alerts = async () => (await app("push")).phones[0];

test("a phone registers, rings without any words, and is forgotten", async () => {
  // What PushRelay.kt does.
  assert.equal((await app("push")).relay, relayUrl);
  const post = (path: string, body: string) => real(relayUrl + path, { method: "POST", body });
  const handle = await (await post("/v1/register/android", TOKEN)).text();
  assert.deepEqual(await app("devices", { device: PHONE, handle }), { ok: true });

  await say();
  await until("Google was asked", () => google.length === 1);
  assert.deepEqual(JSON.parse(google[0]), { message: { token: TOKEN, android: { priority: "high" }, data: { messageId: "1" } } });
  await until("the hub knows that it worked", async () => (await alerts()).at);
  assert.equal((await alerts()).problem, null);
  // The woken phone reads the words from the hub.
  assert.ok(JSON.stringify(await app("deliveries?since=0&preview=1")).includes(WORDS));

  googleDown = true;
  await say();
  await until("the hub shows the failure", async () => (await alerts()).problem === "unreachable");
  googleDown = false;
  await say();
  await until("the next message works again", async () => (await alerts()).problem === null);

  assert.equal((await post("/v1/revoke", handle)).status, 204);
  const before = google.length;
  await say();
  await until("the hub learns that the handle ended", async () => (await alerts()).problem === "expired");
  assert.deepEqual(await app("devices", { device: PHONE, handle }), { ok: false, renew: true });
  assert.equal(google.length, before);
  assert.ok(execFileSync(BINARY, ["status"], { env: { HOME: root, MODORI_SOCKET: socket }, encoding: "utf8" }).includes("expired"));
  assert.deepEqual(await app("devices", { device: PHONE, handle: null }), { ok: true });
  assert.deepEqual((await app("push")).phones, []);
  for (const secret of [handle, TOKEN, WORDS]) assert.ok(!log.includes(secret) && !google.some((body) => body.includes(WORDS)));
});

test("a relay that is gone does not touch the conversation", async () => {
  await app("devices", { device: PHONE, handle: "any" });
  await relay.close();
  await say();
  await until("the hub shows it", async () => (await alerts()).problem === "unreachable");
  await say();
  assert.ok(JSON.stringify(await app("rooms/chat/messages")).includes(WORDS));
});
