---
tags: [project-justfile]
max_turns: 40
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill, Write, Edit, Bash]
---

Set up just for this crate: I want the standard project recipes, including one that prints the Homebrew formula snippet for this release.

Input files: Cargo.lock, Cargo.toml, README.md, src/main.rs
