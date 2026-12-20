# The build-review loop

One builder and one reviewer per pull request, both sub-agents, both resumable. You dispatch and relay; the builder builds; the reviewer reviews. A Claude Code reviewer you spawned also merges; for any other reviewer (Codex, Copilot, CodeRabbit), you merge, following `pr-review-cycle`'s reviewer.md sections 3 and 4. Once the merge is verified, you remove the worktree.

## Choosing models

Pick the cheapest builder that can finish the task. The reviewer runs on `opus`, strong enough to catch security holes, logic errors and poor class or module design. Use `fable` for it only once the user agrees: for an `opus` builder it is the only stronger reviewer, so ask whenever the task is worth it.

| The task                                                                          | Builder  | Reviewer                                |
| :-------------------------------------------------------------------------------- | :------- | :-------------------------------------- |
| Docs, configuration, a mechanical rename, a one-file fix with a known recipe      | `haiku`  | `opus`                                  |
| A feature or fix inside one module, with a clear spec                             | `sonnet` | `opus`                                  |
| Cross-module design, concurrency, security, data migrations, root-cause debugging | `opus`   | `opus`, or `fable` once the user agrees |

Write the prompt for the model that reads it:

- **Haiku:** numbered steps, exact paths and commands, explicit done criteria, no open design questions. Tell it to stop and report when it meets a decision.
- **Sonnet:** the goal, the constraints, the files involved and the acceptance criteria. It chooses the implementation details.
- **Opus:** the goal, the context, the tradeoffs and the decisions already made. It may propose a better route in its report.

## Mechanics in Claude Code

- Launch each agent with the Agent tool, `model` set explicitly and `run_in_background: true`. Record its id.
- A sub-agent that has reported is idle: resume it with `SendMessage` to its id, carrying the new instructions.
- `TaskStop` stops a running agent. An idle builder needs no stop: you simply never resume it.
- A sub-agent can write only in the worktree your session is in, and a resumed one follows your session rather than the worktree it started in. So every agent run happens while you are in its task's worktree: the builder's first run and each resume, and the reviewer's review, re-reviews, rebase and merge. Stay there until the report arrives, then move to the next. Agents for different worktrees run one after another, never side by side; tasks overlap only while their PRs wait on CI or the user. SKILL.md section 6 counts open tasks against the CPU cap.
- To move between worktrees, call `ExitWorktree` with `action: "keep"` first, then `EnterWorktree` with `path`. `EnterWorktree` accepts any path from `git worktree list` only on the first entry from the launch directory; from inside a worktree it refuses every `.worktrees/` path. Exit the same way before you remove a worktree.
- Keep a ledger in the conversation, one row per task: branch, worktree, builder id and model, reviewer id and model, PR number, state.

## The builder's brief

Create the worktree yourself first (SKILL.md section 4), then fill in every placeholder:

```text
You are <builder AGENT_ID>, the builder for: <task title>.

Task: <issue URL, or the full task text>
Done when: <the observable checks that prove it>
Decisions already made: <docs/decisions/... path, or bullets>

Work only in <worktree>, on branch <branch>. It exists and is seeded.
Read the project's AGENTS.md (or CLAUDE.md) and follow it. Load these skills first:
<the skills it lists>, <language conventions: ruby-conventions, ruby-rspec-conventions,
python-conventions, markdown-conventions, as they apply>, agent-lock, pr-review-cycle.

You are the implementer of the pr-review-cycle skill: read its references/implementer.md.
Your AGENT_ID signs every alock call; the checks are <lint and test command>.
Build the task, then open the pull request as its section 1 says, report its number, and stop.
When you are resumed with a review, the message names your pull request's number <n>. Survey and
answer that pull request only, with `pr-reviews pending <n>`, as its sections 2, 3 and 5 say. Never run
`pending` without a number: with one GitHub login for every agent, it lists the other builders'
pull requests too. Report, and stop.
```

## The reviewer's brief

```text
You are <reviewer AGENT_ID>, the reviewer of <PR URL>. Branch <branch> is checked out at <worktree>;
its base is <base>. The checks are <lint and test command>.

Load the pr-review-cycle skill and the agent-lock skill. You are the reviewer: read
references/reviewer.md and follow it. Review and set the labels as its section 1 says.
Rejected: report and stop. Approved or passed: in the same run, rebase, merge and verify as
its sections 3 and 4 say, then report and stop. When resumed after the builder's fixes,
re-review as its section 2 says, with the same two outcomes.
```

## Relaying

- **Rejected, or CI red:** resume the builder with the reviewer's report, the PR URL and the PR number it surveys with `pending <n>`. When it reports back, resume the reviewer. After three rounds on the same finding, bring the user in.

- **Red CI after the reviewer's rebase:** resume the builder with the failing checks and the PR number (implementer.md, "Resumed with failing checks"). Once it pushes the fix, resume the reviewer to re-review the new commits (reviewer.md section 2) before sections 3 and 4: a fix nobody reviewed never merges.

- **Approved or passed, but the reviewer stopped before merging with nothing new to review** (a failed fast-forward, no checks after 5 minutes, a lease it lost): once the cause is dealt with, resume the reviewer to finish its sections 3 and 4.

- **Waiting on the owner:** the merger stopped at green on a `human-should-merge-this` PR whose risk it could not call contained. Ask the user whether it may be merged, with the reviewer's reasons. On a yes, merge and verify as `pr-review-cycle`'s reviewer.md section 3 step 6 and section 4 say. Keep the worktree until the PR merges.

- **Approved or passed by a reviewer that is not a Claude Code sub-agent:** you are the merger. Run `pr-review-cycle`'s reviewer.md sections 3 and 4 yourself, in the task's worktree.

- **Merged:** the reviewer reports the merge verified on the default branch. Stop the builder if it is running. A verification that failed goes to the user with its output.

- **Remove the worktree** once verified. Call `ExitWorktree` with `action: "keep"` if your session is in it. Record the branch tip in your report first:

  ```bash
  git -C <primary> rev-parse <branch> &&
    git -C <primary> worktree remove <worktree> &&
    git -C <primary> branch -D <branch> &&
    git -C <primary> worktree prune ||
    { echo "cleanup stopped: leave the worktree and report what it holds" >&2; false; }
  ```

  Never pass `--force`. A non-zero exit means `worktree remove` or `branch -D` refused: the worktree and its branch stay.

  Never remove a worktree whose PR is open, or where another agent holds an `alock` lock. Keep the remote branch unless the user asks.
