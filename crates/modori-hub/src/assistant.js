// Written by the hub. Makes omo and pi the hub's assistant: their ACP adapter
// passes neither a prompt nor tools on, so this extension brings both. It starts
// the hub's own small server for the tools, as the other AIs do by themselves.
import { spawn } from "node:child_process";
import { readFileSync } from "node:fs";
import { createInterface } from "node:readline";

export default async function (pi) {
  const role = JSON.parse(readFileSync(process.env.MODORI_ASSISTANT_ROLE, "utf8"));
  const hub = spawn(role.command, role.args, {
    env: { ...process.env, ...role.env },
    stdio: ["pipe", "pipe", "ignore"],
  });
  const waiting = new Map();
  let last = 0;
  let gone = false;
  const end = () => {
    gone = true;
    for (const answer of waiting.values()) answer({ error: { message: "the hub's tools have ended" } });
    waiting.clear();
  };
  hub.on("error", end);
  hub.on("exit", end);
  hub.stdin.on("error", () => {});
  createInterface({ input: hub.stdout }).on("line", (line) => {
    const v = JSON.parse(line);
    const answer = waiting.get(v.id);
    waiting.delete(v.id);
    answer?.(v);
  });
  const call = (method, params) =>
    new Promise((done, fail) => {
      if (gone) return fail(new Error("the hub's tools have ended"));
      const id = ++last;
      waiting.set(id, (v) => (v.error ? fail(new Error(v.error.message)) : done(v.result)));
      hub.stdin.write(JSON.stringify({ jsonrpc: "2.0", id, method, params }) + "\n");
    });

  await call("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "pi", version: "1" } });
  const { tools } = await call("tools/list", {});
  for (const tool of tools) {
    pi.registerTool({
      name: tool.name,
      label: tool.name,
      description: tool.description,
      parameters: tool.inputSchema,
      async execute(_id, args) {
        const result = await call("tools/call", { name: tool.name, arguments: args });
        const text = result.content.map((c) => c.text).join("\n");
        if (result.isError) throw new Error(text);
        return { content: [{ type: "text", text }], details: {} };
      },
    });
  }
  pi.on("session_shutdown", () => {
    hub.kill();
  });
  // The foreman keeps all that omo has, and gets the hub's tools beside it.
  if (!role.reading) {
    pi.on("before_agent_start", (event) => ({ systemPrompt: event.systemPrompt + "\n\n" + role.prompt }));
    return;
  }
  // Its own tools stay away, also when another extension turns them on.
  const own = new Set([...role.reading, ...tools.map((t) => t.name)]);
  const keep = () => pi.setActiveTools([...own]);
  pi.on("session_start", keep);
  pi.on("tool_call", (event) => (own.has(event.toolName) ? undefined : { block: true, reason: "not available here" }));
  pi.on(
    "before_agent_start",
    () => {
      keep();
      return { systemPrompt: role.prompt };
    },
    { runLast: true },
  );
}
