# Decisions on the pr-review-respond skill

A skill that tells an agent its open pull requests are under review, by a human or another agent, and that it must answer every review comment: fix and resolve what it agrees with, rebut what it does not.

## Name and location

- A plain skill at `resources/skills/pr-review-respond/`, invoked as `/pr-review-respond`.
- Not a local plugin exposing `/pr-review:respond`: the gem has no local plugin build path, and adding one is out of scope for a single skill.

## Which pull requests are in scope

- Open pull requests in the current repository authored by the current `gh` user (`gh pr list --author @me`). Agents push as that user, so this covers agent PRs and hand-made ones alike.
- Not a branch-prefix filter, which misses `openlanes run` worktree branches. Not every open PR, which would push to other people's branches.

## Waiting for reviews

- Poll every 60 seconds. Any new activity is handled: a first review on an unreviewed PR, a reviewer reply on a thread the agent answered, or a fresh review after a push.
- Each new item resets a 5-minute idle clock. The agent exits after 5 quiet minutes, or at a hard cap of 30 minutes total.
- Replies to rebuttals count as activity; a fixed window with no reset would ignore them.

## Where fixes are made

- If a worktree already has the PR's branch checked out, reuse it after claiming it with `alock`; a held claim means skip that PR and report it.
- Otherwise create a worktree under `<primary>/.claude/worktrees/<branch-slug>` and seed it with `~/.agents/bin/setup-worktree`. When `.claude` is not git-ignored, add `/.claude/` to the repository's `.gitignore` as part of the change.
- Run the project's lint and test (`just lint && just test` where there is a justfile) before every push.
- Not a throwaway worktree per PR, which fails when another worktree holds the branch. Not the current checkout, which collides with concurrent agents.

## Replies and resolving

- Fixed: reply "Fixed in `<sha>`" plus one line on what changed, then resolve the thread.
- Rebutted: reply with evidence (spec, test, measurement) and leave the thread unresolved for the reviewer.
- Question needing no code change: answer it, leave it unresolved.
- Review summary bodies and PR conversation comments: one PR-level reply quoting each point and saying fixed or rebutted.
- Rebutted threads are never resolved by the agent, because the human resolves disagreements.

## Bot notices are not reviews

- A review body or conversation comment matching `/Review limit reached/` or `/Review skipped/` is ignored: it needs no answer, and it does not make a PR count as reviewed.
- CodeRabbit's walkthrough summary is still a review and still gets an answer, since it sometimes carries real findings.
- The `notice` filter lives in `resources/skills/pr-review-respond/scripts/pr-reviews`.

## Fixes are proven by tests, never by running state-changing recipes

- The agent verifies fixes with the project's tests and linters only.
- A worktree seeded by `setup-worktree` carries the developer's real `.env`, so a reset, migrate, seed, import or drop recipe would hit real local data.

## Claims about what runs are settled by the code that runs it

- A verdict that turns on runtime behaviour (evaluated, called, reachable, untrusted) cites the line that does it, or the search that found none, and the fix is sized to it.
- Guarding a path nothing executes is scope creep, not caution.

## A pull request that is no longer open is reported, never worked

- `pr-reviews pending <n>` returns `state` and, for a merged or closed PR, `status: merged` or `closed`. The agent answers nothing there and pushes nothing: a merged branch accepts pushes in silence.
- The open-only filter applies whether or not a number is given.
