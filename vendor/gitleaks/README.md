# The rules of gitleaks, vendored

`dota local gather` warns about files that look like they hold a secret, by the rules of [gitleaks](https://github.com/gitleaks/gitleaks) by Zachary Rice. Only its rules are here, not the program.

- Origin: <https://github.com/gitleaks/gitleaks/blob/v8.30.1/config/gitleaks.toml>
- Version: v8.30.1
- License: MIT, see `LICENSE`
- Changed: the TOML is converted to JSON, since Ruby reads no TOML by itself. The expressions are as published; `Dot::Agent::Secrets::Rules` translates the two spellings Ruby does not know. Left out: `pkcs12-file`, which is a file name and no expression, and the one allowlist that needs a path and a line together.

To update it, convert the new file and write its version above:

```bash
curl -fsSL https://raw.githubusercontent.com/gitleaks/gitleaks/VERSION/config/gitleaks.toml -o /tmp/gitleaks.toml
python3 vendor/gitleaks/convert.py /tmp/gitleaks.toml VERSION > vendor/gitleaks/rules.json
just test spec/dot/agent/secrets_spec.rb
```
