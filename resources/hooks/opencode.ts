const NAMES: Record<string, string> = {
  shell: "Bash",
  read: "Read",
  write: "Write",
  edit: "Edit",
  glob: "Glob",
  grep: "Grep",
  webfetch: "WebFetch",
  websearch: "WebSearch",
}

function callsOf(tool: string, input: Fields, cwd: string): Call[] {
  const names = NAMES[tool] ? [NAMES[tool], tool] : [tool]
  if (["read", "write", "edit"].includes(tool)) return [fileCall(names, input, "path", cwd)]
  const files = tool === "patch" ? patched(String(input.patchText ?? "")) : []
  // A patch that cannot be read may still change files, so hooks for either kind of change see it.
  if (files.length === 0) return [{ names: tool === "patch" ? [...names, "Edit", "Write"] : names, input: { ...input }, renamed: {} }]
  return files.map(([name, path]) => ({ names: [name, tool], input: { ...input, file_path: resolve(cwd, path) } }))
}

/** Every file a patch touches: Write for one it adds, Edit for any other. */
function patched(patch: string): [string, string][] {
  const lines = patch.matchAll(/^\*\*\* (?:(Add|Update|Delete) File|Move to): (.+)$/gm)
  return [...lines].map((line) => [line[1] === "Add" ? "Write" : "Edit", line[2].trim()])
}

export default {
  id: "dota.hooks",

  async setup(ctx: any) {
    const cwd = ctx.location.directory

    await ctx.tool.hook("execute.before", async (event: any) => {
      const payload = { session_id: event.sessionID, cwd }
      const verdict = await beforeTool(event.id, callsOf(event.tool, event.input ?? {}, cwd), payload)
      if (verdict.block !== undefined) throw new Error(verdict.block)
      if (verdict.updated) event.input = verdict.updated
    })

    await ctx.tool.hook("execute.after", async (event: any) => {
      const payload = { session_id: event.sessionID, cwd }
      const calls = callsOf(event.tool, event.input ?? {}, cwd)
      if (event.status === "error") {
        await afterTool("PostToolUseFailure", event.id, calls, { ...payload, error: event.error.message })
        return
      }
      const text = await afterTool("PostToolUse", event.id, calls, { ...payload, tool_response: event.result })
      if (text === undefined) return
      const content = event.result.content ?? event.result.output ?? ""
      event.result = {
        ...event.result,
        content: Array.isArray(content) ? [...content, { type: "text", text }] : withText(content, text),
      }
    })
  },

  // OpenCode 1 calls this instead of setup(). It has another plugin API, which dota does not write for.
  async server() {
    console.error("dota hooks: this plugin needs OpenCode 2; no hook runs in OpenCode 1")
    return {}
  },
}
