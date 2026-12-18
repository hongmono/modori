// Both servers behind one address, as on Cloudflare: the Worker in its local runtime, and the
// backup as a real HTTP server with a real file. Google and Apple are fakes.
import assert from "node:assert/strict";
import { generateKeyPairSync, randomBytes } from "node:crypto";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import type { AddressInfo } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { DatabaseSync } from "node:sqlite";
import { after, before, beforeEach, mock, test } from "node:test";
import { createTestHarness } from "wrangler";
import { deriveKeys, LIFE_DAYS, phoneName, seal, today } from "../src/handle.ts";
import { LIMITS } from "../src/quota.ts";
import { Backup, listen } from "../src/server.ts";

const DAY = 86_400_000;
const SITE = "https://push.test";
const SEAL_KEY = randomBytes(32).toString("base64");
const { privateKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
const account = JSON.stringify({
  project_id: "fake-project", client_email: "relay@fake.invalid", private_key: privateKey.export({ type: "pkcs8", format: "pem" }),
});
const keys = await deriveKeys(SEAL_KEY);
const ec = generateKeyPairSync("ec", { namedCurve: "P-256" });
const APNS = { key: ec.privateKey.export({ type: "pkcs8", format: "pem" }) as string, keyId: "FAKEKEY123", team: "FAKETEAM45" };
/** Apple, as each server reaches it: the Worker through fetch, the backup through its own HTTP/2. */
let apple: { from: "worker" | "backup"; url: string; type: string }[] = [];
const ios = {
  apns: APNS,
  post: async (url: string, headers: Record<string, string>) => (apple.push({ from: "backup", url, type: headers["apns-push-type"] }), { status: 200 }),
};

const harness = createTestHarness({
  workers: [{
    configPath: "./wrangler.jsonc", prebuiltWorkerDir: "./.build", vars: { BACKUP: "on" },
    secrets: { SEAL_KEY, FCM_SERVICE_ACCOUNT: account, APNS_KEY: APNS.key, APNS_KEY_ID: APNS.keyId, APNS_TEAM_ID: APNS.team },
  }],
});

const folder = mkdtempSync(join(tmpdir(), "relay-backup-"));
let files = 0;
/** A backup whose file began yesterday, so that it trusts the handles of today. */
function open(since = today(Date.now()) - 1, file = join(folder, `${files++}.sqlite`)) {
  const backup = new Backup({ file, sealKey: SEAL_KEY, account, primary: SITE, ...ios });
  const db = new DatabaseSync(file);
  db.prepare("UPDATE about SET since = ?").run(since);
  db.close();
  backup.close();
  return { file, backup: new Backup({ file, sealKey: SEAL_KEY, account, primary: SITE, ...ios }) };
}

let { file, backup } = open();
let server: ReturnType<typeof listen>;
/** What Cloudflare does: "worker" normally, "backup" while the daily limit is used up. */
let route: "worker" | "backup" = "worker";
let backupDown = false;
let reachedBackup = 0;
let rings: string[] = [];
const real = globalThis.fetch;

const toBackup = async (path: string, init: RequestInit) => {
  reachedBackup++;
  if (backupDown) return new Response("", { status: 521 });
  return real(`http://127.0.0.1:${(server.address() as AddressInfo).port}${path}`, init);
};
globalThis.fetch = async (input, init) => {
  const request = new Request(input as RequestInfo, init);
  const url = new URL(request.url);
  if (url.hostname === "oauth2.googleapis.com") return Response.json({ access_token: "fake", expires_in: 3599 });
  if (url.hostname === "fcm.googleapis.com") {
    rings.push(((await request.json()) as any).message.token);
    return Response.json({ name: "fake" });
  }
  if (url.hostname.endsWith("push.apple.com")) {
    apple.push({ from: "worker", url: url.href, type: request.headers.get("apns-push-type")! });
    return new Response(null, { status: 200 });
  }
  if (url.hostname === "push.test") {
    const headers = Object.fromEntries(request.headers);
    const body = await request.text();
    // The backup process asks through Cloudflare. A Worker's own request goes behind itself.
    if (headers["relay-from"] === "backup") return ask(url.pathname, body, { headers });
    return toBackup(url.pathname, { method: "POST", body, headers });
  }
  if (url.hostname === "127.0.0.1" || url.hostname === "localhost") return real(input, init);
  throw new Error("unexpected request to " + url.hostname);
};

type Options = { method?: string; headers?: Record<string, string> };
async function ask(path: string, body?: string, { method = "POST", headers = {} }: Options = {}): Promise<Response> {
  const init = { method, body, headers: { "cf-connecting-ip": "192.0.2.1", ...headers } };
  if (route === "backup") return toBackup(path, init);
  return (await harness.getWorker<any>().fetch(SITE + path, init)) as unknown as Response;
}
const status = async (path: string, body: string) => (await ask(path, body)).status;
const token = () => "fake:" + randomBytes(80).toString("base64url");
let ip = 1;
async function register(t: string) {
  const response = await ask("/v1/register/android", t, { headers: { "cf-connecting-ip": `198.51.${100 + (ip >> 8)}.${ip++ & 255}` } });
  assert.equal(response.status, 201);
  return response.text();
}
const rows = (table: string, path = file) => {
  const db = new DatabaseSync(path, { readOnly: true });
  try {
    return db.prepare(`SELECT * FROM ${table}`).all() as any[];
  } finally {
    db.close();
  }
};
async function swap(next: { file: string; backup: Backup }) {
  await new Promise((done) => { server.close(done); server.closeAllConnections(); });
  backup.close();
  ({ file, backup } = next);
  server = listen(backup, 0);
  await new Promise((done) => server.once("listening", done));
}

before(async () => {
  await harness.listen();
  server = listen(backup, 0);
  await new Promise((done) => server.once("listening", done));
});
after(async () => {
  server.closeAllConnections();
  server.close();
  backup.close();
  await harness.close();
  rmSync(folder, { recursive: true, force: true });
});
beforeEach(() => {
  route = "worker";
  backupDown = false;
  rings = [];
  apple = [];
  reachedBackup = 0;
  backup.forgetNetworks();
});

test("both servers give the same answers to the same requests", async () => {
  const t = token();
  const handle = await register(t);
  const expired = await seal(keys, { platform: "android", token: t, generation: 0, issued: today(Date.now()) - LIFE_DAYS - 1 });
  const questions: [string, string | undefined, string?][] = [
    ["/v1/wake/message", handle], ["/v1/wake/reads", handle], ["/v1/wake/widgets", handle], ["/v1/wake/message", handle + "A"],
    ["/v1/wake/message", "x"], ["/v1/wake/message", ""], ["/v1/wake/message", "A".repeat(5000)], ["/v1/wake/message?a=b", handle],
    ["/v1/wake/message", expired], ["/v1/revoke", expired], ["/v1/revoke", "x"], ["/v1/register/android", "short"],
    ["/v1/register/ios", t], ["/v1/register/ios", "ab".repeat(31)], ["/", "x"], ["/v2/wake/message", handle], ["/v1/wake/message", undefined, "GET"], ["/v1/wake/message", handle, "PUT"],
  ];
  const run = async () => {
    const seen = [];
    for (const [path, body, method] of questions) {
      const r = await ask(path, body, { method });
      seen.push([path, r.status, await r.text(), r.headers.get("cache-control"), r.headers.get("retry-after"), r.headers.get("allow"), r.headers.get("content-type")]);
    }
    return seen;
  };
  const worker = await run();
  assert.equal(reachedBackup, 0);
  route = "backup";
  assert.deepEqual(await run(), worker);
  assert.equal(rings.length, 6);
  // A handle made by either opens at the other.
  const other = await register(token());
  route = "worker";
  assert.equal(await status("/v1/wake/message", other), 204);
});

test("a handle revoked at Cloudflare stays revoked at the backup", async () => {
  const t = token();
  const [first, second] = [await register(t), await register(t)];
  assert.equal(await status("/v1/revoke", second), 204);
  route = "backup";
  for (const handle of [first, second]) assert.equal(await status("/v1/wake/message", handle), 410);
  assert.equal(await status("/v1/wake/message", await register(t)), 204, "a new registration works at both");
  assert.deepEqual(rows("owed"), [], "Cloudflare already has it");
});

test("a revocation is not confirmed while the backup cannot take it", async () => {
  const handle = await register(token());
  backupDown = true;
  const refused = await ask("/v1/revoke", handle);
  assert.deepEqual([refused.status, refused.headers.get("retry-after")], [503, "60"]);
  assert.equal(await status("/v1/wake/message", handle), 410, "it already works at Cloudflare");
  backupDown = false;
  assert.equal(await status("/v1/revoke", handle), 410, "the app asks again and takes this as done");
  route = "backup";
  assert.equal(await status("/v1/wake/message", handle), 410);
  assert.deepEqual(rings, []);
});

test("a revocation taken by the backup reaches Cloudflare, and only then is the handle deleted", async () => {
  const t = token();
  const handle = await register(t);
  route = "backup";
  assert.equal(await status("/v1/revoke", handle), 204);
  assert.equal(await status("/v1/wake/message", handle), 410);
  const fresh = await register(t);
  // Cloudflare still skips the Worker, so the backup hears itself and keeps the note.
  await backup.settle();
  assert.equal(rows("owed").length, 1);
  route = "worker";
  assert.equal(await status("/v1/wake/message", fresh), 204, "a handle the Worker never heard of works at once");
  assert.equal(await status("/v1/wake/message", handle), 410, "and it already ends the old one");
  await backup.settle();
  assert.deepEqual(rows("owed"), []);
  assert.equal(await status("/v1/wake/message", fresh), 204, "a late notice does not end the new handle");
  assert.equal(await status("/v1/wake/message", handle), 410);
});

test("revoked twice during one outage: the newest handle is what Cloudflare hears", async () => {
  const t = token();
  route = "backup";
  const first = await register(t);
  await ask("/v1/revoke", first);
  const second = await register(t);
  await ask("/v1/revoke", second);
  assert.equal(await status("/v1/revoke", first), 410);
  route = "worker";
  await backup.settle();
  assert.deepEqual(rows("owed"), []);
  for (const handle of [first, second]) assert.equal(await status("/v1/wake/message", handle), 410);
});

test("the note survives a restart", async () => {
  route = "backup";
  const handle = await register(token());
  await ask("/v1/revoke", handle);
  const path = file;
  await swap({ file: path, backup: new Backup({ file: path, sealKey: SEAL_KEY, account, primary: SITE, ...ios }) });
  assert.equal(await status("/v1/wake/message", handle), 410);
  route = "worker";
  await backup.settle();
  assert.deepEqual(rows("owed"), []);
  assert.equal(await status("/v1/wake/message", handle), 410);
});

test("a backup with a new or lost file does not trust older handles, and takes their revocation", async () => {
  const t = token();
  const handle = await register(t);
  const good = { file, backup: new Backup({ file, sealKey: SEAL_KEY, account, primary: SITE, ...ios }) };
  await swap(open(today(Date.now())));
  route = "backup";
  const answer = await ask("/v1/wake/message", handle);
  assert.deepEqual([answer.status, answer.headers.get("retry-after")], [503, "60"], "the hub keeps its handle");
  assert.equal(await status("/v1/revoke", handle), 204);
  assert.equal(await status("/v1/wake/message", handle), 410);
  assert.deepEqual(rings, []);
  await swap(good);
});

test("each server counts the day for itself, so a phone gets at most twice the limit", async () => {
  const handle = await register(token());
  const use = async () => {
    let sent = 0;
    for (let i = 0; i < LIMITS.quiet + 5; i++) if ((await status("/v1/wake/reads", handle)) === 204) sent++;
    return sent;
  };
  assert.equal(await use(), LIMITS.quiet);
  route = "backup";
  assert.equal(await use(), LIMITS.quiet);
  const refused = await ask("/v1/wake/reads", handle);
  assert.ok(refused.status === 429 && Number(refused.headers.get("retry-after")) <= 86400);
  route = "worker";
  assert.equal(await status("/v1/wake/reads", handle), 429, "coming back does not give a third share");
  assert.equal(rings.length, LIMITS.quiet * 2);
});

test("the backup slows registrations of one network down, with its own count", async () => {
  route = "backup";
  const from = async (address: string) => (await ask("/v1/register/android", token(), { headers: { "cf-connecting-ip": address } })).status;
  const seen = [];
  for (let i = 1; i <= 12; i++) seen.push(await from(`2001:db8:0:7::${i}`));
  assert.deepEqual(seen, [...Array(10).fill(201), 429, 429]);
  assert.equal(await from("2001:db8:0:8::1"), 201);
  backup.forgetNetworks();
  assert.equal(await from("2001:db8:0:7::1"), 201);
});

test("clocks that disagree around midnight do not end a handle or a revocation", async () => {
  // Cloudflare is already in the next day when it makes the handle, and the backup is not.
  const t = token();
  const next = today(Date.now()) + 1;
  const ahead = await seal(keys, { platform: "android", token: t, generation: 0, issued: next });
  route = "backup";
  assert.equal(await status("/v1/wake/message", ahead), 204);
  assert.equal(await status("/v1/revoke", ahead), 204);
  route = "worker";
  await backup.settle();
  assert.equal(await status("/v1/wake/message", ahead), 410);
});

test("the backup forgets counts when the day ends and revocations after every handle has ended", async () => {
  const start = today(Date.now());
  const { file, backup } = open(start - 1);
  const post = (path: string, body: string) => backup.answer(new Request("http://relay" + path, { method: "POST", body, headers: { "relay-from": "primary" } }));
  const [kept, gone] = [token(), token()];
  const handle = (t: string) => seal(keys, { platform: "android", token: t, generation: 0, issued: start });
  await post("/v1/wake/message", await handle(kept));
  await post("/v1/revoke", await handle(gone));
  assert.equal(rows("phones", file).length, 2);
  mock.timers.enable({ apis: ["Date"], now: (start + 1) * DAY + 1 });
  backup.tidy();
  assert.deepEqual(rows("phones", file).map((r) => [r.name, r.generation, r.revoked]), [[await phoneName(keys, gone), 1, start]]);
  mock.timers.setTime((start + LIFE_DAYS) * DAY);
  backup.tidy();
  assert.equal((await post("/v1/wake/message", await handle(gone))).status, 410);
  mock.timers.setTime((start + LIFE_DAYS + 2) * DAY);
  backup.tidy();
  assert.deepEqual(rows("phones", file), []);
  mock.timers.reset();
  backup.close();
});

test("the backup's file and output hold no token, address or key", async () => {
  const printed: string[] = [];
  const error = mock.method(console, "error", (line: string) => void printed.push(line));
  route = "backup";
  const t = token();
  const handle = await register(t);
  await ask("/v1/wake/message", handle);
  const bytes = readFileSync(file).toString("latin1");
  for (const secret of [t, handle, SEAL_KEY, "192.0.2.1", "198.51.100"]) {
    assert.ok(!bytes.includes(secret));
    assert.ok(!printed.join().includes(secret));
  }
  error.mock.restore();
});

test("an iPhone's handle works at both, each reaching Apple its own way", async () => {
  const device = randomBytes(32).toString("hex");
  const response = await ask("/v1/register/ios", "sandbox:" + device, { headers: { "cf-connecting-ip": `198.51.${100 + (ip >> 8)}.${ip++ & 255}` } });
  assert.equal(response.status, 201);
  const handle = await response.text();
  assert.equal(await status("/v1/wake/message", handle), 204);
  route = "backup";
  assert.equal(await status("/v1/wake/reads", handle), 204);
  const url = `https://api.sandbox.push.apple.com/3/device/${device}`;
  assert.deepEqual(apple, [{ from: "worker", url, type: "alert" }, { from: "backup", url, type: "background" }]);
  assert.equal(await status("/v1/revoke", handle), 204);
  route = "worker";
  await backup.settle();
  assert.equal(await status("/v1/wake/message", handle), 410);
  assert.deepEqual(rings, []);
});

test("a backup without Apple's key still serves Android and turns iPhones away like the Worker would", async () => {
  const path = join(folder, "no-apple.sqlite");
  const plain = new Backup({ file: path, sealKey: SEAL_KEY, account, primary: SITE });
  try {
    const ask = (p: string, body: string) => plain.answer(new Request("http://relay" + p, { method: "POST", body, headers: { "cf-connecting-ip": "192.0.2.77" } }));
    const refused = await ask("/v1/register/ios", randomBytes(32).toString("hex"));
    assert.deepEqual([refused.status, await refused.text()], [503, "not set up"]);
    assert.equal((await ask("/v1/register/android", token())).status, 201);
  } finally {
    plain.close();
  }
});
