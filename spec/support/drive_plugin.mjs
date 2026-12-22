// Loads a generated plugin and hands it events the way its agent does, then
// prints what it answered. Not the real agent: only the parts of each API
// that the plugin uses, as the agent's documentation describes them.
//
//   node drive_plugin.mjs AGENT PLUGIN CWD < [[event, payload], ...]
import { readFileSync } from "node:fs"
import { pathToFileURL } from "node:url"

const [agent, plugin, cwd] = process.argv.slice(2)
const steps = JSON.parse(readFileSync(0, "utf8"))
const loaded = (await import(pathToFileURL(plugin))).default
const handlers = {}
const effects = []
const on = (name, handler) => (handlers[name] = handler)

const drivers = {
  async pi() {
    loaded({ on, sendMessage: (message) => effects.push(["sendMessage", message.content]) })
    const ctx = {
      cwd,
      hasUI: true,
      ui: { notify: (text) => effects.push(["notify", text]) },
      sessionManager: { getSessionId: () => "s1", getSessionFile: () => undefined },
    }
    return async (name, event) => [await handlers[name](event, ctx), event]
  },
  async amp() {
    const thread = { cancel: async () => effects.push(["cancel"]) }
    const uri = (path) => ({ toString: () => `file://${path}`, path })
    loaded({
      on,
      logger: { log() {} },
      system: { workspaceRoot: uri(cwd) },
      helpers: {
        shellCommandFromToolCall: (event) => (event.tool === "shell_command" ? { command: event.input.cmd } : null),
        filesModifiedByToolCall: (event) => event.input.files?.map(uri) ?? null,
        filePathFromURI: (file) => file.path,
      },
    })
    const ctx = { thread, ui: { notify: async (text) => effects.push(["notify", text]) } }
    return async (name, event) => [handlers[name] ? await handlers[name]({ thread: { id: "t1" }, ...event }, ctx) : "unheard", event]
  },
  async opencode() {
    await loaded.setup({ location: { directory: cwd }, tool: { hook: async (name, handler) => on(name, handler) } })
    return async (name, event) => {
      try {
        return [await handlers[name](event), event]
      } catch (error) {
        return [{ thrown: error.message }, event]
      }
    }
  },
}

const send = await drivers[agent]()
const answers = []
for (const [name, event] of steps) {
  const [answer, after] = await send(name, { sessionID: "s1", ...event })
  answers.push({ answer: answer ?? null, event: after })
}
console.log(JSON.stringify({ answers, effects }))
