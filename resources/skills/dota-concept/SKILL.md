---
name: dota-concept
description: "See how dota works: opens its diagrams as an HTML page in your browser, or explains it in words."
argument-hint: "[explain|show]"
disable-model-invocation: true
---

# /dota-concept

| Argument  | Command                | What the user gets                           |
| --------- | ---------------------- | -------------------------------------------- |
| none      | `dota concept mermaid` | The diagrams, as an HTML page in the browser |
| `show`    | `dota concept show`    | The same diagrams, drawn in the terminal     |
| `explain` | `dota concept explain` | The design in words                          |

Without an argument always open the HTML page. When no browser can open, as over SSH, say so and run `dota concept show`. Show what `show` and `explain` print as it is.

How `dota` works, and what never to edit by hand: the `dot-agent` skill.
