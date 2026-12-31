# pr-review-labels

Sets the review labels on a GitHub pull request, and marks a pull request or an issue completed. It creates a label the repository lacks, with its colour, and prints the labels that are there afterwards.

It needs `gh`, logged in. The dot-agent gem puts it on `PATH`, and `dota install` also copies it to `~/.agents/bin`.

## Commands

| Command                                   | Label it sets             | Colour    | Who runs it, and when                                                                      |
| ----------------------------------------- | ------------------------- | --------- | ------------------------------------------------------------------------------------------ |
| `pr-review-labels <pr> start`             | `review-in-progress`      | `#FFBE20` | Reviewer, before reading the diff                                                          |
| `pr-review-labels <pr> verdict approved`  | `review-approved`         | `#0e8a16` | Reviewer: nothing to fix                                                                   |
| `pr-review-labels <pr> verdict passed`    | `review-passed`           | `#E8E890` | Reviewer: nothing blocks, but it could be better                                           |
| `pr-review-labels <pr> verdict rejected`  | `review-rejected`         | `#b60205` | Reviewer: something must be fixed. Blocks the merge                                        |
| `pr-review-labels <pr> opsec ok`          | `review-opsec-ok`         | `#0e8a16` | Reviewer: no exploitable hole, no leaked secret                                            |
| `pr-review-labels <pr> opsec issue`       | `review-opsec-issue`      | `#FF9050` | Reviewer: a hole or a secret. Blocks the merge                                             |
| `pr-review-labels <pr> risk low`          | `low-risk-ai-mergeable`   | `#c2e0c6` | Reviewer: very unlikely to break production                                                |
| `pr-review-labels <pr> risk human`        | `human-should-merge-this` | `#c2e0c6` | Reviewer: high blast radius, so a human should merge it                                    |
| `pr-review-labels <pr or issue> complete` | `completed`               | `#00FF00` | A pull request: whoever sees that nothing is left to do. An issue: whoever merged the work |
| `pr-review-labels <pr or issue> show`     | none                      |           | Anyone: prints the labels, one per line                                                    |

`<pr>` is `https://github.com/OWNER/REPO/pull/N`, and an issue is `https://github.com/OWNER/REPO/issues/N`. A bare number is refused.

A pull request holds one verdict, one opsec and one risk label at most. Setting one takes off the others of its group. `complete` takes nothing off.

`completed` on a pull request means it is ready to merge: approved or passed, every thread answered, CI green. On an issue it means the work is on the default branch. No command takes it off, so a reviewer who starts a new round does: `gh pr edit <n> --remove-label completed`.

## Flags

- `-n`, `--dry-run`: print the `gh` commands, change nothing.

- `--label <label>...`, with `complete` only: more labels to add, separated by spaces or commas. Quote one that has a space. A missing one is created. A review label is refused, since it has its own command.

  ```bash
  pr-review-labels https://github.com/acme/widgets/issues/12 complete --label shipped "needs docs"
  ```

- `--clear-blocking`: let a verdict or opsec call take off `review-rejected`, `review-opsec-issue` or `do not merge`. Only for the reviewer who set it, once the fix is in.

## Two labels it does not set

The implementer sets `review-addressed` to submit a pull request again, once every thread is answered and every fix pushed:

```bash
gh label create review-addressed --color A2FF02 2>/dev/null
gh pr edit <n> --add-label review-addressed
```

The reviewer takes it off when the next review starts: `gh pr edit <n> --remove-label review-addressed`.

Whoever resolves conflicts with the base branch sets `conflicts-resolved` (`008B75`) the same way.

## Exit codes

| Code | Meaning                            | What to do                                                                                                           |
| ---- | ---------------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| 0    | Done                               |                                                                                                                      |
| 1    | `gh` failed; its error is printed  | On a 404 check the URL and your access. On a 401 run `gh auth status`; a stale `GH_TOKEN` is already ignored         |
| 2    | Wrong arguments, or not such a URL | Read the usage it prints. `start`, `verdict`, `opsec` and `risk` take a pull request, not an issue                   |
| 3    | A blocking label is in the way     | If another reviewer set it, leave it and report it. If you did, and the fix is in, run again with `--clear-blocking` |
