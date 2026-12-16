// Wakes phones for hubs that must not hold the app's push key. See README.md for the protocol.
import { DurableObject } from "cloudflare:workers";
import { type Signal, SIGNALS, Failure, send } from "./fcm.ts";
import { deriveKeys, type Keys, LIFE_DAYS, MAX_HANDLE, MAX_TOKEN, midnightAfter, open, phoneName, seal, today } from "./handle.ts";
import { network } from "./network.ts";
import { fresh, revoke, spend, type State, tidy, type Verdict, type Volume } from "./quota.ts";

type Env = {
  SEAL_KEY: string;
  FCM_SERVICE_ACCOUNT: string;
  PHONES: DurableObjectNamespace<Phone>;
  REGISTER_LIMIT: RateLimit;
};

/** One per phone, not per handle, so registering again does not raise the limit. */
export class Phone extends DurableObject<Env> {
  private get state() {
    return this.ctx.storage.kv.get<State>("state") ?? fresh;
  }
  generation() {
    return this.state.generation;
  }
  // The day comes from this one object's clock. Workers elsewhere may already be past midnight.
  async spend(generation: number, volume: Volume): Promise<Verdict> {
    const day = today(Date.now());
    const before = this.state;
    const [verdict, after] = spend(before, generation, volume, day);
    if (after !== before) await this.save(after, before.day !== day, day);
    return verdict;
  }
  async revoke(generation: number) {
    const day = today(Date.now());
    const before = this.state;
    const after = revoke(before, generation, day);
    if (after === before) return false;
    await this.save(after, true, day);
    return true;
  }
  private async save(state: State, schedule: boolean, day: number) {
    this.ctx.storage.kv.put("state", state);
    if (schedule) await this.ctx.storage.setAlarm(midnightAfter(day));
  }
  override async alarm() {
    const day = today(Date.now());
    const state = this.state;
    if (state.day >= day) return this.ctx.storage.setAlarm(midnightAfter(state.day));
    const rest = tidy(state, day);
    if (!rest) return this.ctx.storage.deleteAll();
    this.ctx.storage.kv.put("state", rest.state);
    await this.ctx.storage.setAlarm(midnightAfter(rest.until));
  }
}

let keys: Keys | undefined;

/** The text of a body, or null when it is longer than anything valid. */
async function read(request: Request, max: number) {
  let text = "";
  const decoder = new TextDecoder();
  for await (const chunk of request.body ?? []) {
    text += decoder.decode(chunk, { stream: true });
    if (text.length > max) return null;
  }
  return text + decoder.decode();
}

const answer = (status: number, word?: string, headers?: Record<string, string>) =>
  new Response(word, { status, headers: { "cache-control": "no-store", ...headers } });

async function handle(request: Request, env: Env): Promise<Response> {
  const { pathname, search } = new URL(request.url);
  const [, version, action, name, ...rest] = pathname.split("/");
  const signal: Signal | undefined = Object.hasOwn(SIGNALS, name ?? "") ? SIGNALS[name] : undefined;
  const known = version === "v1" && rest.length === 0 && (
    (action === "register" && name === "android") || (action === "wake" && signal) || (action === "revoke" && name === undefined));
  if (!known) return answer(404, "not found");
  if (request.method !== "POST") return answer(405, "post only", { allow: "POST" });
  if (search) return answer(400, "invalid");
  if (!env.SEAL_KEY || !env.FCM_SERVICE_ACCOUNT) return answer(503, "not set up");
  keys ??= await deriveKeys(env.SEAL_KEY);
  const now = Date.now();
  const day = today(now);

  if (action === "register") {
    const { success } = await env.REGISTER_LIMIT.limit({ key: network(request.headers.get("cf-connecting-ip") ?? "") });
    if (!success) return answer(429, "slow down", { "retry-after": "60" });
    const token = await read(request, MAX_TOKEN);
    if (!token || !/^[\w:-]{20,}$/.test(token)) return answer(400, "invalid");
    const generation = await env.PHONES.getByName(await phoneName(keys, token)).generation();
    return answer(201, await seal(keys, { platform: "android", token, generation, issued: day }));
  }

  // The body is the handle and nothing else. Any extra character breaks its seal.
  const phone = await open(keys, (await read(request, MAX_HANDLE)) ?? "");
  if (!phone) return answer(400, "invalid");
  if (day > phone.issued + LIFE_DAYS) return answer(410, "gone");
  const record = env.PHONES.getByName(await phoneName(keys, phone.token));
  if (!signal) return (await record.revoke(phone.generation)) ? answer(204) : answer(410, "gone");

  const verdict = await record.spend(phone.generation, signal.volume);
  if (verdict === "gone") return answer(410, "gone");
  if (verdict === "limit") {
    return answer(429, "daily limit", { "retry-after": String(Math.ceil((midnightAfter(day) - now) / 1000)) });
  }
  return (await send(JSON.parse(env.FCM_SERVICE_ACCOUNT), phone.token, signal)) === "sent" ? answer(204) : answer(410, "gone");
}

export default {
  async fetch(request, env) {
    try {
      return await handle(request, env);
    } catch (e) {
      // Other errors can quote their input, so only their kind is printed.
      console.error(e instanceof Failure ? e.message : "failed: " + (e instanceof Error ? e.name : "unknown"));
      return answer(503, "try later", { "retry-after": "60" });
    }
  },
} satisfies ExportedHandler<Env>;
