// The per-phone record over several days, on a clock the test moves.
import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import { mock, test } from "node:test";
import { LIFE_DAYS } from "../src/handle.ts";
import { network } from "../src/network.ts";

registerHooks({
  resolve: (name, context, next) => name === "cloudflare:workers"
    ? { url: "data:text/javascript,export class DurableObject { constructor(ctx) { this.ctx = ctx } }", shortCircuit: true }
    : next(name, context),
});
const { Phone } = await import("../src/index.ts");
const DAY = 86_400_000;

function phone() {
  const kv = new Map<string, unknown>();
  const at: { alarm?: number } = {};
  const storage = {
    kv: { get: (k: string) => kv.get(k), put: (k: string, v: unknown) => void kv.set(k, v) },
    setAlarm: async (time: number) => void (at.alarm = time),
    deleteAll: async () => { kv.clear(); delete at.alarm; },
  };
  const record = new Phone({ storage } as any, {} as any);
  const ring = () => {
    mock.timers.setTime(at.alarm!);
    delete at.alarm;
    return record.alarm();
  };
  return { record, kv, at, ring };
}

test("a day's counts are deleted when the day ends", async () => {
  mock.timers.enable({ apis: ["Date"], now: 20000 * DAY + 5 });
  const { record, kv, at, ring } = phone();
  assert.equal(record.generation(), 0);
  assert.equal(kv.size, 0);
  await record.spend(0, "loud");
  assert.equal(at.alarm, 20001 * DAY);
  await ring();
  assert.deepEqual([kv.size, at.alarm], [0, undefined]);
  mock.timers.reset();
});

test("an alarm that rings early keeps the counts", async () => {
  mock.timers.enable({ apis: ["Date"], now: 20000 * DAY + 5 });
  const { record, kv, at } = phone();
  await record.spend(0, "loud");
  await record.alarm();
  assert.deepEqual([kv.size, at.alarm], [1, 20001 * DAY]);
  mock.timers.reset();
});

test("a revocation outlives every handle it ended, through busy days, and is then deleted", async () => {
  mock.timers.enable({ apis: ["Date"], now: 20000 * DAY });
  const { record, kv, at, ring } = phone();
  await record.spend(0, "loud");
  assert.equal(await record.revoke(0), true);
  assert.equal(await record.revoke(0), false);
  await ring();
  mock.timers.setTime(20100 * DAY);
  assert.deepEqual([await record.spend(0, "loud"), await record.spend(1, "loud")], ["gone", "ok"]);
  await ring();
  assert.ok(at.alarm! > (20000 + LIFE_DAYS + 1) * DAY);
  assert.equal(await record.spend(0, "loud"), "gone");
  await ring();
  assert.deepEqual([kv.size, at.alarm], [0, undefined]);
  mock.timers.reset();
});

test("addresses of one network count together", () => {
  assert.equal(network("192.0.2.1"), "192.0.2.1");
  assert.equal(network("2001:db8:0:7:1:2:3:4"), "2001:db8:0:7");
  assert.equal(network("2001:db8:0:7::1"), "2001:db8:0:7");
  assert.equal(network("2001:db8::1"), "2001:db8:0:0");
  assert.equal(network("::1"), "0:0:0:0");
});

test("when only the Durable Objects limit is used up, the Worker hands the request to the backup", async () => {
  const { default: worker } = await import("../src/index.ts");
  const env: any = {
    SEAL_KEY: Buffer.alloc(32, 7).toString("base64"), FCM_SERVICE_ACCOUNT: "{}", BACKUP: "on",
    REGISTER_LIMIT: { limit: async () => ({ success: true }) },
    PHONES: { getByName: () => ({ generation: () => Promise.reject(new Error("Exceeded allowed volume of requests in Durable Objects free tier.")) }) },
  };
  const asked: any[] = [];
  let status = 201;
  const fetched = mock.method(globalThis, "fetch", async (url: string, init: any) => {
    asked.push([url, init.method, init.body, init.headers]);
    return new Response("handle", { status });
  });
  const printed = mock.method(console, "error", () => {});
  const ask = () => worker.fetch!(new Request("https://push.test/v1/register/android", {
    method: "POST", body: "fake-token:0123456789", headers: { "cf-connecting-ip": "192.0.2.9", "x-title": "hello" },
  }) as any, env);
  assert.equal((await ask()).status, 201);
  assert.deepEqual(asked, [["https://push.test/v1/register/android", "POST", "fake-token:0123456789", { "x-real-ip": "192.0.2.9" }]]);
  status = 521;
  assert.equal((await ask()).status, 503);
  env.BACKUP = "off";
  assert.equal((await ask()).status, 503);
  assert.equal(asked.length, 2, "without a backup nobody is asked");
  fetched.mock.restore();
  printed.mock.restore();
});
