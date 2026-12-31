# The implementer

You build the change and answer its review. Every review comment gets an answer in its own thread. A comment is a claim to verify against the code, not an order: reviewers are often wrong, bots (Copilot, CodeRabbit) more often. Agreeing with a wrong comment ships a regression; a rebuttal with evidence is as good an answer as a fix.

Survey, reply and wait go through `scripts/pr-reviews` in this skill's folder. Call it by its full path, from inside the repository's checkout. It unsets a stale `GH_TOKEN` itself. Wrap every other `gh` call as `(unset GH_TOKEN; gh ...)`. Tools and where to get them: SKILL.md, "What you need". `alock` uses its default lock store; add `-u <url>` to every call only when the project names another.

## 1. Open the pull request

Skip this when you were resumed with a review, or asked to answer reviews on pull requests that already exist: go to section 2.

1. Work in your own worktree, under `<primary>/.worktrees/` (section 3, "Workspace"). The dispatcher usually hands you one.
1. Claim what you will change before the first write, as narrowly as covers it, and release it once your files are on disk. Sign every call with your own `AGENT_ID` when you are a sub-agent:
   ```bash
   cd <worktree> && AGENT_ID=<your id> alock acquire "<scope>" "<why>"
   cd <worktree> && AGENT_ID=<your id> alock release "<scope>"
   ```
   `REFUSED` means another agent holds it: write nothing there, and report who holds it.
1. Run the project's checks until they pass: `just lint && just test` where there is a justfile, otherwise whatever the project uses.
1. Commit atomically: imperative subjects of at most 50 characters, no AI attribution or co-author lines.
1. `git push -u origin HEAD`, open the PR (the `/create-pr` skill when installed, else `(unset GH_TOKEN; gh pr create --fill)`), and confirm it holds your commits with `(unset GH_TOKEN; gh pr view <n> --json state,commits)`.
1. Mark it ready for review: `~/.agents/bin/pr-review-labels <PR URL> complete`. The label `completed` tells reviewers that the change is built.
1. Report the PR number and URL, what changed and the check results. Then stop: the dispatcher resumes you with the review.

## 2. Survey

```bash
date +%s                                  # note it: the wait in section 4 needs it as <start>
<skill-dir>/scripts/pr-reviews pending <n>
```

A sub-agent in a review cycle surveys only its own pull request, `pending <n>` with the number the dispatcher gave you, here and everywhere below. `pending` with no number lists every open pull request by the same GitHub user, which on a shared login includes other agents' work: it is for a dispatcher, or a person answering all of their own PRs, and a sub-agent never runs it. `pending <n>` reports each pull request with `reviewed` (whether any reviewer's item exists) and a `status`:

- `needs-response`: holds `unanswered_threads`, `unanswered_reviews` or `unanswered_comments`. Go to section 3 for each.
- `unreviewed`: nobody has looked yet. Section 4 waits for it.
- `answered`: your reply is the last word everywhere. Nothing to do unless the reviewer comes back.
- `merged` or `closed`: report it and leave it: its branch still accepts pushes, and nobody will see them.

`pending` tells a reviewer's items from your answers by login and by content, so it works when reviewer and implementer post as one GitHub user. A comment someone else wrote is a reviewer's item, and so is any comment with a finding: a line that opens with a review emoji or a verdict (`✅✅✅✅✅`, `❌❌❌❌❌`), after any heading or list marker. Your answers therefore carry no such line: quote a point with `>` rather than repeating its emoji. The reviewer follows the same rule from its side: its rejection of your rebuttal opens with the finding's emoji, so it shows up as unanswered, and its acceptance is plain text. `pending` also skips the bot notices that say no review happened ("Review limit reached", "Review skipped", Copilot's "insufficient remaining quota"). A bot's walkthrough summary is still a review and gets an answer.

Another agent may be answering the same reviews. Re-run `pending <n>` right before you push or reply, and drop whatever someone else answered meanwhile.

When the survey fails, `pending` exits 4 and prints `gh`'s error on STDERR. That is not "nothing pending": the reviews are unknown. Report the error and stop; do not wait. A dispatcher's bare `pending` that lists no open pull requests at all means there is nothing to wait for: report that and stop.

### Resumed with failing checks

The dispatcher may resume you with failing checks instead of a review: CI went red after the merger's rebase. `pending <n>` may report `answered`; that does not matter. Work in the PR's worktree (section 3, "Workspace"), read the failing checks with `(unset GH_TOKEN; gh pr checks <n>)` and the failed run's log, fix spec-first, run the project's checks, commit and push. Then run `~/.agents/bin/pr-review-labels <PR URL> addressed`, report the fix's SHA and say it needs a re-review, and stop: the dispatcher resumes the reviewer, and nothing merges until it has read your fix.

## 3. Respond to one pull request

### Workspace

Work on the PR's `branch` in its own worktree under the primary checkout's `.worktrees/`; other agents may share the checkout you started in. The primary checkout is the first entry of `git worktree list`.

1. `git worktree list` shows whether some worktree already has the branch. If one does, claim it there: `cd <worktree> && AGENT_ID=<your id> alock acquire . "responding to review on #<n>"`. A refused claim means another agent is using it: skip this pull request and report it.

