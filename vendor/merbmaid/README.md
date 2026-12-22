# merbmaid, vendored

`dota concept show` draws its flowcharts with [merbmaid](https://github.com/peterc/merbmaid) by Peter Cooper, which renders Mermaid as text. It is copied here because it is not published on RubyGems.

- Origin: <https://github.com/peterc/merbmaid>
- Version: 0.1.0, commit `7d5a0898778210cf2dcae4b7d81f709e69ed2fe4`
- License: MIT, see `LICENSE`
- Copied, unmodified: `lib/` and `LICENSE`

To update it, read the new source, replace both from a clone, and write the new version and commit above:

```bash
git clone https://github.com/peterc/merbmaid /tmp/merbmaid
git -C /tmp/merbmaid checkout COMMIT
rm -r vendor/merbmaid/lib vendor/merbmaid/LICENSE
cp -R /tmp/merbmaid/lib /tmp/merbmaid/LICENSE vendor/merbmaid/
just test spec/dot/agent/concept/diagrams_spec.rb
```
