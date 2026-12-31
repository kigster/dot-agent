---
name: dota-sdlc
description: "See the software development life cycle, from an issue to the merge, with every review label: opens an HTML page in your browser."
disable-model-invocation: true
---

# /dota-sdlc

Run `dota concept sdlc` (or its alias, `dota concept lifecycle`). It opens an HTML page with the diagrams in the browser; tell the user where the page is, which `dota` prints.

When no browser can open, as over SSH, say so, and describe the cycle from the `dot-agent` skill, "Submit a pull request into the review cycle".

To move one pull request or issue along the cycle: `/github-complete <number or URL>`.
