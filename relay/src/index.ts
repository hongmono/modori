// Wakes phones for hubs that must not hold the app's push key. See README.md for the protocol.
// This is the Cloudflare side. The answers themselves are in relay.ts.
import { DurableObject } from "cloudflare:workers";
import { settings, viaFetch } from "./apns.ts";
import { Failure } from "./fcm.ts";
import { midnightAfter, today } from "./handle.ts";
import { fresh, revoke, spend, type State, tidy, type Verdict, type Volume } from "./quota.ts";
import { FROM, respond, type Side, Unreachable } from "./relay.ts";

type Env = {
  SEAL_KEY: string;
  FCM_SERVICE_ACCOUNT: string;
  /** All optional. Without the first three the relay serves Android phones only. */
  APNS_KEY?: string;
  APNS_KEY_ID?: string;
  APNS_TEAM_ID?: string;
  APNS_TOPIC?: string;
  BACKUP: string;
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

/** Durable Objects have a daily limit of their own, and Cloudflare does not skip the Worker for that one. */
const records = async <T>(work: Promise<T>) => {
  try {
    return await work;
  } catch {
    throw new Unreachable();
  }
};

/**
 * A Worker on a route that asks for its own address reaches the server behind it.
 * The app and the hub give up after ten seconds.
 */
async function backup(request: Request, body: string, headers: Record<string, string>) {
  const answer = await fetch(request.url, { method: "POST", body, headers, redirect: "manual", signal: AbortSignal.timeout(6000) });
  if (answer.status >= 500) throw new Failure("backup", answer.status);
  return answer;
}

const side = (request: Request, env: Env): Side => ({
  name: "primary",
  sealKey: env.SEAL_KEY,
  account: env.FCM_SERVICE_ACCOUNT,
  apple: settings(env.APNS_KEY, env.APNS_KEY_ID, env.APNS_TEAM_ID, env.APNS_TOPIC, viaFetch),
  allow: async (network) => (await env.REGISTER_LIMIT.limit({ key: network })).success,
  generation: (phone) => records(env.PHONES.getByName(phone).generation()),
  spend: (phone, { generation }, volume) => records(env.PHONES.getByName(phone).spend(generation, volume)),
  // The backup must not serve a handle that was revoked here, so the phone hears "done" only
  // when both know. Until then it gets 503 and asks again, which is safe to repeat.
  async revoke(phone, generation, tell) {
    const done = await records(env.PHONES.getByName(phone).revoke(generation));
    if (tell && env.BACKUP === "on") {
      const { status } = await backup(request, tell, { [FROM]: "primary" });
      if (status !== 204 && status !== 410) throw new Failure("backup", status);
    }
    return done;
  },
  elsewhere: env.BACKUP === "on"
    // On the same zone Cloudflare passes x-real-ip on as cf-connecting-ip.
    ? (request, body) => backup(request, body, { "x-real-ip": request.headers.get("cf-connecting-ip") ?? "" })
    : undefined,
});

export default {
  fetch: (request, env) => respond(request, side(request, env)),
} satisfies ExportedHandler<Env>;
