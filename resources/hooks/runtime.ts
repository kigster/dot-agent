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

/** One finished process. `failure` is set when it could not start, was killed or ran out of time. */
type Finished = { code: number | null; stdout: string; stderr: string; failure?: string }

const PLAIN_TEXT_IS_CONTEXT = ["SessionStart", "UserPromptSubmit"]
const DEFAULT_TIMEOUT: Record<string, number> = { UserPromptSubmit: 30, SessionEnd: 1.5 }
/** Milliseconds to wait for output that a program the hook left running keeps open. */
const LINGER = 1000
/** The longest delay a timer takes; anything above it fires at once. */
const LONGEST = 2 ** 31 - 1

/** Claude Code's rule: letters, digits, `_`, `-`, spaces, `,` and `|` name exact values; anything else is a regular expression. */
function matches(matcher: string, subjects: string[]): boolean {
  if (matcher === "" || matcher === "*") return true
  if (/^[\w\-\s,|]+$/.test(matcher)) {
    const exact = matcher.split(/[|,]/).map((part) => part.trim())
    return subjects.some((subject) => exact.includes(subject))
  }
  try {
    const pattern = new RegExp(matcher)
    return subjects.some((subject) => pattern.test(subject))
  } catch (error) {
    // Better one guard too many than one that never runs.
    console.error(`dota hooks: the hook runs every time, its matcher is wrong: ${error}`)
    return true
  }
}

/**
 * Runs one handler with the event as JSON on stdin. Its exit code counts from
 * the moment it exits, whatever a program it left behind does with its output,
 * and also when the timeout came at the same time. Never rejects.
 */
function run(handler: Handler, event: string, input: string, cwd: string): Promise<Finished> {
  return new Promise((done) => {
    const finished: Finished = { code: null, stdout: "", stderr: "" }
    const fail = (reason: string) => (finished.failure ??= reason)
    const [program, args] = handler.args ? [handler.command, handler.args] : ["/bin/sh", ["-c", handler.command]]
    const env = { ...process.env, CLAUDE_PROJECT_DIR: cwd }
    let child: ReturnType<typeof start>
    try {
      child = start(program, args, cwd, env)
    } catch (error) {
      fail(String(error))
      return done(finished)
    }
    const { stdin, stdout, stderr } = child
    const finish = () => {
      clearTimeout(timer)
      for (const pipe of [stdout, stderr] as any[]) pipe.removeAllListeners("data").resume().unref?.()
      done(finished)
    }
    const linger = () => {
      clearTimeout(timer)
      timer = setTimeout(finish, LINGER)
    }
    const seconds = handler.timeout ?? DEFAULT_TIMEOUT[event] ?? 600
    let timer = setTimeout(() => {
      fail(`timed out after ${seconds}s`)
      try {
        if (child.pid) process.kill(-child.pid, "SIGKILL")
      } catch {
        // It ended by itself in the meantime.
      }
      linger()
    }, Math.min(seconds * 1000, LONGEST))
    stdout.setEncoding("utf8").on("data", (text: string) => (finished.stdout += text))
    stderr.setEncoding("utf8").on("data", (text: string) => (finished.stderr += text))
    child.on("error", (error: Error) => {
      fail(error.message)
      finish()
    })
    child.on("exit", (code: number | null) => {
      finished.code = code
      if (code === null) fail("was killed by a signal")
      linger()
    })
    child.on("close", finish)
    // A hook that never reads its input closes the pipe; that is not an error.
    stdin.on("error", () => {})
    stdin.end(input)
  })
}

/** Starts a program in a process group of its own, so that a timeout also stops what the hook started. */
function start(program: string, args: string[], cwd: string, env: NodeJS.ProcessEnv) {
  return spawn(program, args, { cwd, env, detached: true, stdio: ["pipe", "pipe", "pipe"] })
}

function parsed(text: string): Fields | undefined {
  if (!text.startsWith("{") || !text.endsWith("}")) return undefined
  try {
    return JSON.parse(text)
  } catch {
    return undefined
  }
}

/** Whether a hook's JSON says no. `ask` is one: a plugin cannot leave the question to a person. */
function denies(output: Fields | undefined): boolean {
  return (
    output?.continue === false ||
    ["block", "deny"].includes(output?.decision) ||
    ["deny", "ask"].includes(output?.hookSpecificOutput?.permissionDecision)
  )
}

/** The JSON a hook printed. Between other output it counts only when it says no: a missed no is worse than a stray one. */
function reply(text: string): Fields | undefined {
  const inside = text.slice(text.indexOf("{"), text.lastIndexOf("}") + 1)
  return parsed(text) ?? [inside, ...text.split("\n").map((line) => line.trim())].map(parsed).find(denies)
}

/**
 * Reads one finished handler the way Claude Code reads it, except that a hook
 * that said no is heard also when it then crashed or ran out of time.
 */
function judge(handler: Handler, event: string, finished: Finished): Verdict {
  const text = finished.stdout.trim()
  const verdict: Verdict = { context: [] }
  const output = reply(text)
  const specific: Fields = output?.hookSpecificOutput ?? {}
  const reason = specific.permissionDecisionReason || output?.reason
  let failure = finished.failure
  if (!output && text.startsWith("{")) failure ??= "printed JSON that does not parse"
  if (finished.code !== 0 && finished.code !== 2 && (!output || handler.onFailure === "block")) {
    failure ??= `exited ${finished.code}`
  }

  if (finished.code === 2) {
    verdict.block = String((denies(output) && reason) || finished.stderr.trim() || "blocked by a hook")
  } else if (denies(output)) {
    const stopped = output?.continue === false
    // Stop has its own meaning for `continue: false`: the agent may stop.
    if (!stopped || event !== "Stop") verdict.block = String((stopped && output?.stopReason) || reason || "blocked by a hook")
    if (specific.permissionDecision === "ask") verdict.block = `a hook wants a person to confirm this first: ${verdict.block}`
  } else if (failure !== undefined) {
    if (handler.onFailure === "block" && event !== "Stop") {
      verdict.block = `a hook ${failure}, and its onFailure is "block": ${handler.command}\n${finished.stderr.trim()}`.trim()
    } else {
      console.error(`dota hooks: ${event}: a hook ${failure}, ignored: ${handler.command}`)
    }
    return verdict
  }

  verdict.stop = output?.continue === false
  if (specific.additionalContext) verdict.context.push(String(specific.additionalContext))
  if (!output && finished.code === 0 && text && PLAIN_TEXT_IS_CONTEXT.includes(event)) verdict.context.push(text)
  if (specific.updatedInput && verdict.block === undefined) {
    if (typeof specific.updatedInput === "object" && !Array.isArray(specific.updatedInput)) verdict.updated = specific.updatedInput
    else verdict.block = "a hook rewrote this call's input to something that is no input"
  }
  return verdict
}

/** Runs every matching handler of an event at once and joins what they decided. */
async function dispatch(event: string, subjects: string[] | undefined, payload: Fields): Promise<Verdict> {
  const selected = (HOOKS[event] ?? []).filter((handler) => subjects === undefined || matches(handler.matcher, subjects))
  const input = JSON.stringify({ ...payload, hook_event_name: event })
  const verdicts = await Promise.all(
    selected.map(async (handler): Promise<Verdict> => {
      const finished = run(handler, event, input, payload.cwd)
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
