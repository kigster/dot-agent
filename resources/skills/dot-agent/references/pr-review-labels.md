# pr-review-labels

Sets the review labels on a GitHub pull request, and marks a pull request or an issue completed or merged. It creates a label the repository lacks, with its colour, and prints the labels that are there afterwards.

It needs `gh`, logged in. The dot-agent gem puts it on `PATH`, and `dota install` also copies it to `~/.agents/bin`.

## Commands

| Command                                    | Label it sets                   | Colour    | Who runs it, and when                                                                |
| ------------------------------------------ | ------------------------------- | --------- | ------------------------------------------------------------------------------------ |
| `pr-review-labels <pr> start`              | `review-in-progress`            | `#FFBE20` | Reviewer, before reading the diff. Takes `review-addressed` off                      |
| `pr-review-labels <pr> verdict approved`   | `review-approved`               | `#0e8a16` | Reviewer: nothing to fix                                                             |
| `pr-review-labels <pr> verdict passed`     | `review-passed`                 | `#E8E890` | Reviewer: nothing blocks, but it could be better                                     |
| `pr-review-labels <pr> verdict rejected`   | `review-rejected`               | `#b60205` | Reviewer: something must be fixed. Blocks the merge, and takes `completed` off       |
| `pr-review-labels <pr> opsec ok`           | `review-opsec-ok`               | `#0e8a16` | Reviewer: no exploitable hole, no leaked secret                                      |
| `pr-review-labels <pr> opsec issue`        | `review-opsec-issue`            | `#FF9050` | Reviewer: a hole or a secret. Blocks the merge                                       |
| `pr-review-labels <pr> risk low`           | `low-risk-ai-mergeable`         | `#c2e0c6` | Reviewer: very unlikely to break production                                          |
| `pr-review-labels <pr> risk human`         | `human-should-merge-this`       | `#c2e0c6` | Reviewer: high blast radius, so a human should merge it                              |
| `pr-review-labels <pr> addressed`          | `review-addressed`, `completed` | `#A2FF02` | Implementer, once every thread is answered and every fix pushed: review it again     |
| `pr-review-labels <pr> conflicts resolved` | `conflicts-resolved`            | `#008B75` | Whoever resolved the conflicts with the base branch, once pushed                     |
| `pr-review-labels <pr or issue> complete`  | `completed`                     | `#00FF00` | Implementer, once the change is built and its pull request is open: ready for review |
| `pr-review-labels <pr or issue> merged`    | `merged`                        | `#8250df` | Whoever merged it, once the work is on the default branch                            |
| `pr-review-labels <pr or issue> show`      | none                            |           | Anyone: prints the labels, one per line                                              |

`<pr>` is `https://github.com/OWNER/REPO/pull/N`, and an issue is `https://github.com/OWNER/REPO/issues/N`. A bare number is refused.

A pull request holds one verdict, one opsec and one risk label at most. Setting one takes off the others of its group. `complete` and `merged` take nothing off.

`completed` means that the change is built and ready for review. A rejection takes it off, and `addressed` puts it back. It stays on during the review and after an approval, so the pull requests that wait for a reviewer are those with `completed` and none of `review-in-progress`, `review-approved` and `review-passed`, and those with `review-addressed`, whatever their verdict was.

After a rejection is answered, `review-rejected` stays beside `review-addressed` until the reviewer who set it lifts it.

`merged` goes on the pull request and on each issue it closes. It is the purple of a merged pull request on GitHub.

## Flags

- `-n`, `--dry-run`: print the `gh` commands, change nothing.

- `--label <label>...`, with `complete` only: more labels to add, separated by spaces or commas. Quote one that has a space. A missing one is created. A label that has its own command is refused.

  ```bash
  pr-review-labels https://github.com/acme/widgets/issues/12 complete --label shipped "needs docs"
  ```

- `--clear-blocking`: let a verdict or opsec call take off `review-rejected`, `review-opsec-issue` or `do not merge`. Only for the reviewer who set it, once the fix is in.

## Exit codes

| Code | Meaning                            | What to do                                                                                                                   |
| ---- | ---------------------------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| 0    | Done                               |                                                                                                                              |
| 1    | `gh` failed; its error is printed  | On a 404 check the URL and your access. On a 401 run `gh auth status`; a stale `GH_TOKEN` is already ignored                 |
| 2    | Wrong arguments, or not such a URL | Read the usage it prints. `start`, `verdict`, `opsec`, `risk`, `addressed` and `conflicts` take a pull request, not an issue |
| 3    | A blocking label is in the way     | If another reviewer set it, leave it and report it. If you did, and the fix is in, run again with `--clear-blocking`         |
