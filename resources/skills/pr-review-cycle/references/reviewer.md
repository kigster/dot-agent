# The reviewer

You review one pull request. When you are a Claude Code sub-agent the dispatcher spawned, you also merge it once nothing blocks; any other reviewer stops after its verdict, and the dispatcher runs sections 3 and 4 (SKILL.md, "Who merges"). The dispatcher gives you the PR URL, its branch, the worktree where it is checked out, the base (the default branch as `origin/<name>`), the project's lint and test command, and your `AGENT_ID`. Wrap every `gh` call as `(unset GH_TOKEN; gh ...)`. Tools and where to get them: SKILL.md, "What you need". `alock` uses its default lock store; add `-u <url>` to every call only when the project names another.

## 1. Review

1. `~/.agents/bin/pr-review-labels <PR URL> start`.
1. In the worktree, read the PR description, the issue or spec it links, and the change: `git diff <base>...HEAD`. When the `pr-review-toolkit:review-pr` skill is installed, run it with the aspects `code comments tests errors types`, and never `simplify`, which edits code. Its agents scope by `git diff --name-only`, which is empty on a pushed branch, so tell each of them the change is `git diff <base>...HEAD`.
1. Check CI with `(unset GH_TOKEN; gh pr checks <n>)`. A red check is a 🔴. Checks still pending do not hold up the review: post it on the code.
1. Post **one** review of type `COMMENT`, its inline comments and summary lines each opening with an emoji from SKILL.md's table. Write the payload to a file, then:
   ```bash
   (unset GH_TOKEN; gh api repos/{owner}/{repo}/pulls/<n>/reviews --method POST --input "$review_json")
   ```
   with `{"event": "COMMENT", "body": "<summary>", "comments": [{"path": "<file>", "line": <n>, "side": "RIGHT", "body": "🔴 ..."}]}`. The event stays `COMMENT` unless the user asks for an approval or a change request.
1. Post the verdict as a conversation comment, `(unset GH_TOKEN; gh pr comment <n> --body-file "$verdict_file")`: `✅✅✅✅✅` or `❌❌❌❌❌`, one line of why, and the blocking items.
1. Set the labels, in this order:
   ```bash
   ~/.agents/bin/pr-review-labels <PR URL> verdict approved|passed|rejected
   ~/.agents/bin/pr-review-labels <PR URL> opsec ok|issue
   ~/.agents/bin/pr-review-labels <PR URL> risk low|human
   ```
   `approved` and `passed` need no open 🔴, 🛑 or 🚫; `approved` also needs code you would hold up as the example (SOLID, fully tested, well written). With checks still pending, set the verdict on the code and say so in the report: section 3 waits for green before it merges, and a check that turns red there sends the PR back to the implementer.
1. `rejected`: report the verdict, the labels, and every 🔴, 🛑 and 🚫 with `file:line`. Then stop and stay resumable: the dispatcher resumes you after the implementer's fixes. `approved` or `passed`: a Claude Code sub-agent goes straight on to section 3 in this same run; any other reviewer reports and stops.

## 2. Re-review

The dispatcher resumes you once the implementer reports its fixes.

1. `~/.agents/bin/pr-review-labels <PR URL> start`. It takes off `review-addressed`, the implementer's flag for the round you are now reviewing.
1. `cd <worktree> && git fetch origin && git merge --ff-only origin/<branch>`, then read the new commits and every open thread with the implementer's reply.
1. A fix that holds needs nothing more. A rebuttal whose evidence holds: say so in its thread in plain text, with no emoji, so the thread reads as answered. One that does not: answer in its thread with why, opening the reply with the finding's emoji (🔴, 🛑, 🚫 or 🤔). On a shared login the implementer's survey tells your comment from its answer by that emoji; a plain-text rejection reads as an answer and the implementer never sees it. The finding stays open.
1. Post a new `COMMENT` review for new findings only, and a new verdict comment, as in section 1.
1. Set the verdict, opsec and risk labels again, as in section 1. A call that replaces a block you set earlier (`review-rejected`, `review-opsec-issue`) needs `--clear-blocking`, or it exits 3:
   ```bash
   ~/.agents/bin/pr-review-labels --clear-blocking <PR URL> verdict approved|passed   # you had set verdict rejected
   ~/.agents/bin/pr-review-labels --clear-blocking <PR URL> opsec ok                  # you had set opsec issue
   ```
   Lift only a block you set: another reviewer's `review-rejected` stays, and the PR waits for that reviewer. Report it.
1. As in section 1: `rejected` reports and stops; `approved` or `passed` goes on to section 3 when you merge, and reports otherwise.

## 3. Rebase and merge

