const NAMES: Record<string, string> = {
  bash: "Bash",
  read: "Read",
  write: "Write",
  edit: "Edit",
  grep: "Grep",
  find: "Glob",
  ls: "LS",
}
const STARTS: Record<string, string> = { startup: "startup", new: "clear", resume: "resume", fork: "fork" }
const ENDS: Record<string, string> = { quit: "prompt_input_exit", new: "clear", resume: "resume", fork: "other" }
const MAX_CONTINUATIONS = 8

function callsOf(tool: string, input: Fields, cwd: string): Call[] {
  const names = NAMES[tool] ? [NAMES[tool], tool] : [tool]
  if (["read", "write", "edit"].includes(tool)) return [fileCall(names, input, "path", cwd)]
  return [{ names, input: { ...input }, renamed: {} }]
}

export default function (pi: any) {
  let prompted: string[] = []
  let continuations = 0
  let last: any

  const base = (ctx: any): Fields => ({
    session_id: ctx.sessionManager.getSessionId(),
    transcript_path: ctx.sessionManager.getSessionFile() ?? null,
    cwd: ctx.cwd,
  })
  const message = (content: string) => ({ customType: "dota-hooks", content, display: false })
  const say = (ctx: any, text: string) => (ctx.hasUI ? ctx.ui.notify(text, "warning") : console.error(text))

  async function started(source: string, ctx: any) {
    const verdict = await dispatch("SessionStart", [source], { ...base(ctx), source })
    if (verdict.block !== undefined) say(ctx, verdict.block)
    if (verdict.context.length > 0) pi.sendMessage(message(verdict.context.join("\n")))
  }

  pi.on("session_start", async (event: any, ctx: any) => {
    if (STARTS[event.reason]) await started(STARTS[event.reason], ctx)
  })

  pi.on("session_shutdown", async (event: any, ctx: any) => {
    const reason = ENDS[event.reason]
    if (reason) await dispatch("SessionEnd", [reason], { ...base(ctx), reason })
  })

  pi.on("input", async (event: any, ctx: any) => {
    if (event.source === "extension") return { action: "continue" }
    continuations = 0
    const verdict = await dispatch("UserPromptSubmit", undefined, { ...base(ctx), prompt: event.text })
    if (verdict.block !== undefined) {
      say(ctx, verdict.block)
      return { action: "handled" }
    }
    if (verdict.context.length > 0) {
      // A prompt sent while Pi works joins the running turn, which starts no agent.
      if (event.streamingBehavior) {
        pi.sendMessage(message(verdict.context.join("\n")), { deliverAs: event.streamingBehavior })
      } else {
        prompted.push(...verdict.context)
      }
    }
    return { action: "continue" }
  })

  pi.on("before_agent_start", async () => {
    if (prompted.length === 0) return
    const content = prompted.join("\n")
    prompted = []
    return { message: message(content) }
  })

  pi.on("tool_call", async (event: any, ctx: any) => {
    const verdict = await beforeTool(event.toolCallId, callsOf(event.toolName, event.input, ctx.cwd), base(ctx))
    if (verdict.block !== undefined) return { block: true, reason: verdict.block }
    if (verdict.updated) {
      for (const key of Object.keys(event.input)) delete event.input[key]
      Object.assign(event.input, verdict.updated)
    }
  })

  pi.on("tool_result", async (event: any, ctx: any) => {
    const text = event.content.flatMap((part: any) => (part.type === "text" ? [part.text] : [])).join("\n")
    const [name, extra] = event.isError
      ? ["PostToolUseFailure", { error: text }]
      : ["PostToolUse", { tool_response: { content: event.content, details: event.details } }]
    const calls = callsOf(event.toolName, event.input, ctx.cwd)
    const said = await afterTool(name as string, event.toolCallId, calls, { ...base(ctx), ...(extra as Fields) })
    if (said === undefined) return
    const patch: Fields = { content: [...event.content, { type: "text", text: said }] }
    // Pi drops the structured content of a result whose content changes, unless it is returned too.
    if (event.structuredContent !== undefined) patch.structuredContent = event.structuredContent
    return patch
  })

  pi.on("agent_end", async (event: any) => {
    last = event.messages.findLast((entry: any) => entry.role === "assistant")
  })

  pi.on("agent_before_settle", async (event: any, ctx: any) => {
    // As in Claude Code, a turn that ended on an API error is not a stop.
    if (last?.stopReason === "error" || continuations >= MAX_CONTINUATIONS) return
    const text = (last?.content ?? []).flatMap((part: any) => (part.type === "text" ? [part.text] : [])).join("\n")
    const verdict = await dispatch("Stop", undefined, {
      ...base(ctx),
      stop_hook_active: continuations > 0,
      last_assistant_message: text,
    })
    const reasons = [...(verdict.block === undefined ? [] : [verdict.block]), ...verdict.context]
    if (verdict.stop || reasons.length === 0) return
    continuations += 1
    return {
      entries: [...event.entries, { type: "custom_message", ...message(reasons.join("\n")), display: true }],
      continue: true,
    }
  })

  pi.on("session_before_compact", async (event: any, ctx: any) => {
    const trigger = event.reason === "manual" ? "manual" : "auto"
    const verdict = await dispatch("PreCompact", [trigger], {
      ...base(ctx),
      trigger,
      custom_instructions: event.customInstructions ?? "",
    })
    if (verdict.block === undefined) return
    say(ctx, verdict.block)
    return { cancel: true }
  })

  pi.on("session_compact", async (event: any, ctx: any) => {
    const trigger = event.reason === "manual" ? "manual" : "auto"
    await dispatch("PostCompact", [trigger], { ...base(ctx), trigger, compact_summary: event.compactionEntry?.summary })
    await started("compact", ctx)
  })
}
