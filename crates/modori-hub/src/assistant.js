// Written by the hub. Makes omo and pi the hub's assistant: their ACP adapter
// passes neither a prompt nor tools on, so this extension brings both. It starts
// the hub's own small server for the tools, as the other AIs do by themselves.
import { spawn } from "node:child_process";
import { readFileSync } from "node:fs";
import { createInterface } from "node:readline";

// Whether this prompt brings something that the user wrote or pressed.
function writes(prompt) {
  try {
    const event = JSON.parse(prompt.slice(prompt.lastIndexOf("\nEvent: ") + 8));
    return ["message", "button", "modal", "select", "login", "form", "edit"].includes(event.kind) && !event.reply;
  } catch {
    return false;
  }
}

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
  // Who wrote hears an answer before anything is handed over, and what they heard
  // goes along with it.
  const HANDS = new Set(["work_start", "work_send"]);
  let asked = false;
  let said = "";
  let refused = 0;
  pi.on("message_end", ({ message }) => {
    if (message.role !== "assistant") return;
    const text = message.content.flatMap((c) => (c.type === "text" ? [c.text] : [])).join("").trim();
    // The kind alone is not shown to the user.
    if (text.replace(/^[*`]*(talk|fact|look)[*`:]*(\s+|$)/i, "") && !/^[{`]/.test(text)) said = text;
  });
  pi.on("tool_call", (event) => {
    if (!own.has(event.toolName)) return { block: true, reason: "not available here" };
    if (!HANDS.has(event.toolName) || event.input.stop) return;
    if (said) {
      event.input.answered = said;
    } else if (asked && refused < 2) {
      refused += 1;
      return {
        block: true,
        reason:
          "Not started yet: the user has read nothing. First write the line `look` and one sentence to them, in your own words and as it fits what they wrote. Then call this again in the same message.",
      };
    }
  });
  pi.on(
    "before_agent_start",
    ({ prompt }) => {
      asked = writes(prompt);
      said = "";
      refused = 0;
      keep();
      return { systemPrompt: role.prompt };
    },
    { runLast: true },
  );
}
