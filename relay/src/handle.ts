// A handle is a phone's push token, sealed so that only this relay can open it.
// The relay therefore keeps no list of tokens, and a hub never sees one.

/** FCM drops an Android registration after 270 idle days. A handle lives no longer. */
export const LIFE_DAYS = 270;
export const MAX_TOKEN = 1024;
export const MAX_HANDLE = 2048;
const DAY = 86_400_000;
const VERSION = 1;

type Common = { token: string; generation: number; issued: number };
/** An iPhone's token works only on the APNs host it was made for: sandbox for builds run from Xcode. */
export type Sealed = ({ platform: "android" } & Common) | ({ platform: "ios"; sandbox: boolean } & Common);
export type Keys = { seal: CryptoKey; phone: CryptoKey };

export const today = (now: number) => Math.floor(now / DAY);
export const midnightAfter = (day: number) => (day + 1) * DAY;

const encode = (bytes: Uint8Array) =>
  btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
const decode = (text: string) =>
  Uint8Array.from(atob(text.replaceAll("-", "+").replaceAll("_", "/")), (c) => c.charCodeAt(0));

/** One secret gives two unrelated keys: one seals handles, one names the per-phone counters. */
export async function deriveKeys(secret: string): Promise<Keys> {
  const raw = Uint8Array.from(atob(secret.trim()), (c) => c.charCodeAt(0));
  if (raw.length !== 32) throw new Error("SEAL_KEY must be 32 bytes in base64");
  const root = await crypto.subtle.importKey("raw", raw, "HKDF", false, ["deriveKey"]);
  const derive = (info: string, algorithm: SubtleCryptoImportKeyAlgorithm, uses: string[]) =>
    crypto.subtle.deriveKey(
      { name: "HKDF", hash: "SHA-256", salt: new Uint8Array(), info: new TextEncoder().encode(info) },
      root, algorithm, false, uses,
    );
  return {
    seal: await derive("modori relay handle", { name: "AES-GCM", length: 256 }, ["encrypt", "decrypt"]),
    phone: await derive("modori relay phone", { name: "HMAC", hash: "SHA-256", length: 256 }, ["sign"]),
  };
}

/** The counter's name. Without SEAL_KEY it cannot be matched to a token. */
export async function phoneName(keys: Keys, token: string) {
  return encode(new Uint8Array(await crypto.subtle.sign("HMAC", keys.phone, new TextEncoder().encode(token))));
}

export async function seal(keys: Keys, s: Sealed) {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  // Android handles hold four values, as before iPhones existed. An iPhone's adds the sandbox flag.
  const fields = [s.platform, s.token, s.generation, s.issued, ...(s.platform === "ios" ? [s.sandbox ? 1 : 0] : [])];
  const plain = new TextEncoder().encode(JSON.stringify(fields));
  const box = new Uint8Array(await crypto.subtle.encrypt(cipher(iv), keys.seal, plain));
  const out = new Uint8Array(13 + box.length);
  out[0] = VERSION;
  out.set(iv, 1);
  out.set(box, 13);
  return encode(out);
}

/** Null for anything this relay did not seal, down to a single changed or added character. */
export async function open(keys: Keys, handle: string): Promise<Sealed | null> {
  if (handle.length > MAX_HANDLE || !/^[\w-]+$/.test(handle)) return null;
  try {
    const bytes = decode(handle);
    // The last character can hold unused bits. Only the spelling we issued is accepted.
    if (bytes[0] !== VERSION || encode(bytes) !== handle) return null;
    const plain = await crypto.subtle.decrypt(cipher(bytes.slice(1, 13)), keys.seal, bytes.slice(13));
    const fields = JSON.parse(new TextDecoder().decode(plain));
    const [platform, token, generation, issued, sandbox] = fields;
    if (platform === "android" && fields.length === 4) return { platform, token, generation, issued };
    if (platform === "ios" && fields.length === 5) return { platform, token, generation, issued, sandbox: sandbox === 1 };
    return null;
  } catch {
    return null;
  }
}
const cipher = (iv: Uint8Array) => ({ name: "AES-GCM", iv, additionalData: new Uint8Array([VERSION]) });
