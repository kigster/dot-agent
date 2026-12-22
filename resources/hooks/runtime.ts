import { spawn } from "node:child_process"
import { resolve } from "node:path"

type Fields = Record<string, any>

/** A hook handler of type command, as the configuration declares it. */
type Handler = {
  matcher: string
  command: string
  args?: string[]
  timeout?: number
  async?: boolean
  onFailure?: "continue" | "block"
}

/**
 * One tool call as a Claude Code hook knows it. `names` are what a matcher is
 * tested against. `renamed` maps each Claude field to the agent's own; a call
 * without it stands for part of a tool call, whose input cannot be rewritten.
 */
type Call = { names: string[]; input: Fields; renamed?: Record<string, string> }

/** What the hooks of one event decided, together. */
type Verdict = { block?: string; context: string[]; stop?: boolean; updated?: Fields }

/** One finished process. `failure` is set when it could not start or ran out of time. */
type Finished = { code: number | null; stdout: string; stderr: string; failure?: string }

const PLAIN_TEXT_IS_CONTEXT = ["SessionStart", "UserPromptSubmit"]
const DEFAULT_TIMEOUT: Record<string, number> = { UserPromptSubmit: 30, SessionEnd: 1.5 }

/** Claude Code's rule: letters, digits, `_`, `-`, spaces, `,` and `|` name exact values; anything else is a regular expression. */
function matches(matcher: string, subjects: string[]): boolean {
  if (matcher === "" || matcher === "*") return true
  if (/^[\w\-\s,|]+$/.test(matcher)) {
    const exact = matcher.split(/[|,]/).map((part) => part.trim())
    return subjects.some((subject) => exact.includes(subject))
  }
  const pattern = new RegExp(matcher)
  return subjects.some((subject) => pattern.test(subject))
}

/** Runs one handler with the event as JSON on stdin. Never rejects. */
function run(handler: Handler, event: string, payload: Fields): Promise<Finished> {
  return new Promise((done) => {
    let stdout = ""
    let stderr = ""
    let timer: ReturnType<typeof setTimeout> | undefined
    const finish = (code: number | null, failure?: string) => {
      clearTimeout(timer)
      done({ code, stdout, stderr, failure })
    }
    const [program, args] = handler.args ? [handler.command, handler.args] : ["/bin/sh", ["-c", handler.command]]
    const env = { ...process.env, CLAUDE_PROJECT_DIR: payload.cwd }
    // Its own process group, so that a timeout also stops what the hook started.
    const child = spawn(program, args, { cwd: payload.cwd, env, detached: true, stdio: ["pipe", "pipe", "pipe"] })
    const seconds = handler.timeout ?? DEFAULT_TIMEOUT[event] ?? 600
    timer = setTimeout(() => {
      try {
        if (child.pid) process.kill(-child.pid, "SIGKILL")
      } catch {
        // It ended by itself in the meantime.
      }
      finish(null, `timed out after ${seconds}s`)
    }, seconds * 1000)
    child.stdout.setEncoding("utf8").on("data", (text: string) => (stdout += text))
    child.stderr.setEncoding("utf8").on("data", (text: string) => (stderr += text))
    child.on("error", (error: Error) => finish(null, error.message))
    child.on("close", (code: number | null) => finish(code, code === null ? "was killed by a signal" : undefined))
    // A hook that never reads its input closes the pipe; that is not an error.
    child.stdin.on("error", () => {})
    child.stdin.end(JSON.stringify(payload))
  })
}

/** Reads one finished handler the way Claude Code reads it. */
function judge(handler: Handler, event: string, finished: Finished): Verdict {
  const text = finished.stdout.trim()
  const verdict: Verdict = { context: [] }
  let failure = finished.failure
  let output: Fields | undefined
  if (text.startsWith("{") && text.endsWith("}")) {
    try {
      output = JSON.parse(text)
    } catch {
      failure ??= "printed JSON that does not parse"
    }
  }
  if (finished.code !== 0 && finished.code !== 2 && (!output || handler.onFailure === "block")) {
    failure ??= `exited ${finished.code}`
  }

  const specific: Fields = output?.hookSpecificOutput ?? {}
  const denied = output?.decision === "block" || ["deny", "ask"].includes(specific.permissionDecision)
  const reason = specific.permissionDecisionReason ?? output?.reason
  if (finished.code === 2) {
    verdict.block = (denied && reason) || finished.stderr.trim() || "blocked by a hook"
  } else if (failure !== undefined) {
    if (handler.onFailure === "block" && event !== "Stop") {
      verdict.block = `a hook ${failure}, and its onFailure is "block": ${handler.command}\n${finished.stderr.trim()}`.trim()
    } else {
      console.error(`dota hooks: ${event}: a hook ${failure}, ignored: ${handler.command}`)
    }
    return verdict
  } else if (denied) {
    verdict.block = reason ?? "blocked by a hook"
    if (specific.permissionDecision === "ask") verdict.block = `a hook wants a person to confirm this first: ${verdict.block}`
  }

  if (output?.continue === false) {
    verdict.stop = true
    if (event !== "Stop") verdict.block ??= output.stopReason ?? "stopped by a hook"
  }
  if (specific.additionalContext) verdict.context.push(String(specific.additionalContext))
  if (!output && finished.code === 0 && text && PLAIN_TEXT_IS_CONTEXT.includes(event)) verdict.context.push(text)
  if (specific.updatedInput && verdict.block === undefined) verdict.updated = specific.updatedInput
  return verdict
}

