// Signs pi or omo in without a terminal, for `care.rs`. It writes one JSON object
// a line: `url` to open, then `end`. The code that the page shows is read from a
// line of standard input. The login itself is that of pi and omo, and only they
// keep what comes of it.
import { spawn } from "node:child_process";
import { createInterface } from "node:readline";
import { pathToFileURL } from "node:url";

const [kind, program] = process.argv.slice(2);
const say = (v) => process.stdout.write(JSON.stringify(v) + "\n");
const typed = createInterface({ input: process.stdin })[Symbol.asyncIterator]();
const code = async () => (await typed.next()).value ?? "";
const end = (ok, error) => {
  say({ type: "end", ok, error: error && String(error.message ?? error) });
  process.exit(0);
};

if (kind === "pi") {
  // `program` is the main module of the package.
  const { ModelRuntime } = await import(pathToFileURL(program));
  const runtime = await ModelRuntime.create();
  const interaction = {
    signal: new AbortController().signal,
    // The page shows a code instead of coming back to this computer.
    prompt: async (p) => (p.type === "select" ? "copy_code" : code()),
    notify: (e) => e.type === "auth_url" && say({ type: "url", url: e.url }),
  };
  runtime.login("anthropic", "oauth", interaction).then(() => end(true), (e) => end(false, e));
} else {
  const provider = "anthropic-subscription";
  const omo = spawn(program, ["--mode", "rpc", "--no-session"], { stdio: ["pipe", "pipe", "ignore"] });
  const send = (v) => omo.stdin.write(JSON.stringify(v) + "\n");
  const done = (ok, error) => {
    omo.kill();
    end(ok, error);
  };
  omo.on("error", (e) => end(false, e));
  omo.on("exit", () => end(false, "omo ended"));
  send({ id: "login", type: "login_start", provider });
  for await (const line of createInterface({ input: omo.stdout })) {
    let v;
    try {
      v = JSON.parse(line);
    } catch {
      continue;
    }
    const answer = (value) => send({ type: "extension_ui_response", id: v.id, value });
    if (v.type === "extension_ui_request" && v.method === "select") answer("copy_code");
    else if (v.type === "extension_ui_request" && v.method === "input") code().then(answer);
    else if (v.type === "auth_login_url") say({ type: "url", url: v.url });
    else if (v.type === "auth_login_end") done(v.success, v.error);
    else if (v.type === "response" && v.id === "login" && !v.success) done(false, v.error);
  }
}