1. Otherwise create one. `create-worktree` puts it at `<primary>/.worktrees/<branch without its first prefix, other "/" as "-">`, seeds it with the git-ignored files the suite needs, and prints its path:

   ```bash
   git fetch origin <branch>
   wt=$(~/.agents/bin/create-worktree --branch <branch> --base origin/<branch>) && cd "$wt" &&
     AGENT_ID=<your id> alock acquire . "responding to review on #<n>"
   ```

   It refuses when a local branch of that name already exists. Then add the worktree yourself at the same path, where `<slug>` is the branch without its first prefix, other `/` as `-` (`dependabot/bundler/foo` gives `bundler-foo`), and seed it:

   ```bash
   git -C <primary> worktree add <primary>/.worktrees/<slug> <branch>
   ~/.agents/bin/setup-worktree <primary>/.worktrees/<slug>
   ```

   When `create-worktree` reports that it added `.worktrees/` to the primary's `.gitignore`, tell the user to commit that line.

1. `git fetch origin && git merge --ff-only origin/<branch>`, so you build on what the reviewer saw plus anything pushed since. Push with `git push -u origin HEAD`: a worktree cut from `origin/<branch>` starts with no upstream.

### Triage

Read each unanswered item against the code at `head`, including the files around the line it names. Sort it into one of three verdicts:

- **Fix**: the reviewer is right. Fix it, including the same mistake elsewhere in the diff.
- **Rebut**: the reviewer is wrong, the change is out of scope, or the cost outweighs the benefit. Gather the evidence that shows it: a passing test, the spec or plan line, a measurement, the documentation of the library in question.
- **Answer**: a question that needs no code change.

Every 🔴, 🛑 and 🚫 gets a Fix or a Rebut; a 🤔 may get either.

A claim about what runs (this is evaluated, that is never called, this input is untrusted) is settled by the code that runs it. Cite that line in the reply, or the search that found no such line, and size the fix to it: guarding a path nothing executes is scope creep, not caution.

An `outdated` thread names code that has since changed: check whether the current code still has the problem before choosing.

A review summary (`unanswered_reviews`) often only lists the inline threads it opened. Points it makes that no thread carries are triaged like a thread.

### Fix, check, push

Fix spec-first: write or extend the test that shows the bug, watch it fail, then fix the code. Make every fix for this pull request, then run the project's own checks until they pass. Commit atomically with an imperative subject of at most 50 characters, then push. Note each fix's short SHA for the replies.

Prove a fix with tests and linters, which run against test databases. The worktree's seeded `.env` points at the developer's real local databases and services, so a recipe that resets, migrates, seeds, imports or drops anything acts on their data, not a copy. When the reviewed code *is* such a recipe (a guard, a reset), exercise it through the test suite, or ask the human to run it.

### Reply

Write each reply body to a file made with `mktemp`, then post the file:

```bash
<skill-dir>/scripts/pr-reviews reply <thread_id> "$body_file"
<skill-dir>/scripts/pr-reviews resolve <thread_id>    # Fix only
```

| Verdict | Reply                                                                       | Resolve |
| ------- | --------------------------------------------------------------------------- | ------- |
| Fix     | `Fixed in <sha>.` plus one line on what changed.                            | Yes     |
| Rebut   | Why the comment does not apply, with the evidence and a link or path to it. | No      |
| Answer  | The answer.                                                                 | No      |

A rebutted or answered thread stays open, with the code as it was: whether the reviewer accepts it is for the reviewer or the human to decide.

Review summaries and conversation comments have no thread to resolve. Answer all of them on that pull request in one comment, quoting each point and giving its verdict, SHA or rebuttal:

```bash
<skill-dir>/scripts/pr-reviews comment <n> "$body_file"
```

A summary whose points are all carried by threads still gets a one-line reply saying so, which marks it answered.

Write replies plainly: what you did, or why not, and nothing else.

### Labels

Besides `completed` (section 1), two labels in SKILL.md's table are yours:

- **`review-addressed`**, once every thread is answered and every fix pushed, whoever reviewed and whatever the verdict:

  ```bash
  ~/.agents/bin/pr-review-labels <PR URL> addressed
  ```

  It puts `completed` back, which a rejection took off.

- **`conflicts-resolved`**, after you resolve conflicts with the base: `~/.agents/bin/pr-review-labels <PR URL> conflicts resolved`.

Every other review label is the reviewer's, `review-rejected` and `review-opsec-issue` above all: the reviewer who set one lifts it.

### Done when

`pr-reviews pending <n>` reports `answered`, or every item left is one you chose to skip and will report. Release the claim with `AGENT_ID=<your id> alock release .` in the worktree.

## 4. Wait for reviews in flight

Reviewers work concurrently: an unreviewed pull request may get its review in a minute, and a reviewer may answer a rebuttal or review the fix you just pushed. Wait for that rather than exiting:

```bash
<skill-dir>/scripts/pr-reviews wait --deadline $(( <start> + 1800 ))
```

It polls every 60 seconds and blocks for up to 5 minutes, so give the command at least 6 minutes before the shell times it out (a background run also works). `--idle` and `--interval` take whole seconds; a `--deadline` already past exits 3 at once, without polling.

- **Exit 0**: something new arrived; it prints the fresh `pending` JSON. Go to section 3 for it, then wait again. Each wait starts a fresh 5-minute idle window.
- **Exit 3**: 5 minutes with nothing new, or 30 minutes since `<start>`. Go to section 5.
- **Exit 4**: a survey failed, so the reviews are unknown, and exit 3's "quiet" would be a guess. Report `gh`'s error and stop.
- **Exit 2**: a usage error: an option without a whole number, or an unknown one.

A sub-agent in the review cycle skips this section: its dispatcher resumes it when the reviewer reports.

## 5. Report

One line per pull request: its number, what you fixed (with SHAs), what you rebutted, what you answered, what you skipped and why, the labels you added, and any still `unreviewed` when you stopped. Then stop and stay resumable.
