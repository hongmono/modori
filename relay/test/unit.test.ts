import assert from "node:assert/strict";
import { test } from "node:test";
import { deriveKeys, LIFE_DAYS, open, phoneName, seal } from "../src/handle.ts";
import { fresh, LIMITS, revoke, spend, tidy } from "../src/quota.ts";

const secret = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64");
const phone = { platform: "android", token: "fake-token:" + "a".repeat(140), generation: 3, issued: 20000 } as const;

test("a handle opens only with the key that sealed it and does not show the token", async () => {
  const keys = await deriveKeys(secret());
  const handle = await seal(keys, phone);
  assert.deepEqual(await open(keys, handle), phone);
  assert.notEqual(await seal(keys, phone), handle);
  assert.ok(!handle.includes(phone.token) && !Buffer.from(handle, "base64url").includes(phone.token));
  assert.equal(await open(await deriveKeys(secret()), handle), null);
});

test("changing any character of a handle breaks it", async () => {
  const keys = await deriveKeys(secret());
  // Three lengths cover every way base64 can end, unused bits included.
  for (const pad of ["", "b", "bb"]) {
    const handle = await seal(keys, { ...phone, token: phone.token + pad });
    for (let i = 0; i < handle.length; i++) {
      const next = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
      const other = next[(next.indexOf(handle[i]) + 1) % 64];
      assert.equal(await open(keys, handle.slice(0, i) + other + handle.slice(i + 1)), null, `position ${i}`);
    }
    for (const bad of [handle + "A", handle + "=", handle + " hello", handle.slice(0, -1), " " + handle, "", "AQ"]) {
      assert.equal(await open(keys, bad), null);
    }
  }
});

test("the counter name is stable and depends on the key", async () => {
  const one = secret();
  const name = await phoneName(await deriveKeys(one), phone.token);
  assert.equal(await phoneName(await deriveKeys(one), phone.token), name);
  assert.notEqual(await phoneName(await deriveKeys(secret()), phone.token), name);
  await assert.rejects(deriveKeys(Buffer.from("short").toString("base64")));
});

test("the limit resets with the day and keeps messages apart from quiet signals", () => {
  let state = fresh;
  for (let i = 0; i < LIMITS.quiet; i++) state = spend(state, 0, "quiet", 10)[1];
  assert.equal(spend(state, 0, "quiet", 10)[0], "limit");
  assert.equal(spend(state, 0, "quiet", 10)[1], state, "a refusal writes nothing");
  assert.equal(spend(state, 0, "loud", 10)[0], "ok");
  const [verdict, next] = spend(state, 0, "quiet", 11);
  assert.deepEqual([verdict, next.quiet, next.loud, next.day], ["ok", 1, 0, 11]);
});

test("nothing stays after the day unless a handle was revoked", () => {
  const used = spend(fresh, 0, "loud", 10)[1];
  assert.equal(tidy(used, 11), null);
  const cut = revoke(used, 0, 10);
  assert.equal(spend(cut, 0, "loud", 10)[0], "gone");
  assert.equal(spend(cut, 1, "loud", 10)[0], "ok");
  assert.equal(revoke(cut, 0, 10), cut, "an old handle cannot revoke the new one");
  // The mark outlives the last handle it has to refuse.
  const kept = tidy(cut, 11)!;
  assert.deepEqual([kept.state.loud, kept.state.generation], [0, 1]);
  assert.ok(kept.until > 10 + LIFE_DAYS);
  assert.ok(tidy(kept.state, kept.until));
  assert.equal(tidy(kept.state, kept.until + 1), null);
});

test("a handle from a later generation proves the revocation that this server missed", () => {
  const [verdict, learned] = spend(fresh, 2, "loud", 10);
  assert.deepEqual([verdict, learned.generation, learned.revoked, learned.loud], ["ok", 2, 10, 1]);
  assert.equal(spend(learned, 1, "loud", 10)[0], "gone");
  assert.equal(revoke(fresh, 2, 10).generation, 3);
  // The same revocation told twice changes nothing.
  const once = revoke(fresh, 0, 10);
  assert.equal(revoke(once, 0, 10), once);
});

test("an iPhone's handle keeps its sandbox flag, and Android handles keep their old layout", async () => {
  const keys = await deriveKeys(secret());
  for (const sandbox of [true, false]) {
    const iphone = { platform: "ios", token: "ab".repeat(32), sandbox, generation: 1, issued: 20000 } as const;
    assert.deepEqual(await open(keys, await seal(keys, iphone)), iphone);
  }
  // A handle made before iPhones existed: version 1, four values, sealed the same way.
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const box = async (values: unknown[]) => {
    const plain = new TextEncoder().encode(JSON.stringify(values));
    const sealed = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: new Uint8Array([1]) }, keys.seal, plain));
    return Buffer.concat([Buffer.from([1]), iv, sealed]).toString("base64url");
  };
  assert.deepEqual(await open(keys, await box(["android", phone.token, 3, 20000])), phone);
  for (const odd of [["android", phone.token, 3, 20000, 1], ["ios", "ab".repeat(32), 0, 20000], ["web", phone.token, 3, 20000]]) {
    assert.equal(await open(keys, await box(odd)), null, String(odd[0]));
  }
});
