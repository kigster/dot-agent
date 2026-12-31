---
name: pr-review-cycle
description: "How an implementer and a reviewer take one pull request from opened to merged: each role's steps in order, the emoji review, and which labels each role sets or removes. Use when asked to review a PR, to respond to, address or handle review comments or PR feedback (from humans or bots such as Copilot and CodeRabbit), when acting as a pull request's reviewer or implementer, when setting, lifting or reading review labels (review-rejected, review-addressed, review-approved), when rebasing and merging an approved PR, or when your pull requests are being reviewed while you work."
---

# The pull request review cycle

One pull request, two roles, each its own agent:

- **Implementer**: builds the change, opens the PR, answers every review thread and fixes what the review proves wrong. It merges nothing and leaves every label the reviewer set.
- **Reviewer**: reviews, posts the emoji review and the verdict, and sets the verdict, opsec and risk labels. A Claude Code reviewer also merges (see "Who merges").

A **dispatcher** (the session that launched both, or the user) relays between them, and merges when the reviewer cannot: findings go back to the same implementer, and the same reviewer re-reviews. Which agents to launch, on which models and in which worktrees, is the `multi-agent-work` skill.

## What you need

- **`gh`** (the GitHub CLI, logged in), **`jq`** and **Bash 4.4 or newer**, which `scripts/pr-reviews` uses. macOS ships Bash 3.2, so install a newer one (`brew install bash`) and keep it first on `PATH`.
- **`~/.agents/bin/pr-review-labels`, `create-worktree` and `setup-worktree`**: `dota install` copies them into `~/.agents/bin`, which may not be on `PATH`. This skill calls them by their full path.
- **`alock`**, advisory file locks, from the `agent-lock` gem: `gem install agent-lock`, and load the `agent-lock` skill before the first claim. It uses its default lock store. When the project names another store, add `-u <url>` to every `alock` call.
- Optional: the `pr-review-toolkit:review-pr` skill (plugin `pr-review-toolkit`) for a deeper review, and the `/create-pr` skill to open a PR. Without them the reviewer reviews the diff itself, and the implementer uses `gh pr create --fill`.
- Optional, for a dispatcher: `multi-agent-work` says when to use `lavish` (see that skill's own documentation) and OpenLanes (<https://github.com/kigster/openlanes>). This skill works without them.

Find your role and read its reference before your first step:

- **Implementer**, or anyone answering review comments on their own pull requests: [`references/implementer.md`](references/implementer.md)
- **Reviewer**: [`references/reviewer.md`](references/reviewer.md)

## The cycle

```mermaid
flowchart LR
  I[Implementer: build, push, open PR, completed] --> R[Reviewer: start, emoji review, labels]
  R -->|rejected| F[Implementer: answer every thread, fix, push, review-addressed]
  F --> R
  R -->|approved or passed| M[Merger: rebase, push with lease, green CI, merge, verify, merged]
  M -->|red CI| F
```

1. **Implementer** opens the PR, labels it `completed`, which says that it is ready for review, reports its URL and waits.
1. **Reviewer** marks the review started, posts one review and a verdict comment, and sets the labels. `rejected`: it reports and waits. `approved` or `passed`: a Claude Code reviewer goes straight on to step 4 in the same run; any other reviewer reports, and the dispatcher takes step 4.
1. **Rejected:** the dispatcher sends the review to the same implementer. It answers every thread, fixes, pushes, runs `pr-review-labels <PR URL> addressed`, which puts `completed` back, and reports. The dispatcher resumes the same reviewer, which re-reviews and lifts its own block once nothing blocks. After three rounds on one finding, the human decides.
1. **Approved or passed:** the merger rebases onto the default branch, pushes with a lease, waits for green CI, merges, verifies the merge and labels the PR `merged`, as `references/reviewer.md` sections 3 and 4 say. Red CI goes back to step 3. On a `human-should-merge-this` PR the merger first makes the judgment call below.

Done when the merger reports the merge verified on the default branch, or the owner has been asked about a `human-should-merge-this` PR.

## Who merges

- **The reviewer**, when it is a Claude Code sub-agent the dispatcher spawned: it goes on from an `approved` or `passed` verdict to the merge in the same run.
- **The dispatcher**, when the reviewer is any other agent or bot (Codex, Copilot, CodeRabbit, another tool): once the PR is `approved` or `passed`, it runs the same rebase, lease push, green-CI wait, merge and tree verification. A reviewer that sets no labels (a bot) leaves them to the dispatcher, which reads its review and sets the verdict, opsec and risk labels with `pr-review-labels` before it merges.
- The implementer never merges.

`human-should-merge-this` marks a PR on an application running in production, or a risky PR on a Ruby gem: deploys or deploy configuration, database migrations, a public gem API or a release (version, gemspec, breaking change), security (authentication, permissions, secrets), or changes to stored data. The reviewer sets it with `risk human` for any of those. On such a PR the merger judges the risk:

- **Clearly contained** (the change is small, covered by tests, and reversible by a revert): merge, and say in the report why the risk is contained.
- **Otherwise:** stop at green and report the PR ready. The dispatcher asks the owner whether it may be merged, and merges only on a yes.

## Emoji review

Every review comment, and every line of the review summary, opens with its emoji.

| Emoji | Meaning                                                                           | Blocks merge |
| ----- | --------------------------------------------------------------------------------- | ------------ |
| 🔴    | Bug: wrong behaviour, a crash, red CI, a failing or missing test for changed code | yes          |
| 🛑    | Hazard: a security hole, data loss, an unrequested breaking change                | yes          |
| 🚫    | Wrong approach: needs a rewrite                                                   | yes          |
| 🤔    | Could be better: naming, a simpler way, an edge case that is not a bug            | no           |
| 👍    | Genuinely good code, earned rather than added for balance                         | no           |

The verdict comment is `✅✅✅✅✅` when nothing blocks, or `❌❌❌❌❌` while any 🔴, 🛑 or 🚫 is open, then one line of why and the blocking items.

When reviewer and implementer post as one GitHub login, `scripts/pr-reviews` tells their comments apart by content: a comment that has a line opening with one of these emoji or a verdict is the reviewer's, any other comment of that login is an answer. So:

- A reviewer who rejects a rebuttal, or answers a reply with a new point, opens the comment with the finding's emoji (🔴, 🛑, 🚫 or 🤔). Plain text there reads as the implementer's answer, and the thread is marked `answered`.
- A reviewer who accepts a rebuttal writes plain text with no emoji. An opening 👍 would put the thread back in the implementer's queue.
- The implementer never opens a line with one of these emoji: it quotes a point with `>` instead.

## Labels

The reviewer sets its labels with `~/.agents/bin/pr-review-labels` (`--help` for usage). Each call creates a missing label with its colour, removes the other labels of its group, and refuses with exit 3 to remove a blocking label unless `--clear-blocking` says the reviewer who set it is lifting it. The implementer sets `completed` and `review-addressed` with it, the merger `merged`, and whoever resolves conflicts with the base `conflicts-resolved`: every label has its command.

| Label                     | Colour    | Meaning                                                         | Set by                                      | Removed by                                                                      |
| ------------------------- | --------- | --------------------------------------------------------------- | ------------------------------------------- | ------------------------------------------------------------------------------- |
| `completed`               | `#00FF00` | Built, and ready for review                                     | Implementer: `complete`                     | The reviewer's `verdict rejected`; `addressed` puts it back                     |
| `review-in-progress`      | `#FFBE20` | Review started, no verdict yet                                  | Reviewer: `start`                           | The reviewer's verdict call                                                     |
| `review-approved`         | `#0e8a16` | No open 🔴, 🛑 or 🚫; follows SOLID, fully tested, well written | Reviewer: `verdict approved`                | The reviewer's next `start` or verdict                                          |
| `review-passed`           | `#E8E890` | No open 🔴, 🛑 or 🚫; has 🤔 points                             | Reviewer: `verdict passed`                  | The reviewer's next `start` or verdict                                          |
| `review-rejected`         | `#b60205` | A 🔴, 🛑 or 🚫 is open                                          | Reviewer: `verdict rejected`                | Only the reviewer who set it: `--clear-blocking <url> verdict approved\|passed` |
| `review-opsec-ok`         | `#0e8a16` | No exploitable hole, no leaked secret                           | Reviewer: `opsec ok`                        | The reviewer's next opsec call                                                  |
| `review-opsec-issue`      | `#FF9050` | A hole or a secret must be fixed                                | Reviewer: `opsec issue`                     | Only the reviewer who set it: `--clear-blocking <url> opsec ok`                 |
| `low-risk-ai-mergeable`   | `#c2e0c6` | Merging is very unlikely to break production                    | Reviewer: `risk low`                        | The reviewer's next risk call                                                   |
| `human-should-merge-this` | `#c2e0c6` | Production or risky gem change: see "Who merges"                | Reviewer: `risk human`                      | The reviewer's next risk call                                                   |
| `review-addressed`        | `#A2FF02` | Every thread answered, every blocking point fixed and pushed    | Implementer: `addressed`                    | The reviewer's `start`                                                          |
| `merged`                  | `#8250df` | The work is on the default branch                               | Merger: `merged`                            | Nobody                                                                          |
| `conflicts-resolved`      | `#008B75` | Conflicts with the base were resolved on the branch             | Whoever resolved them: `conflicts resolved` | Nobody                                                                          |

- `review-rejected`, `review-opsec-issue` and the older `do not merge` block a merge. Risk labels never block by themselves: `human-should-merge-this` only decides who merges, as "Who merges" says.
- A verdict may be set while checks are still pending. The merge waits for green CI, and red CI goes back to the implementer.
- `complete` and `merged` take an issue as well as a pull request, change no other label and do not replace a verdict. `complete --label <label>...` adds more labels beside `completed`, except those the other commands set.
- Every label belongs to the agent that set it. A tool that replaces a PR's whole label set reads it first and writes back the full set.
