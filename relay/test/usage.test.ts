import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { usage } from "../usage.ts";

const real = globalThis.fetch;
afterEach(() => void (globalThis.fetch = real));
let asked: any;
const answers = (body: object, status = 200) => {
  globalThis.fetch = async (_url, init) => {
    asked = JSON.parse(init!.body as string).variables;
    return Response.json(body, { status });
  };
};
const numbers = (workers: number[], objects: number[]) => {
  const groups = (list: number[]) => list.map((requests) => ({ sum: { requests } }));
  answers({ data: { viewer: { accounts: [{ workers: groups(workers), objects: groups(objects) }] } }, errors: null });
};

test("either limit above 70% is reported for the UTC day", async () => {
  const now = new Date("2026-12-17T01:30:00+09:00");
  numbers([60_000, 10_000], [5]);
  assert.deepEqual(await usage("account", "token", now),
    { line: "2026-12-16 UTC: Workers 70000/100000 (70%), Durable Objects 5/100000 (0%)", high: false });
  assert.deepEqual(asked, { account: "account", day: "2026-12-16", start: "2026-12-16T00:00:00Z", end: "2026-12-16T16:30:00.000Z" });
  numbers([60_000, 10_001], []);
  assert.equal((await usage("account", "token", now)).high, true);
  numbers([1], [70_001]);
  assert.equal((await usage("account", "token", now)).high, true);
  numbers([50_000], [50_000]);
  assert.equal((await usage("account", "token", now, 50_000)).high, false);
  numbers([50_001], []);
  assert.equal((await usage("account", "token", now, 50_000)).high, true);
});

test("a failed question is not taken for a quiet day", async () => {
  for (const [body, status] of [
    [{ data: null, errors: [{ message: "not authorized" }] }, 200], [{ data: { viewer: { accounts: [] } } }, 200],
    [{ data: { viewer: { accounts: [{ workers: [] }] } } }, 200], [{}, 403],
  ] as const) {
    answers(body, status);
    await assert.rejects(usage("account", "token"), /Cloudflare answered/);
  }
});
