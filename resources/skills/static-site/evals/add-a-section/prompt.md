---
tags: [static-site]
max_turns: 40
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill, Write, Edit, Bash]
---

Our site in ./site is Astro. Add a Pricing section with two plans, Solo (free) and Team ($6 a month per person), and put it in the menu.

Input files: site/astro.config.mjs, site/package.json, site/public/site.css, site/src/layouts/Base.astro, site/src/pages/index.astro, site/src/pages/install.astro