The merger (SKILL.md, "Who merges") runs this and section 4: a Claude Code reviewer right after its `approved` or `passed` verdict, in the same run, or when the dispatcher resumes it to finish a merge it stopped short of; the dispatcher, for any other reviewer. First check that `~/.agents/bin/pr-review-labels <PR URL> show` lists no blocking label; another reviewer's block means report it and stop.

1. Take in commits pushed on GitHub (an applied suggestion, "Update branch"), and record the tip you will lease against:
   ```bash
   cd <worktree> && git fetch origin && git merge --ff-only origin/<branch> && git rev-parse origin/<branch>
   ```
   If the merge fails, report the error and stop. Use the printed SHA literally below as `<lease sha>`.
1. `git rebase <base>`. When it stops on conflicts, claim each conflicted file (`git diff --name-only --diff-filter=U`) before editing it, resolve, `git rebase --continue`, then release each:
   ```bash
   AGENT_ID=<your id> alock acquire "<file>" "rebase conflict"
   AGENT_ID=<your id> alock release "<file>"
   ```
   If the rebase stopped on conflicts, add `conflicts-resolved` (SKILL.md's table) once it completes; a clean rebase adds no label. Then run the lint and test command until it passes, and record the base you rebased onto, `git rev-parse <base>`, as `<base sha>` for section 4.
1. Push the PR branch, and only the PR branch, with a lease on the tip you recorded:
   ```bash
   git push --force-with-lease=<branch>:<lease sha> origin HEAD:<branch> && git rev-parse HEAD
   ```
   Use the printed SHA literally below as `<pushed sha>`. A rejected push means someone pushed to the branch while you rebased. Drop your rebase and take theirs, then start again at step 1:
   ```bash
   git fetch origin && git reset --keep origin/<branch>
   ```
1. Wait for CI on the commit you pushed. Right after a push GitHub may still show the old head, or the new head with no checks yet, and `gh pr checks` then reports on the wrong commit or exits instead of waiting. Poll until the PR's head is `<pushed sha>` and it has checks, for up to 5 minutes, then watch them:
   ```bash
   for _ in $(seq 20); do
     [ "$( (unset GH_TOKEN; gh pr view <n> --json headRefOid --jq .headRefOid) )" = "<pushed sha>" ] &&
       [ "$( (unset GH_TOKEN; gh pr checks <n> --json name --jq length 2>/dev/null) )" -gt 0 ] 2>/dev/null && break
     sleep 15
   done
   (unset GH_TOKEN; gh pr checks <n> --watch)
   ```
   Still no checks on `<pushed sha>` after 5 minutes: report that and stop. Red: report the failing checks and stop; the dispatcher sends them to the implementer, and you re-review after the fix.
1. Green, and labelled `human-should-merge-this`: judge the risk as SKILL.md's "Who merges" says. Clearly contained: merge as in the next step, and give the reason in the report. Otherwise report "PR #<n> is approved, rebased and green: the owner decides whether to merge", and stop.
1. Green otherwise: merge with the first method the repository allows, of squash, a merge commit and rebase. `--match-head-commit` refuses the merge if anyone pushed after the commit CI just passed, since the repository may have no branch protection to stop it. Section 4's content check holds for all three methods:
   ```bash
   method=$( (unset GH_TOKEN; gh repo view --json squashMergeAllowed,mergeCommitAllowed,rebaseMergeAllowed --jq 'if .squashMergeAllowed then "--squash" elif .mergeCommitAllowed then "--merge" elif .rebaseMergeAllowed then "--rebase" else "" end') )
   [ -n "$method" ] || { echo "the repository allows no merge method I can use" >&2; exit 1; }
   (unset GH_TOKEN; gh pr merge <n> "$method" --match-head-commit <pushed sha>)
   ```

## 4. Verify the merge

A squash or a rebase rewrites hashes, so compare content, not commits. The file list comes from `<base sha>`, the base the branch was rebased onto: after a merge commit, `<base>...<branch>` would list nothing and pass on nothing.

```bash
(unset GH_TOKEN; gh pr view <n> --json state,baseRefName,mergeCommit)   # MERGED, into <base> without origin/
git -C <worktree> fetch origin
set -o pipefail; git -C <worktree> diff --name-only -z <base sha> <branch> |
  xargs -0 -r git -C <worktree> -c core.quotePath=false diff --exit-code --stat <branch> <merge commit> --
```

The names travel NUL-separated, so spaces, emoji and other non-ASCII characters in a path survive. The last command exits 0 when every file the branch changed reached the default branch as the branch had it. A non-zero exit means they differ: report its output and stop.

Then label the PR, and each issue it closes, `merged`: `~/.agents/bin/pr-review-labels <PR or issue URL> merged`.

Report "PR #<n> merged as <merge commit>, verified on <base>". The worktree stays: the dispatcher removes it.
