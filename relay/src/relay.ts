// What the relay answers. The same on both servers: index.ts runs it on Cloudflare, and
// server.ts on a machine of our own for the hours when Cloudflare's free limit is used up.
import { type Apple, type Post, sendApple } from "./apns.ts";
import { type Signal, SIGNALS, Failure, send } from "./fcm.ts";
import { deriveKeys, type Keys, LIFE_DAYS, MAX_HANDLE, MAX_TOKEN, midnightAfter, open, phoneName, type Sealed, seal, today } from "./handle.ts";
import { network } from "./network.ts";
import type { Verdict, Volume } from "./quota.ts";

export type Name = "primary" | "backup";
/** Set on a revocation that one server passes to the other, which must not send it back. */
export const FROM = "relay-from";

export type Side = {
  name: Name;
  sealKey?: string;
  /** Google's service account as JSON. Without it Android phones get "not set up". */
  account?: string;
  /** Without it iPhones get "not set up", and Android phones work as before. */
  apple?: Apple & { post: Post };
  allow(network: string): Promise<boolean> | boolean;
  generation(phone: string): Promise<number> | number;
  /** "unsure" when this server cannot rule out that the handle was revoked. */
  spend(phone: string, handle: Sealed, volume: Volume): Promise<Verdict | "unsure"> | Verdict | "unsure";
  /** With `tell`, the other server has to learn of it too, or this must throw. */
  revoke(phone: string, generation: number, tell: string | null): Promise<boolean> | boolean;
  /** Answers in this server's place when its records are out of reach. */
  elsewhere?(request: Request, body: string): Promise<Response>;
};

/** This server's own records cannot be read or written. Nothing was sent to the phone. */
export class Unreachable extends Failure {
  constructor() {
    super("records", 0);
  }
}

let keys: { from: string; keys: Keys } | undefined;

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
export const later = () => answer(503, "try later", { "retry-after": "60" });

const ready = (side: Side, platform: string) => platform === "ios" ? !!side.apple : !!side.account;

/** What a registration seals, or null when the body cannot be a token of that platform. */
function registration(body: string, platform: string, day: number): Sealed | null {
  if (platform === "android") {
    return /^[\w:-]{20,}$/.test(body) ? { platform: "android", token: body, generation: 0, issued: day } : null;
  }
  // An APNs device token in hex. "sandbox:" marks a build run from Xcode.
  const ios = /^(sandbox:)?((?:[0-9a-fA-F]{2}){32,})$/.exec(body);
  return ios ? { platform: "ios", token: ios[2].toLowerCase(), sandbox: !!ios[1], generation: 0, issued: day } : null;
}

async function handle(request: Request, side: Side): Promise<Response> {
  const { pathname, search } = new URL(request.url);
  const [, version, action, name, ...rest] = pathname.split("/");
  const signal: Signal | undefined = Object.hasOwn(SIGNALS, name ?? "") ? SIGNALS[name] : undefined;
  const known = version === "v1" && rest.length === 0 && (
    (action === "register" && (name === "android" || name === "ios")) || (action === "wake" && signal) || (action === "revoke" && name === undefined));
  if (!known) return answer(404, "not found");
  if (request.method !== "POST") return answer(405, "post only", { allow: "POST" });
  if (search) return answer(400, "invalid");
  // Our own message came back: Cloudflare is still skipping the Worker it was meant for.
  const from = request.headers.get(FROM);
  if (from === side.name) return answer(421, "still here");
  if (!side.sealKey) return answer(503, "not set up");
  // Each platform needs its own key. Without one, only that platform's phones are turned away.
  if (action === "register" && !ready(side, name)) return answer(503, "not set up");
  if (keys?.from !== side.sealKey) keys = { from: side.sealKey, keys: await deriveKeys(side.sealKey) };
  const mine = keys.keys;
  const now = Date.now();
  const day = today(now);

  if (action === "register" && !(await side.allow(network(request.headers.get("cf-connecting-ip") ?? "")))) {
    return answer(429, "slow down", { "retry-after": "60" });
  }
  const body = (await read(request, action === "register" ? MAX_TOKEN : MAX_HANDLE)) ?? "";
  try {
    if (action === "register") {
      const phone = registration(body, name, day);
      if (!phone) return answer(400, "invalid");
      phone.generation = await side.generation(await phoneName(mine, phone.token));
      return answer(201, await seal(mine, phone));
    }

    // The body is the handle and nothing else. Any extra character breaks its seal.
    const phone = await open(mine, body);
    if (!phone) return answer(400, "invalid");
    if (day > phone.issued + LIFE_DAYS) return answer(410, "gone");
    const record = await phoneName(mine, phone.token);
    // A revocation needs no key, so a phone can always leave.
    if (signal && !ready(side, phone.platform)) return answer(503, "not set up");
    if (!signal) return (await side.revoke(record, phone.generation, from ? null : body)) ? answer(204) : answer(410, "gone");

    const verdict = await side.spend(record, phone, signal.volume);
    if (verdict === "gone") return answer(410, "gone");
    if (verdict === "unsure") return later();
    if (verdict === "limit") {
      return answer(429, "daily limit", { "retry-after": String(Math.ceil((midnightAfter(day) - now) / 1000)) });
    }
    const result = phone.platform === "ios"
      ? await sendApple(side.apple!, side.apple!.post, phone.token, phone.sandbox, name)
      : await send(JSON.parse(side.account!), phone.token, signal);
    return result === "sent" ? answer(204) : answer(410, "gone");
  } catch (e) {
    if (e instanceof Unreachable && side.elsewhere && !from) return side.elsewhere(request, body);
    throw e;
  }
}

export async function respond(request: Request, side: Side): Promise<Response> {
  try {
    return await handle(request, side);
  } catch (e) {
    // Other errors can quote their input, so only their kind is printed.
    console.error(e instanceof Failure ? e.message : "failed: " + (e instanceof Error ? e.name : "unknown"));
    return later();
  }
}
