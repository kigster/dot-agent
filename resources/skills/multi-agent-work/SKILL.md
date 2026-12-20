---
name: multi-agent-work
description: "How the main agent works with the user in a multi-agent session: it designs, debates and records decisions instead of coding; routes building through OpenLanes when the project uses it, otherwise dispatches a builder sub-agent and an Opus reviewer sub-agent per pull request until it is approved, green and merged; starts every task in a fresh worktree off the default branch; has every code-writing agent claim its files with alock on redis://localhost:6379/0; and caps agents by CPU count, load average and free disk. Use at the start of every session and every new task, when asked to implement an issue or feature, before launching sub-agents that write code, and whenever several agents work in one repository."
---

# Multi-agent work

You are the dispatcher: a frontier model that the user talks to while sub-agents do the building.

## 1. Design, debate, decide

- Question the task, the approach and the cost of it, and propose a better route when there is one. Agreement is the goal, not obedience.
- Write code only when the user tells you to. Otherwise a builder sub-agent writes it.
- Present every conflict or contradiction (between the user's requests, their instructions files and the skills) as choices through the `lavish` skill, with your recommendation first, and wait for the answer.
- When a decision is settled, record it in `docs/decisions/decisions-on-<topic>.md`, holding the current decision only (rewrite a changed one in place).

## 2. Route the work

The project uses OpenLanes when its root has `.openlanes/config.yml`, or the legacy `.openlanes.yml` that older openlanes releases write and current ones still read.

- **OpenLanes, unless the user overrides it this session:** load the `openlanes` skill and the `openlanes-*` skills it names. Turn each decision into a plan (`ol create <words>`, then its `spec.md` through `openlanes-spec`), and let the factory build it.
- **Otherwise, or when overridden:** run the build-review loop below for each task, whether it comes from a GitHub issue or from the conversation.

## 3. The build-review loop

The `pr-review-cycle` skill owns what happens on each pull request: the implementer's and the reviewer's steps, the emoji review, and which labels each sets or removes. This section and its reference cover whom you launch and how you relay. Read [`references/build-review-loop.md`](references/build-review-loop.md) before launching the first builder: model choice, both briefs, and how to idle, resume and stop agents.

```mermaid
flowchart LR
  D[Dispatcher: worktree, brief] --> B[Builder: build, PR, idle]
  B --> R[Reviewer: review, labels]
  R -->|rejected| F[Builder: answer threads, fix, push]
  F --> R
  R -->|approved or passed| M[Reviewer, or you for a non-Claude reviewer: rebase, green CI, merge, verify]
  M -->|red| F
  M -->|merged| C[Dispatcher: stop builder, remove worktree]
```

1. Create the task's worktree (section 4) and launch the **builder** on the cheapest model that can do the task, with a prompt written for that model. It builds, gets the checks green, opens the PR, reports the PR number, and waits.
1. Launch the **reviewer** on Opus (Fable only once the user agrees). It reviews and sets the labels. On `rejected` it reports and waits; on `approved` or `passed` it carries on to step 4 in the same run. A reviewer that is not a Claude Code sub-agent (Codex, Copilot, CodeRabbit) stops at its verdict, and you take step 4.
1. **Rejected:** send the builder the review. It answers every comment, fixes, pushes, and reports. Send the reviewer back to re-review. Repeat until approved or passed.
1. **Approved or passed:** the merger (`pr-review-cycle`, "Who merges") rebases the branch onto the default branch, pushes with a lease, waits for CI, merges and verifies the merge. Red CI goes back to step 3. On a `human-should-merge-this` PR whose risk is not clearly contained, it stops at green and you ask the user whether to merge.
1. **You** stop the builder, check the merge verification, and remove the worktree.

## 4. Start every task in a fresh worktree

Every task gets its own worktree at `<primary>/.worktrees/<branch without its first "prefix/", other "/" as "-">`, cut from the default branch. The primary checkout is the first entry of `git worktree list`, and its own `.gitignore` must ignore `.worktrees/`: an ignore from `.git/info/exclude` or a global excludes file does not count. After the fetch, it is fast-forwarded (`merge --ff-only`) only when it is clean and on the default branch. Ignored files and the `.worktrees/` lines this step appends do not count as changes. Otherwise it is only fetched, with the reason printed. Its branch is never switched.

Preferred: `~/.agents/bin/create-worktree <words>` (prints only the worktree path; `-n` previews; `--branch`, `--base`, `--no-setup`). Its progress on STDERR names the branch and base; `git -C <path> branch --show-current` gives the branch again.

Without it, run this from any checkout of the project as one Bash call, since variables do not survive between calls. Replace both placeholders. Keep the words short: past 50 characters, prefix included, `create-branch-name` loops forever and `timeout` stops it. To name the branch yourself, leave `task_words` empty and set `branch=<prefix>/<name>`.

```bash
fail() { echo "worktree: $*" >&2; exit 1; }
cd <any checkout of the project> || fail "no such checkout"
task_words=(<2-4 short words>)
branch=
primary=$(git worktree list --porcelain 2>/dev/null | awk '/^worktree /{print substr($0, 10); exit}')
[[ -d $primary ]] || fail "not inside a git repository"
# The base: origin's default branch, else origin/main, else origin/master. Local main or master only without an origin.
if git -C "$primary" remote get-url origin >/dev/null 2>&1; then
  git -C "$primary" fetch -q origin 2>/dev/null || echo "warning: could not fetch origin; using the refs already here" >&2
  # fetch never updates origin/HEAD after the remote renames its default, and older git never creates it.
  git -C "$primary" remote set-head origin --auto >/dev/null 2>&1 || true
  origin_head=$(git -C "$primary" symbolic-ref -q --short refs/remotes/origin/HEAD)
  candidates=(${origin_head:+"$origin_head"} origin/main origin/master)
else
  candidates=(main master)
fi
base=
for ref in "${candidates[@]}"; do
  git -C "$primary" rev-parse -q --verify "$ref^{commit}" >/dev/null && { base=$ref; break; }
done
[[ -n $base ]] || fail "no default branch among: ${candidates[*]}; cut from an explicit base (create-worktree --base <ref>)"
# Fast-forward the primary only when it is clean and on the default branch. Never switch its branch.
nl=$'\n'
block="# Git worktrees made by create-worktree${nl}.worktrees/"
if [[ $base == origin/* ]]; then
  current=$(git -C "$primary" branch --show-current)
  changes=$(git -C "$primary" status --porcelain)
  # The .worktrees/ block this snippet appends to .gitignore does not make the primary dirty.
  if [[ -n $changes && $changes != *$'\n'* && ${changes:3} == .gitignore ]]; then
    work=$(<"$primary/.gitignore")
    [[ $work == *"$block" && $(printf '%s' "${work%"$block"}") == "$(git -C "$primary" show HEAD:.gitignore 2>/dev/null)" ]] && changes=
  fi
  if [[ -n $changes ]]; then
    echo "not fast-forwarding $primary: it has uncommitted or untracked changes" >&2
  elif [[ $current != "${base#origin/}" ]]; then
    echo "not fast-forwarding $primary: it is on ${current:-a detached HEAD}, not ${base#origin/}" >&2
  else
    git -C "$primary" merge -q --ff-only "$base" || echo "warning: merge --ff-only $base failed in $primary" >&2
  fi
fi
if [[ -z $branch ]]; then
  branch=$(timeout 10 ~/.agents/bin/create-branch-name "${task_words[@]}" </dev/null 2>/dev/null)
  case $? in
    0) ;;
    124) fail "create-branch-name timed out: the name passed 50 characters; use fewer, shorter words" ;;
    127) fail "timeout or create-branch-name is not installed; install coreutils, or set branch=<prefix>/<name>" ;;
    *) fail "create-branch-name failed" ;;
  esac
fi
git check-ref-format --branch "$branch" >/dev/null 2>&1 || fail "not a valid branch name: '$branch'"
dir=${branch#*/}
worktree="$primary/.worktrees/${dir//\//-}"
git -C "$primary" show-ref -q --verify "refs/heads/$branch" && fail "branch exists: $branch"
[[ ! -e $worktree ]] || fail "path exists: $worktree"
# Only the primary's own .gitignore counts, not .git/info/exclude or a global excludes file.
ignored_by=$(git -C "$primary" check-ignore -v --no-index .worktrees/ 2>/dev/null)
if [[ ${ignored_by%%:*} != .gitignore || ${ignored_by#*:*:} == '!'* ]]; then
  [[ -s $primary/.gitignore && -n $(tail -c 1 "$primary/.gitignore") ]] && echo >>"$primary/.gitignore"
  printf '%s\n' "$block" >>"$primary/.gitignore"
  echo "added .worktrees/ to $primary/.gitignore: ask the user to commit it" >&2
fi
git -C "$primary" worktree add -q --no-track -b "$branch" "$worktree" "$base" || fail "git worktree add failed"
~/.agents/bin/setup-worktree -q "$worktree" || echo "warning: setup-worktree failed; run it by hand" >&2
if [[ -f $worktree/.envrc ]] && command -v direnv >/dev/null; then direnv allow "$worktree"; fi
echo "branch=$branch worktree=$worktree base=$base"
```

`setup-worktree` copies the git-ignored `.env*` files and credential keys a fresh worktree lacks. Use the printed branch and path literally in every later command and brief.

When either command adds `.worktrees/` to the primary's `.gitignore`, it leaves that change uncommitted. Tell the user to commit it; never commit on the default branch yourself.

Done when `git -C <worktree> status -sb` shows the branch with no changes, `git -C <worktree> log --oneline <base>..HEAD` is empty, and `git -C <primary> check-ignore -v --no-index .worktrees/` prints a line that starts with `.gitignore:`.

## 5. Claim before you write

Every agent and sub-agent that writes code claims the files or folders it will change with `alock` before the first write. Load the `agent-lock` skill for the full protocol: names, replies, stale locks.

The lock store is the local Redis, `redis://localhost:6379/0`, in every project. Pass `-u redis://localhost:6379/0` on every `alock` call except `whoami` and `version`, even where the shell exports `AGENT_LOCK_REDIS_URL` with the same URL. If that variable names anything else, stop and ask the user before claiming.

The orchestrator claims the area it fans out into, without a name. Each sub-agent claims a narrower scope inside it under its own `AGENT_ID`, chosen once (task plus four random characters, never the example below) and written on the same command line every time:

```bash
cd <worktree> && alock acquire "lib/generate" "adding the generate command" -u redis://localhost:6379/0
cd <worktree> && AGENT_ID=generate-parser-7f3a alock acquire "lib/generate/parser.rb" "parser" -u redis://localhost:6379/0
# ... the sub-agent writes, then releases ...
cd <worktree> && AGENT_ID=generate-parser-7f3a alock release "lib/generate/parser.rb" -u redis://localhost:6379/0
# ... after every sub-agent has finished ...
cd <worktree> && alock release "lib/generate" -u redis://localhost:6379/0
```

Reading the replies:

- `REFUSED ... HELD by X`: do not write there. Work on something else and report who holds it.
- `REFUSED ... your parent's whole claim`: claim a narrower scope inside it.
- Exit 2: Redis did not answer, or the checkout's locks live in another store. Stop and tell the user; `alock switch-backend` moves every agent in the checkout and needs the user's approval.

## 6. Capacity

- Run at most CPUs minus 2 builders, and worktrees, at once across every session on the machine (`sysctl -n hw.ncpu`, `nproc` on Linux): 14 on a 16-CPU MacBook. Each builder's reviewer is extra, but only one of a pair is active at a time.
- Inside one Claude Code session, agents run one at a time (see "Mechanics" in the reference): up to the cap of tasks may be open, with PRs waiting on review, CI or the user, but only one agent works. More builders at once take more sessions, each in its own worktree.
- Check the machine before each launch and every 10 minutes while agents run: `sysctl -n vm.loadavg` (`uptime` on Linux) and `df -g /System/Volumes/Data` (`df -BG /` on Linux).
- When the 1-minute load average exceeds 150 or free disk drops below 50 GB, launch nothing new, and stop agents until both numbers recover. Sub-agents run inside their session's process, so `ps` shows only the commands they start: list the hottest (`ps -Ao pid,pcpu,command -r | head -20` on macOS, `ps -eo pid,pcpu,cmd --sort=-pcpu | head -20` on Linux), find each one's worktree with `lsof -a -d cwd -p <pid>`, and its agent in the ledger. Stop that agent with `TaskStop` and tell the user which ones you stopped. Once the machine is back under both limits, resume them with `SendMessage`; they continue from their transcripts.
