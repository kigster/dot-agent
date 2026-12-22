# frozen_string_literal: true

require "json"

# After it, the check that ends every step proves that what the user made is
# still there: beside the profile as it was, and in the profile from its remote.
Integration::Journey.step "local remove takes everything off again, and nothing of the user's" do
  # Up to date first: the removal asks the remote for its commits, and git keeps the new ones.
  laptop.dota("local", "pull")
  laptop.keep(laptop.profile(".env"), "TOKEN=only-on-this-laptop\n")
  before = laptop.snapshot
  laptop.dota("local", "remove", "--yes", status: 78)
  expect "a profile that is not all on the remote stays, and so does the rest", laptop.changes_since(before).empty?

  settings = ".claude/settings.json"
  theirs = JSON.parse(desk.read(Dir.glob("#{settings}.backup.on.*", base: desk.root).min))
  installed = desk.read(".agents/.dot-agent-installed.csv").lines.drop(1).map { it.split(",").first }
  desk.dota("local", "remove", "--yes")

  expect("every file and link dota installed is gone", installed.none? { File.exist?(desk.path(it)) || File.symlink?(desk.path(it)) })
  hooked = %w[.codex/hooks.json .config/amp/plugins/dota-hooks.ts .config/opencode/plugins/dota-hooks.ts .pi/agent/extensions/dota-hooks.ts]
  expect("every hook dota added is gone, and the user's own is still there",
         JSON.parse(desk.read(settings)) == theirs && hooked.none? { File.exist?(desk.path(it)) })
  expect "the profile is gone", !File.exist?(desk.path(Integration::Home::PROFILE))

  desk.run("git", "clone", "--quiet", remote, "profile-again")
  %w[src/skills/enigma/SKILL.md src/plugins/hut-eight/commands/decode.md context/about-me.md].each do |file|
    desk.moved(desk.profile(file), "profile-again/#{file}")
  end
  # `install` recorded this one after `local gather`, but dota never wrote it.
  saved = Dir.glob(".agents/.backups/skills/older-than-dota*/SKILL.md", base: desk.root)
  expect "a skill dota recorded but did not write is in ~/.agents/.backups, once", saved.size == 1
  desk.moved(".agents/skills/older-than-dota/SKILL.md", saved.first)
end
