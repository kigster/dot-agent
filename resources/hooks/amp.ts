export const description = "Runs the hooks declared in your dot-agent profile"

const MAX_CONTINUATIONS = 5

/** The input field that holds `value`, or no way back when none does. */
function renamed(claude: string, value: string, input: Fields): Record<string, string> | undefined {
  const own = Object.keys(input).find((key) => input[key] === value)
  return own === undefined ? undefined : { [claude]: own }
}

function callsOf(amp: any, event: any, cwd: string): Call[] {
  const input: Fields = event.input ?? {}
  const shell = amp.helpers.shellCommandFromToolCall(event)
  if (shell) {
    const { command } = shell
    return [{ names: ["Bash", event.tool], input: { ...input, command }, renamed: renamed("command", command, input) }]
  }
  const files = amp.helpers.filesModifiedByToolCall(event) ?? []
  if (files.length === 0) return [{ names: [event.tool], input: { ...input }, renamed: {} }]
  const name = event.tool === "create_file" ? "Write" : "Edit"
  return files.map((file: any) => {
    const path = resolve(cwd, amp.helpers.filePathFromURI(file))
    const back = files.length === 1 ? renamed("file_path", path, input) : undefined
    return { names: [name, event.tool], input: { ...input, file_path: path }, renamed: back }
  })
}

export default function (amp: any) {
  const root = amp.system.workspaceRoot
  const cwd = root ? amp.helpers.filePathFromURI(root) : process.cwd()
  const starting = new Map<string, Promise<string[]>>()
  const continued = new Map<string, { count: number; message: string }>()
  const base = (event: any): Fields => ({ session_id: event.thread.id, cwd })
  const say = async (ctx: any, text: string) => {
    try {
      await ctx.ui.notify(text)
    } catch {
      amp.logger.log(text)
    }
  }

  // Amp adds no text to a thread that starts, so the context waits for its first prompt.
  amp.on("session.start", async (event: any, ctx: any) => {
    const verdict = dispatch("SessionStart", ["startup"], { ...base(event), source: "startup" })
    starting.set(event.thread.id, verdict.then((done) => done.context))
    const { block } = await verdict
    if (block !== undefined) await say(ctx, block)
  })

  amp.on("agent.start", async (event: any, ctx: any) => {
    // The message a Stop hook sent back is not a prompt.
    if (continued.get(event.thread.id)?.message === event.message) return {}
    continued.delete(event.thread.id)
    const context = (await starting.get(event.thread.id)) ?? []
    const verdict = await dispatch("UserPromptSubmit", undefined, { ...base(event), prompt: event.message })
    if (verdict.block !== undefined) {
      await say(ctx, verdict.block)
      await ctx.thread.cancel()
      return {}
    }
    starting.delete(event.thread.id)
    const content = [...context, ...verdict.context].join("\n")
    return content ? { message: { content, display: false } } : {}
  })

  // Amp wants an answer to every tool call, and none of the answers means "no opinion".
  // So the plugin listens only when there is a hook that may have to say no.
  if (HOOKS.PreToolUse) {
    amp.on("tool.call", async (event: any) => {
      try {
        const verdict = await beforeTool(event.toolUseID, callsOf(amp, event, cwd), base(event))
        if (verdict.block !== undefined) return { action: "reject-and-continue", message: verdict.block }
        return verdict.updated ? { action: "modify", input: verdict.updated } : { action: "allow" }
      } catch (error) {
        return { action: "reject-and-continue", message: `the hooks could not judge this call: ${error}` }
      }
    })
  }

  amp.on("tool.result", async (event: any) => {
    if (event.status === "cancelled") return
    const calls = callsOf(amp, event, cwd)
    if (event.status === "error") {
      const text = await afterTool("PostToolUseFailure", event.toolUseID, calls, { ...base(event), error: event.error ?? "" })
      if (text === undefined) return
      return { status: "error", error: withText(event.error ?? "", text), output: event.output }
    }
    const text = await afterTool("PostToolUse", event.toolUseID, calls, { ...base(event), tool_response: event.output })
    return text === undefined ? undefined : { status: "done", output: withText(event.output ?? "", text) }
  })

  amp.on("agent.end", async (event: any) => {
    if (event.status !== "done") return
    const id = event.thread.id
    const reply = event.messages.findLast((entry: any) => entry.role === "assistant")
    const text = (reply?.content ?? []).flatMap((part: any) => (part.type === "text" ? [part.text] : [])).join("\n")
    const count = continued.get(id)?.count ?? 0
    const verdict = await dispatch("Stop", undefined, {
      ...base(event),
      stop_hook_active: count > 0,
      last_assistant_message: text,
    })
    const reasons = [...(verdict.block === undefined ? [] : [verdict.block]), ...verdict.context]
    if (verdict.stop || reasons.length === 0 || count >= MAX_CONTINUATIONS) {
      continued.delete(id)
      return
    }
    const userMessage = reasons.join("\n")
    continued.set(id, { count: count + 1, message: userMessage })
    return { action: "continue", userMessage, maxContinuations: MAX_CONTINUATIONS }
  })
}
