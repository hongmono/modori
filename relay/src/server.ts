// The relay on a machine of our own, behind the same address. Cloudflare sends requests here
// while the Worker's daily limit is used up. Needs Node 24 or newer and no packages.
import { readFileSync } from "node:fs";
import { createServer, type IncomingMessage } from "node:http";
import { type ClientHttp2Session, connect, constants } from "node:http2";
import { Readable } from "node:stream";
import { DatabaseSync } from "node:sqlite";
import { type Post, settings } from "./apns.ts";
import { today } from "./handle.ts";
import { fresh, revoke, spend, type State, tidy } from "./quota.ts";
import { FROM, later, respond, type Side } from "./relay.ts";

/** As on Cloudflare: registrations per network and minute. Kept in memory only. */
const REGISTER = 10;
const NETWORKS = 10_000;
/** Beyond this the machine's other services come first. */
const BUSY = 100;
const MINUTE = 60_000;

type Settings = {
  file: string; sealKey: string; account?: string; primary: string;
  /** The same names as the Worker's secrets. Without them only Android phones are served. */
  apns?: { key?: string; keyId?: string; team?: string; topic?: string };
  /** Tests give their own. */
  post?: Post;
};

/**
 * Node's fetch has no HTTP/2, and APNs speaks nothing else. One connection per host, kept open
 * as Apple asks, and opened again after Apple or the network closes it. `origin` lets a test
 * point the host somewhere else.
 */
export function viaHttp2(origin = (host: string) => `https://${host}`): Post & { close(): void } {
  const sessions = new Map<string, ClientHttp2Session>();
  const session = (host: string) => {
    const open = sessions.get(host);
    if (open && !open.closed && !open.destroyed) return open;
    const made = connect(origin(host));
    sessions.set(host, made);
    const forget = () => sessions.get(host) === made && sessions.delete(host);
    // The error itself can quote the address, so it is not printed. The request fails on its own.
    made.on("error", forget).on("close", forget).on("goaway", forget);
    // Idle for an hour: let it go. It is opened again on the next push.
    made.setTimeout(3600_000, () => made.close());
    made.unref();
    return made;
  };
  const post = (url: string, headers: Record<string, string>, body: string) => new Promise<{ status: number; reason?: string }>((done, fail) => {
    const { host, pathname } = new URL(url);
    const request = session(host).request({ ":method": "POST", ":path": pathname, ...headers });
    request.setTimeout(10_000, () => request.close(constants.NGHTTP2_CANCEL));
    let status = 0;
    let text = "";
    request.setEncoding("utf8");
    request.on("response", (h) => void (status = Number(h[":status"])));
    request.on("data", (chunk: string) => void (text = (text + chunk).slice(0, 4096)));
    request.on("error", fail);
    // Always last, also after a timeout. A promise settles once, so a late call does nothing.
    request.on("close", () => {
      if (!status) return fail(new Error("closed"));
      let reason: unknown;
      try {
        reason = JSON.parse(text).reason;
      } catch {}
      done({ status, reason: typeof reason === "string" ? reason : undefined });
    });
    request.end(body);
  });
  return Object.assign(post, { close: () => sessions.forEach((s) => s.close()) });
}

export class Backup {
  private db: DatabaseSync;
  private since: number;
  private networks = new Map<string, number>();
  private busy = 0;
  private settling = false;
  private side: Side;
  private primary: string;

  constructor({ file, sealKey, account, primary, apns, post }: Settings) {
    this.primary = primary;
    this.db = new DatabaseSync(file);
    this.db.exec(`
      PRAGMA journal_mode = DELETE; PRAGMA synchronous = FULL; PRAGMA secure_delete = ON;
      CREATE TABLE IF NOT EXISTS about (since INTEGER NOT NULL) STRICT;
      CREATE TABLE IF NOT EXISTS phones (
        name TEXT PRIMARY KEY, day INTEGER NOT NULL, loud INTEGER NOT NULL, quiet INTEGER NOT NULL,
        generation INTEGER NOT NULL, revoked INTEGER NOT NULL) STRICT, WITHOUT ROWID;
      CREATE TABLE IF NOT EXISTS owed (
        name TEXT PRIMARY KEY, generation INTEGER NOT NULL, handle TEXT NOT NULL) STRICT, WITHOUT ROWID;
    `);
    this.db.prepare("INSERT INTO about SELECT ? WHERE NOT EXISTS (SELECT 1 FROM about)").run(today(Date.now()));
    this.since = (this.db.prepare("SELECT since FROM about").get() as { since: number }).since;
    this.side = {
      name: "backup",
      sealKey,
      account,
      apple: apns && settings(apns.key, apns.keyId, apns.team, apns.topic, post ?? viaHttp2()),
      allow: (network) => {
        const used = this.networks.get(network) ?? 0;
        if (used >= REGISTER || (!used && this.networks.size >= NETWORKS)) return false;
        this.networks.set(network, used + 1);
        return true;
      },
      generation: (phone) => this.state(phone).generation,
      spend: (phone, { generation, issued }, volume) => {
        const before = this.state(phone);
        // This file began after the handle, so a revocation may have been missed or lost with an older file.
        if (issued <= this.since && generation >= before.generation) return "unsure";
        const [verdict, after] = spend(before, generation, volume, today(Date.now()));
        if (after !== before) this.save(phone, after);
        return verdict;
      },
      revoke: (phone, generation, tell) => this.together(() => {
        const before = this.state(phone);
        const after = revoke(before, generation, today(Date.now()));
        if (after !== before) this.save(phone, after);
        // Only the newest handle proves every revocation before it.
        if (tell) {
          this.db.prepare(`INSERT INTO owed VALUES (?, ?, ?) ON CONFLICT (name) DO UPDATE
            SET generation = excluded.generation, handle = excluded.handle WHERE excluded.generation > generation`).run(phone, generation, tell);
        }
        return after !== before;
      }),
    };
  }

