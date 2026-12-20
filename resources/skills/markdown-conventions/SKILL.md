---
name: markdown-conventions
description: "Markdown conventions, and the one way mdformat may be installed. Use when writing, formatting or reformatting Markdown, and whenever mdformat is about to be installed or run: a Homebrew mdformat cannot see its own plugins and must be uninstalled on sight."
---

# Markdown

## Writing

- Format every Markdown file you write (specs, `README.md`, `AGENTS.md`) with `mdformat --wrap no`.

- Draw a Mermaid diagram wherever a picture explains faster: architecture, state flow, sequence, class or ER diagrams.

- Use a regular dash, never an em dash. Use straight double quotes (single quotes inside them), never curly quotes. This holds in Markdown and in every other document, comment, commit message and command.

- Use admonitions (GitHub alerts) where appropriate. Put an empty `>` line between the label and the text:

  ```markdown
  > [!CAUTION]
  >
  > This step drops the table.
  ```

- No agent name, "Generated with ..." line or session URL in a PR description, commit or document, unless the user asks for one.

## mdformat

A Homebrew `mdformat` cannot see its plugins. If `brew list mdformat` succeeds, run `brew uninstall mdformat`.

Install it in a uv environment in the home directory, after confirming with the user:

```bash
cd ~
UV_VENV_CLEAR=1 uv venv
source .venv/bin/activate
grep -q 'bin/activate' ~/.bashrc || echo 'source ~/.venv/bin/activate' >> ~/.bashrc
grep -q 'bin/activate' ~/.zshrc || echo 'source ~/.venv/bin/activate' >> ~/.zshrc
uv pip install mdformat mdformat-gfm mdformat-frontmatter mdformat-footnote \
  mdformat-gfm-alerts mdformat-admon mdformat-tables
```

Every project's `justfile` gets a `format-markdown` recipe:

```just
format-markdown:
    fd -e md -X mdformat --wrap no
```
