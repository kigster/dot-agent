---
name: rails-credentials-structure
description: "List the keys in encrypted Rails credentials without printing a single secret value. Use whenever you need to know which keys exist in config/credentials for any environment, for example to wire a credentials.dig(...) lookup, instead of running a bare credentials:show."
---

# Rails credentials: keys only

`rails credentials:show` prints every secret into the transcript and the logs. Pipe it through a filter that parses the YAML and prints only hash keys. Values, list items and multi-line strings never reach the output. Run it from the app root, with the environment's key available:

```bash
bin/rails credentials:show --environment production | ruby -ryaml -rdate -e '
  walk = ->(node, depth) { node.each { |key, value| puts "#{"  " * depth}#{key}:"; walk.(value, depth + 1) if value.is_a?(Hash) } if node.is_a?(Hash) }
  walk.(YAML.safe_load($stdin.read, permitted_classes: [Symbol, Date, Time], aliases: true), 0)'
```

- Use `--environment development` or `staging` for those files, or drop the flag for `config/credentials.yml.enc`.
- Indentation survives, so nested keys read as a tree.
- In a direnv project, prefix it with `direnv exec .`.
- A list prints as its key alone; its items are values.