  private state(phone: string): State {
    const row = this.db.prepare("SELECT day, loud, quiet, generation, revoked FROM phones WHERE name = ?").get(phone);
    return row ? { ...(row as State) } : fresh;
  }
  private save(phone: string, s: State) {
    this.db.prepare("INSERT OR REPLACE INTO phones VALUES (?, ?, ?, ?, ?, ?)").run(phone, s.day, s.loud, s.quiet, s.generation, s.revoked);
  }
  private together<T>(work: () => T): T {
    this.db.exec("BEGIN IMMEDIATE");
    try {
      const result = work();
      this.db.exec("COMMIT");
      return result;
    } catch (e) {
      this.db.exec("ROLLBACK");
      throw e;
    }
  }

  async answer(request: Request): Promise<Response> {
    if (this.busy >= BUSY) return later();
    this.busy++;
    try {
      return await respond(request, this.side);
    } finally {
      this.busy--;
    }
  }

  /** What Cloudflare does with an alarm for each phone. */
  tidy() {
    const day = today(Date.now());
    this.together(() => {
      // day is 0 for a row that only marks a revocation.
      for (const row of this.db.prepare("SELECT name, day FROM phones WHERE day < ?").all(day) as { name: string; day: number }[]) {
        const rest = tidy(this.state(row.name), day);
        if (rest && !row.day) continue;
        if (rest) this.save(row.name, rest.state);
        else this.db.prepare("DELETE FROM phones WHERE name = ?").run(row.name);
      }
    });
  }
  forgetNetworks() {
    this.networks.clear();
  }

  /** Passes on the revocations taken here, until the Worker itself confirms each one. */
  async settle() {
    if (this.settling) return;
    this.settling = true;
    try {
      await this.passOn();
    } finally {
      this.settling = false;
    }
  }
  private async passOn() {
    const owed = this.db.prepare("SELECT name, generation, handle FROM owed").all() as { name: string; generation: number; handle: string }[];
    for (const { name, generation, handle } of owed) {
      const { status } = await fetch(`${this.primary}/v1/revoke`, {
        method: "POST", body: handle, headers: { [FROM]: "backup" }, redirect: "manual", signal: AbortSignal.timeout(10_000),
      }).catch(() => ({ status: 0 }));
      if (status !== 204 && status !== 410) return;
      this.db.prepare("DELETE FROM owed WHERE name = ? AND generation = ?").run(name, generation);
    }
  }
  close() {
    this.db.close();
  }
}

function incoming(req: IncomingMessage) {
  const body = req.method === "GET" || req.method === "HEAD" ? undefined : Readable.toWeb(req);
  const headers = new Headers();
  for (const name of [FROM, "cf-connecting-ip"]) {
    const value = req.headers[name];
    if (typeof value === "string") headers.set(name, value);
  }
  return new Request(`http://relay${req.url}`, { method: req.method, headers, body, duplex: "half" } as RequestInit);
}

export function listen(backup: Backup, port: number) {
  const server = createServer({ requestTimeout: 15_000, headersTimeout: 10_000 }, async (req, res) => {
    let answer: Response;
    try {
      answer = await backup.answer(incoming(req));
    } catch {
      answer = later();
    }
    res.writeHead(answer.status, Object.fromEntries(answer.headers as any)).end(await answer.text());
  });
  return server.listen(port);
}

if (import.meta.main) {
  const { SEAL_KEY_FILE, FCM_SERVICE_ACCOUNT_FILE, DATABASE, PRIMARY, PORT, APNS_KEY_FILE, APNS_KEY_ID, APNS_TEAM_ID, APNS_TOPIC } = process.env;
  if (!SEAL_KEY_FILE || !FCM_SERVICE_ACCOUNT_FILE || !DATABASE || !PRIMARY) {
    throw new Error("SEAL_KEY_FILE, FCM_SERVICE_ACCOUNT_FILE, DATABASE and PRIMARY are required");
  }
  const backup = new Backup({
    file: DATABASE, primary: PRIMARY,
    sealKey: readFileSync(SEAL_KEY_FILE, "utf8").trim(), account: readFileSync(FCM_SERVICE_ACCOUNT_FILE, "utf8"),
    // Optional, as on Cloudflare: without them iPhones get "not set up".
    apns: { key: APNS_KEY_FILE && readFileSync(APNS_KEY_FILE, "utf8"), keyId: APNS_KEY_ID, team: APNS_TEAM_ID, topic: APNS_TOPIC },
  });
  backup.tidy();
  const server = listen(backup, Number(PORT ?? 8080));
  const timer = setInterval(() => {
    backup.forgetNetworks();
    backup.tidy();
    backup.settle().catch((e) => console.error("settle: " + e.name));
  }, MINUTE);
  for (const signal of ["SIGTERM", "SIGINT"]) {
    process.once(signal, () => {
      clearInterval(timer);
      server.close(() => backup.close());
      server.closeIdleConnections();
    });
  }
}
