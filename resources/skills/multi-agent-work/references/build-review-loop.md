# The build-review loop

One builder and one reviewer per pull request, both sub-agents, both resumable. You dispatch, relay and merge; they build and review.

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
- A sub-agent can write only in the worktree your session is in, and a resumed one follows your session rather than the worktree it started in. So every agent run happens while you are in its task's worktree: the builder's first run and each resume, and the reviewer's review, re-reviews and rebase. Stay there until the report arrives, then move to the next. Agents for different worktrees run one after another, never side by side; tasks overlap only while their PRs wait on CI or the user. SKILL.md section 6 counts open tasks against the CPU cap.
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
python-conventions, markdown-conventions, as they apply>, agent-lock.

Before writing, claim the narrowest scope you will change, and release it when your files are on disk:
  cd <worktree> && AGENT_ID=<builder AGENT_ID> alock acquire "<scope>" "<why>" -u redis://localhost:6379/0
  cd <worktree> && AGENT_ID=<builder AGENT_ID> alock release "<scope>" -u redis://localhost:6379/0
REFUSED means do not write there: report who holds it.

To finish:
1. <lint and test command> passes. Fix failures yourself.
2. Atomic commits, imperative subjects of at most 50 characters, no AI attribution or co-author lines.
3. Push with `git push -u origin HEAD` (the branch starts with no upstream), open the PR (the
   /create-pr skill if installed, else `(unset GH_TOKEN; gh pr create --fill)`), and confirm it with
   `(unset GH_TOKEN; gh pr view <n> --json state,commits)`.
4. Reply with the PR number and URL, what changed, and the check results. Then stop.

When you are resumed with a review: load pr-review-respond, answer every thread
("Fixed in <sha>", or a rebuttal with evidence), get the checks green, push, add the
review-addressed label, and reply the same way.
```

## The reviewer's brief

```text
You are <reviewer AGENT_ID>, the reviewer of <PR URL>. Branch <branch> is checked out at <worktree>;
its base is <base>.

1. pr-review-labels <PR URL> start
2. In <worktree>, run the pr-review-toolkit:review-pr skill with the aspects `code comments tests errors types`.
   Never `simplify`: it edits code. Its agents scope by `git diff --name-only`, which is empty on a pushed
   branch, so tell each of them the change is `git diff <base>...HEAD`.
3. Post ONE review of type COMMENT. Every comment opens with 🔴 bug, 🛑 hazard, 🚫 rewrite,
   🤔 could be better, or 👍 earned praise. Then a verdict comment: ✅✅✅✅✅, or ❌❌❌❌❌ while
   any 🔴, 🛑 or 🚫 is open. Never approve, request changes or merge.
4. pr-review-labels <PR URL> verdict approved|passed|rejected, then opsec ok|issue, then risk low|human.
5. Reply with the verdict, the labels, and every 🔴, 🛑 and 🚫 with file:line. Then stop.

When resumed after the builder's fixes: re-review the new commits and the open threads. Once nothing
blocks, lift your own blocks: `pr-review-labels --clear-blocking <PR URL> verdict approved|passed`, and
`pr-review-labels --clear-blocking <PR URL> opsec ok` if you had set opsec issue.

Once the verdict is approved or passed:
1. cd <worktree> && git fetch origin && git merge --ff-only origin/<branch>
   This takes in commits pushed on GitHub (an applied suggestion, "Update branch"). If it fails,
   reply with the error and stop.
2. git rebase <base>. If it stops on conflicts, claim the conflicted files before editing them:
     AGENT_ID=<reviewer AGENT_ID> alock acquire "<file>" "rebase conflict" -u redis://localhost:6379/0
   (one call per file in `git diff --name-only --diff-filter=U`), resolve, `git rebase --continue`,
   then release each file the same way with `alock release "<file>"`. Rerun <lint and test command>.
3. git push --force-with-lease --force-if-includes origin <branch>
   A rejection means someone pushed while you rebased: start again at step 1.
4. (unset GH_TOKEN; gh pr checks <n> --watch)
5. Red: reply with the failing checks and stop. Green: reply "PR #<n> is approved, rebased and
   green: ready to merge", and finish.
```

## Relaying

- **Rejected, or CI red:** resume the builder with the reviewer's report and the PR URL. When it reports back, resume the reviewer. After three rounds on the same finding, bring the user in.

- **Ready to merge:** the reviewer has exited. Stop the builder if it is running, then merge, with the repository's own merge method when it has one:

  ```bash
  (unset GH_TOKEN; gh pr merge <n> --squash)
  ```

- **Verify it reached the default branch.** A squash rewrites hashes, so compare content, not commits:

  ```bash
  (unset GH_TOKEN; gh pr view <n> --json state,baseRefName,mergeCommit)  # MERGED, into <base> without origin/
  git -C <primary> fetch origin
  set -o pipefail; git -C <primary> diff --name-only -z <base>...<branch> |
    xargs -0 -r git -C <primary> -c core.quotePath=false diff --exit-code --stat <branch> <merge commit> --
  ```

  The names travel NUL-separated, so spaces, emoji and other non-ASCII characters in a path survive. The last command exits 0 when every file the branch changed reached the default branch as the branch had it. A non-zero exit means they differ: stop and show the user its output.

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
