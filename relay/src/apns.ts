// The only messages this relay can send to an iPhone. Like fcm.ts, they are constants: nothing
// a hub sends reaches them. The custom keys match the ones Android gets.
import { Failure } from "./fcm.ts";

/** What the operator sets. The key is the .p8 file's text. */
export type Apple = { key: string; keyId: string; team: string; topic: string };
export const TOPIC = "net.modori.assistant";

/**
 * APNs speaks only HTTP/2. A Worker's fetch reaches it through Cloudflare's own proxy, which
 * talks HTTP/2 to Apple. Node's fetch does not, so the backup brings node:http2 instead.
 */
export type Post = (url: string, headers: Record<string, string>, body: string) => Promise<{ status: number; reason?: string }>;

/** Nothing unless the key, its id and the team are all set. The topic has a default. */
export function settings(key: string | undefined, keyId: string | undefined, team: string | undefined, topic: string | undefined, post: Post) {
  if (!key?.trim() || !keyId?.trim() || !team?.trim()) return undefined;
  return { key, keyId: keyId.trim(), team: team.trim(), topic: topic?.trim() || TOPIC, post };
}

const TIMEOUT = 10_000;
const PRODUCTION = "api.push.apple.com";
/** Only for builds run from Xcode. TestFlight and the App Store use production. */
const SANDBOX = "api.sandbox.push.apple.com";
/** Apple refuses a token older than an hour, and one replaced more often than every 20 minutes. */
const REFRESH = 50 * 60_000;
const SOONEST = 20 * 60_000;

type Kind = { type: "alert" | "background"; priority: "10" | "5"; keep: number; payload: object };
/**
 * `message` is a visible alert, so that the app's Notification Service Extension can wake and
 * replace it with what the hub has. Apple keeps it for a day while the phone is off.
 * `reads` and `widgets` are silent and kept by nobody: the app syncs anyway when it opens.
 */
export const APPLE: Record<string, Kind> = {
  message: {
    type: "alert", priority: "10", keep: 86_400,
    payload: { aps: { alert: { body: "새 소식이 있어요" }, sound: "default", "mutable-content": 1 }, messageId: "1" },
  },
  reads: { type: "background", priority: "5", keep: 0, payload: { aps: { "content-available": 1 }, syncReads: "1" } },
  widgets: { type: "background", priority: "5", keep: 0, payload: { aps: { "content-available": 1 }, syncWidgets: "1" } },
};

/** For a Worker. Its fetch has HTTP/2 to Apple through Cloudflare, see README.md. */
export const viaFetch: Post = async (url, headers, body) => {
  const answer = await fetch(url, { method: "POST", headers, body, signal: AbortSignal.timeout(TIMEOUT) });
  const problem = await answer.json<{ reason?: unknown }>().catch(() => null);
  return { status: answer.status, reason: typeof problem?.reason === "string" ? problem.reason : undefined };
};

// Kept in memory only, per running copy. `from` names the key it was made with.
let signed: { from: string; token: string; at: number; good: boolean } | undefined;

const base64url = (bytes: Uint8Array) =>
  btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
const part = (value: object) => base64url(new TextEncoder().encode(JSON.stringify(value)));

async function authorize(apple: Apple) {
  const from = apple.keyId + "\n" + apple.team + "\n" + apple.key;
  const now = Date.now();
  if (signed?.from === from) {
    if (signed.good && now - signed.at < REFRESH) return signed.token;
    // Apple refused it. A new one this soon would be refused for coming too often.
    if (now - signed.at < SOONEST) throw new Failure("apns-token", 403);
  }
  let key: CryptoKey;
  try {
    const pem = apple.key.replace(/-----[^-]+-----|\s/g, "");
    key = await crypto.subtle.importKey(
      "pkcs8", Uint8Array.from(atob(pem), (c) => c.charCodeAt(0)), { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"],
    );
  } catch {
    throw new Failure("apns-key", 0);
  }
  const claim = part({ alg: "ES256", kid: apple.keyId }) + "." + part({ iss: apple.team, iat: Math.floor(now / 1000) });
  // WebCrypto gives r and s side by side, which is what a JWT wants.
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(claim));
  signed = { from, token: claim + "." + base64url(new Uint8Array(signature)), at: now, good: true };
  return signed.token;
}

/**
 * Like Google's answers in fcm.ts, a refusal that may be this relay's own fault must not cost
 * a hub its handle. "gone" only when Apple says the token itself is dead.
 */
export async function sendApple(apple: Apple, post: Post, token: string, sandbox: boolean, name: string): Promise<"sent" | "gone"> {
  const kind = APPLE[name];
  const bearer = await authorize(apple);
  const expiration = kind.keep ? String(Math.floor(Date.now() / 1000) + kind.keep) : "0";
  let answer: { status: number; reason?: string };
  try {
    answer = await post(`https://${sandbox ? SANDBOX : PRODUCTION}/3/device/${token}`, {
      authorization: `bearer ${bearer}`,
      "apns-topic": apple.topic,
      "apns-push-type": kind.type,
      "apns-priority": kind.priority,
      "apns-expiration": expiration,
      "content-type": "application/json",
    }, JSON.stringify(kind.payload));
  } catch {
    throw new Failure("apns", 0);
  }
  const { status, reason } = answer;
  if (status === 200) return "sent";
  if (status === 410) return "gone";
  // DeviceTokenNotForTopic also follows a wrong APNS_TOPIC, which must not cost every phone its handle.
  if (status === 400 && reason === "BadDeviceToken") return "gone";
  if (status === 403 && (reason === "ExpiredProviderToken" || reason === "InvalidProviderToken") && signed?.token === bearer) {
    signed.good = false;
  }
  throw new Failure("apns", status);
}

/** Tests only: forget the signed token as a new copy of the Worker would. */
export const forgetToken = () => void (signed = undefined);