/** Runs every matching handler of an event at once and joins what they decided. */
async function dispatch(event: string, subjects: string[] | undefined, payload: Fields): Promise<Verdict> {
  const selected = (HOOKS[event] ?? []).filter((handler) => subjects === undefined || matches(handler.matcher, subjects))
  const input = { ...payload, hook_event_name: event }
  const verdicts = await Promise.all(
    selected.map(async (handler): Promise<Verdict> => {
      const finished = run(handler, event, input)
      return handler.async ? { context: [] } : judge(handler, event, await finished)
    }),
  )
  return join(verdicts)
}

function join(verdicts: Verdict[]): Verdict {
  const blocks = verdicts.flatMap((verdict) => (verdict.block === undefined ? [] : [verdict.block]))
  return {
    block: blocks.length > 0 ? blocks.join("\n") : undefined,
    context: verdicts.flatMap((verdict) => verdict.context),
    stop: verdicts.some((verdict) => verdict.stop),
    updated: verdicts.findLast((verdict) => verdict.updated)?.updated,
  }
}

/** What PreToolUse hooks said about a call, kept until its result can carry it. */
const notes = new Map<string, string[]>()

/** Runs PreToolUse for a tool call. `updated` comes back in the agent's own field names. */
async function beforeTool(id: string, calls: Call[], payload: Fields): Promise<Verdict> {
  const verdicts = await Promise.all(
    calls.map(async (call) => {
      const verdict = await dispatch("PreToolUse", call.names, { ...payload, ...described(call), tool_use_id: id })
      if (!verdict.updated) return verdict
      if (call.renamed) return { ...verdict, updated: native(verdict.updated, call) }
      return { ...verdict, updated: undefined, block: "a hook rewrote this call's input, which dota cannot apply to this tool" }
    }),
  )
  const verdict = join(verdicts)
  if (verdict.block === undefined && verdict.context.length > 0) notes.set(id, verdict.context)
  return verdict
}

/** Runs PostToolUse or PostToolUseFailure. Returns the text the model should read with the result, if any. */
async function afterTool(event: string, id: string, calls: Call[], payload: Fields): Promise<string | undefined> {
  const verdicts = await Promise.all(
    calls.map((call) => dispatch(event, call.names, { ...payload, ...described(call), tool_use_id: id })),
  )
  const verdict = join(verdicts)
  const said = [...(notes.get(id) ?? []), ...(verdict.block === undefined ? [] : [verdict.block]), ...verdict.context]
  notes.delete(id)
  return said.length > 0 ? said.join("\n") : undefined
}

function described(call: Call): Fields {
  return { tool_name: call.names[0], tool_input: call.input }
}

/** A hook's updatedInput with the Claude field names turned back into the agent's. */
function native(updated: Fields, call: Call): Fields {
  const input = { ...updated }
  for (const [claude, own] of Object.entries(call.renamed ?? {})) {
    if (claude === own || !(claude in input)) continue
    if (input[claude] !== call.input[claude] || !(own in input)) input[own] = input[claude]
    delete input[claude]
  }
  return input
}

/** A call on one file, whose path a Claude hook expects as an absolute `file_path`. */
function fileCall(names: string[], input: Fields, key: string, cwd: string): Call {
  if (typeof input[key] !== "string") return { names, input: { ...input }, renamed: {} }
  return { names, input: { ...input, file_path: resolve(cwd, input[key]) }, renamed: { file_path: key } }
}

function withText(content: unknown, text: string): string {
  return `${typeof content === "string" ? content : JSON.stringify(content)}\n\n${text}`
}
