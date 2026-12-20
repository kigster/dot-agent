# Decisions on multi-agent work

The `multi-agent-work` skill (`resources/skills/multi-agent-work/`) carries these decisions.

## The dispatcher

- The main session is the dispatcher, on the top frontier model. It designs, debates and records decisions, and writes code only when told to.
- Conflicts between the owner's requests, their instructions files and the skills go to them as choices through the `lavish` skill.
- The skill is the single source for the agent process. The owner's global instructions point to it instead of repeating it.

## Routing

- A project uses OpenLanes when its root has `.openlanes/config.yml`, or the `.openlanes.yml` that older openlanes releases write and current ones still read. Then decisions become plans and the factory builds them, unless the owner overrides it for the session.
- Otherwise each task runs the build-review loop.

## The build-review loop

- The builder runs on the cheapest model that can do the task. The reviewer runs on Opus. Fable, the only reviewer stronger than an Opus builder, needs the owner's yes.
- Rejections loop between the same builder and reviewer. After three rounds on one finding, the owner is brought in.
- What happens on the pull request (each role's steps, the emoji review, the labels) is the `pr-review-cycle` skill; see `decisions-on-pr-review-cycle.md`. This skill's briefs point at it.
- The dispatcher gives a resumed builder its pull request's number, and the builder surveys that pull request only (`pr-reviews pending <n>`). A bare `pending` lists every open pull request of the shared GitHub user, so it belongs to the dispatcher.
- On approval a Claude Code reviewer, in the same run, rebases, waits for green CI, merges and verifies. For any other reviewer (Codex, Copilot, CodeRabbit), the dispatcher does the same. The dispatcher stops the builder and removes the worktree.
- On a `human-should-merge-this` PR whose risk the merger cannot call contained, the dispatcher asks the owner before merging.

## Worktrees and locks

- Every task gets a fresh worktree off the default branch, at `<primary>/.worktrees/<branch without its first prefix>`. The primary is the first entry of `git worktree list`.
- The default branch is origin's (after `git remote set-head origin --auto`), else `origin/main`, else `origin/master`. Local `main` or `master` count only when there is no origin. When nothing matches, the agent stops and asks for an explicit base.
- After a full `git fetch origin`, the primary checkout is fast-forwarded (`merge --ff-only origin/<default>`) only when it is clean and on its default branch. Clean means no staged, unstaged or untracked changes; ignored files and the `.worktrees/` lines the tool appends to `.gitignore` do not count. Otherwise it is only fetched, and the reason is printed. Its branch is never switched.
- `~/.agents/bin/create-worktree` makes the worktree. The skill keeps an inline fallback that gives the same result.
- `.worktrees/` must be in the primary's own `.gitignore`; an ignore from `.git/info/exclude` or a global excludes file does not count. When that file does not ignore it, the script or fallback appends it there and leaves the change uncommitted for the owner; agents never commit it on the default branch.
- Every agent that writes code claims its files with `alock` on `redis://localhost:6379/0`, passing `-u` on every call. The owner's shell also exports `AGENT_LOCK_REDIS_URL` with the same URL.

## Capacity

- At most CPUs minus 2 builders and worktrees at once, across every session on the machine: 14 on a 16-CPU MacBook.
- One Claude Code session runs one agent at a time, because a sub-agent writes only in its session's current worktree. Builders run side by side only in separate sessions.
- Above a 1-minute load average of 150, or under 50 GB of free disk, nothing new launches and the agents using the most CPU stop.

## Naming

- Decision files are named `decisions-on-<topic>.md`.
