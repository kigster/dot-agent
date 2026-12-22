"""Convert gitleaks.toml to the JSON that Dot::Agent::Secrets::Rules reads."""

import json
import sys
import tomllib

RULE_KEYS = ("id", "description", "regex", "entropy", "secretGroup", "keywords", "path")
ALLOW_KEYS = ("regexTarget", "regexes", "stopwords", "paths")


def pick(table: dict, keys: tuple[str, ...]) -> dict:
    """Return the entries of table under keys, in the order of keys."""
    return {key: table[key] for key in keys if key in table}


def convert(source: dict, version: str) -> dict:
    """Return the rules that have an expression, with the allowlists dota can apply."""
    rules = []
    for rule in source["rules"]:
        if "regex" not in rule:
            continue
        kept = pick(rule, RULE_KEYS)
        allowlists = [pick(entry, ALLOW_KEYS) for entry in rule.get("allowlists", []) if entry.get("condition") != "AND"]
        rules.append(kept | ({"allowlists": allowlists} if allowlists else {}))
    return {"version": version, "allowlist": pick(source["allowlist"], ALLOW_KEYS), "rules": rules}


if __name__ == "__main__":
    with open(sys.argv[1], "rb") as toml:
        json.dump(convert(tomllib.load(toml), sys.argv[2]), sys.stdout, indent=1, ensure_ascii=False)
    print()
