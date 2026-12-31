# Decisions on the pr-review-cycle skill

The `pr-review-cycle` skill (`resources/skills/pr-review-cycle/`) is the single source for how an implementer and a reviewer work one pull request: each role's steps, their order, the emoji review, and which labels each role sets or removes.

## Scope and layout

- A plain skill, invoked as `/pr-review-cycle`, with no alias.
- `SKILL.md` has a "What you need" section: `gh`, `jq`, Bash 4.4 or newer, the helpers in `~/.agents/bin` (called by full path, since `PATH` may lack it), `alock` from the `agent-lock` gem, and the optional `pr-review-toolkit` and `/create-pr`. A dispatcher's `lavish` and OpenLanes are named as optional.
- `alock` uses its default lock store; a project that names another passes `-u <url>` on every call.
- `SKILL.md` holds what both roles share: the cycle, the emoji table and the label table. Each role's steps live in `references/implementer.md` and `references/reviewer.md`.
- The `multi-agent-work` skill keeps dispatch: models, caps, worktrees, locks, who launches whom and how to relay. Its briefs point at the role references instead of repeating them.
- Not a local plugin (`/pr-review:respond`): the gem has no local plugin build path.

## Roles

- The implementer builds in its own worktree, claims files with `alock`, fixes spec-first, opens the PR, and answers every review thread. It never merges and never removes a reviewer's label.
- When resumed with failing checks (red CI after the merger's rebase), the implementer fixes spec-first, pushes, adds `review-addressed`, reports the fix and hands back for a re-review. Nothing merges before the reviewer has read the fix.
- The reviewer posts one review of type `COMMENT` in the emoji style and a verdict comment (`✅✅✅✅✅` or `❌❌❌❌❌` with the blocking items), and sets the verdict, opsec and risk labels through `pr-review-labels`.
- A verdict may be posted while checks are pending; the merge waits for green, and a check that turns red goes back to the implementer.
- Who merges: a Claude Code reviewer the dispatcher spawned goes on from `approved` or `passed` in the same run. For any other reviewer (Codex, Copilot, CodeRabbit, another tool), the dispatcher merges. The implementer never merges.
- The merger rebases onto the default branch, pushes only the PR branch with `--force-with-lease=<branch>:<sha>` against the tip it fetched (a rejected lease: fetch, `reset --keep` to the new tip, start over), waits until the PR's head is the pushed commit and its CI is green, merges with `--match-head-commit` (the repository may have no branch protection), and verifies that every file the branch changed since the base it was rebased onto reached the default branch as the branch had it.
- Red CI after the merger's rebase goes to the implementer, and its fix is re-reviewed before the merge.
- A bot reviewer sets no labels; the dispatcher sets them from its review before it merges.
- Risk labels never block a merge by themselves; `human-should-merge-this` only changes who decides.
- `human-should-merge-this` marks applications running in production and risky Ruby gem PRs: deploys, migrations, public gem API or release changes, security, stored data. The merger judges the risk: clearly contained (small, tested, revertible), it merges and says why in its report; otherwise it stops at green and the dispatcher asks the owner whether to merge.
- The dispatcher dispatches and relays, merges for a reviewer that is not a Claude Code sub-agent, routes findings back to the same implementer, resumes the same reviewer, and removes the worktree once the merge is verified. After three rounds on one finding, the human decides.

## Labels

- The reviewer owns every review label `pr-review-labels` sets. Only the reviewer who set `review-rejected` or `review-opsec-issue` lifts it, with `--clear-blocking`.
- `completed` (`#00FF00`) says that the change is built and ready for review. The implementer sets it right after opening the PR; `verdict rejected` takes it off, and `addressed` puts it back. It stays on during the review and after an approval.
- `merged` (`#8250df`, the purple of GitHub) goes on the PR and the issues it closes, once the merge is verified on the default branch.
- Both go on a pull request or an issue, and setting one changes no other label.
- An approved or passed PR that is cleared for security, low risk and green is merged next. `human-should-merge-this` needs a person first.
- The implementer sets `review-addressed` (`#A2FF02`), with `pr-review-labels <url> addressed`, once every thread is answered and every fix pushed, whatever the verdict. Whoever resolves conflicts with the base, implementer or merger, adds `conflicts-resolved` (`#008B75`). A missing label is created.
- `start` takes `review-addressed` off, so the label always describes the latest round.

## Which pull requests the implementer answers

- A sub-agent in a review cycle surveys only its own pull request, `pr-reviews pending <n>`, because every agent pushes as the same `gh` user. `pending` without a number lists the first 100 open pull requests authored by the current `gh` user (`gh pr list --author @me`), which covers agent PRs and hand-made ones alike; it is for a dispatcher or a person, and so is `wait`.
- A reviewer on a shared login opens any comment that rejects a rebuttal or raises a new point with the finding's emoji (🔴, 🛑, 🚫 or 🤔); a plain-text reply reads as the implementer's answer. It accepts a rebuttal in plain text, with no emoji, because an opening 👍 would put the thread back in the implementer's queue.
- `pr-reviews pending` tells a reviewer's items from answers by login and by content, because reviewer, implementer and review bots may all post as one login. A comment is a reviewer's item when someone else wrote it or when it holds a finding: a line opening with 🔴 🛑 🚫 🤔 👍, `✅✅✅✅✅` or `❌❌❌❌❌` after any heading or list marker. Quoted lines are not findings. A thread needs an answer while its last comment is a reviewer's item.
- Not a branch-prefix filter, which misses `openlanes run` worktree branches. Not every open PR, which would push to other people's branches.
- `pr-reviews` exits 4 when the survey failed (a `gh` call failed, or the PR has more than 100 review threads), printing `gh`'s error on STDERR; `wait` exits 3 only when reviewers were quiet. Exit 4 is never read as "nothing pending". Reviews and conversation comments keep the newest 100, which is all the status needs; threads beyond 100 are refused rather than dropped silently.
- `pr-reviews comment` and `reply` refuse an empty body file with exit 2. `wait` takes whole-second options, and a `--deadline` already past or an `--interval` as long as the idle window exits 3 without polling.
- `pr-reviews pending <n>` reports a merged or closed PR as `merged` or `closed`. The agent answers nothing there and pushes nothing: a merged branch accepts pushes in silence.

## Waiting for reviews

- Poll every 60 seconds. A first review, a reviewer's reply to a rebuttal, or a fresh review after a push is new activity, and each resets a 5-minute idle clock. The agent stops after 5 quiet minutes, or 30 minutes in total.
- A sub-agent in the cycle skips the wait: the dispatcher resumes it when the reviewer reports.

## Where fixes are made

- In a worktree at `<primary>/.worktrees/<branch without its first prefix>`, made with `~/.agents/bin/create-worktree` (`--branch <branch> --base origin/<branch>` for an existing PR branch). When a local branch of that name already exists, `git worktree add` and `setup-worktree` make the same worktree.
- A worktree that already has the PR's branch is reused after an `alock` claim; a refused claim means the agent skips that PR and reports it.
- Not a throwaway worktree per PR, which fails when another worktree holds the branch. Not the current checkout, which collides with concurrent agents.

## Replies

- Fixed: "Fixed in `<sha>`" plus one line on what changed, then resolve the thread.
- Rebutted: the evidence (a spec, test or measurement), the code unchanged, and the thread left open for the reviewer or the human.
- A question needing no code change: answered, left open.
- Review summaries and conversation comments: one PR-level reply quoting each point with its verdict.
- A review body or comment by a Bot author that matches `/Review limit reached/`, `/Review skipped/` or `/insufficient remaining quota/` (Copilot) is a bot notice, not a review. A person quoting those words is still a reviewer. A notice needs no answer and does not mark a PR reviewed. CodeRabbit's walkthrough is a review. The filter is `notice` in `scripts/pr-reviews`.

## Evidence

- Fixes are proven by the project's tests and linters only. A worktree seeded by `setup-worktree` carries the developer's real `.env`, so a reset, migrate, seed, import or drop recipe hits real local data.
- A verdict that turns on runtime behaviour (evaluated, called, reachable, untrusted) cites the line that does it, or the search that found none, and the fix is sized to it.
