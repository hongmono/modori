// The only messages this relay can send. They are constants: nothing a hub sends reaches them.
// The keys match what the app's HubPush already understands.
import type { Volume } from "./quota.ts";

export const SIGNALS: Record<string, { volume: Volume; priority: "high" | "normal"; data: Record<string, string> }> = {
  message: { volume: "loud", priority: "high", data: { messageId: "1" } },
  reads: { volume: "quiet", priority: "normal", data: { syncReads: "1" } },
  widgets: { volume: "quiet", priority: "normal", data: { syncWidgets: "1" } },
};
export type Signal = (typeof SIGNALS)[string];

type Account = { project_id: string; client_email: string; private_key: string };
const TIMEOUT = 10_000;
const GOOGLE = "https://oauth2.googleapis.com/token";

// Kept in memory only, per running copy of the Worker.
let access: { token: string; until: number } | undefined;

const base64url = (bytes: Uint8Array) =>
  btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
const part = (value: object) => base64url(new TextEncoder().encode(JSON.stringify(value)));

async function authorize(account: Account) {
  if (access && access.until > Date.now()) return access.token;
  const pem = account.private_key.replace(/-----[^-]+-----|\s/g, "");
  const key = await crypto.subtle.importKey(
    "pkcs8", Uint8Array.from(atob(pem), (c) => c.charCodeAt(0)),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"],
  );
  const iat = Math.floor(Date.now() / 1000);
  const claim = part({ alg: "RS256", typ: "JWT" }) + "." + part({
    iss: account.client_email, scope: "https://www.googleapis.com/auth/firebase.messaging", aud: GOOGLE, iat, exp: iat + 3600,
  });
  const signature = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(claim));
  const answer = await fetch(GOOGLE, {
    method: "POST",
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: claim + "." + base64url(new Uint8Array(signature)),
    }),
    signal: AbortSignal.timeout(TIMEOUT),
  });
  if (!answer.ok) throw new Failure("sign-in", answer.status);
  const { access_token, expires_in } = await answer.json<{ access_token: string; expires_in: number }>();
  access = { token: access_token, until: Date.now() + (expires_in - 300) * 1000 };
  return access_token;
}

/** Carries a step and a status only, so it is safe to print. */
export class Failure extends Error {
  constructor(step: string, status: number) {
    super(`${step} ${status}`);
  }
}

/** "gone" means the phone will never answer to this token again. Throws when Google did not accept the message. */
export async function send(account: Account, token: string, { priority, data }: Signal): Promise<"sent" | "gone"> {
  const bearer = await authorize(account);
  const answer = await fetch(
    `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(account.project_id)}/messages:send`,
    {
      method: "POST",
      headers: { authorization: `Bearer ${bearer}`, "content-type": "application/json" },
      body: JSON.stringify({ message: { token, android: { priority }, data } }),
      signal: AbortSignal.timeout(TIMEOUT),
    },
  );
  if (answer.ok) return "sent";
  if (answer.status === 401) access = undefined;
  const problem = await answer.json<{ error?: { details?: Detail[] } }>().catch(() => null);
  if (problem?.error?.details?.some(dead)) return "gone";
  throw new Failure("send", answer.status);
}

type Detail = { errorCode?: string; fieldViolations?: { field?: string }[] };
/**
 * A bare 400 or 404 can also mean that this relay is set up wrong, and a hub deletes its
 * handle on "gone". So believe only an answer that names the token.
 */
const dead = (d: Detail) =>
  d.errorCode === "UNREGISTERED" || d.errorCode === "SENDER_ID_MISMATCH" ||
  !!d.fieldViolations?.some((v) => v.field === "message.token");
