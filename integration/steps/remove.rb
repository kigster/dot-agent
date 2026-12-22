# frozen_string_literal: true

# After it, the check that ends every step proves that what the user made is
# still there: beside the profile as it was, and in the profile from its remote.
Integration::Journey.step "local remove takes everything off again, and nothing of the user's" do
  laptop.keep(laptop.profile(".env"), "TOKEN=only-on-this-laptop\n")
  before = laptop.snapshot
  laptop.dota("local", "remove", "--yes", status: 78)
  expect "a profile that is not all on the remote stays, and so does the rest", laptop.changes_since(before).empty?

  installed = desk.read(".agents/.dot-agent-installed.csv").lines.drop(1).map { it.split(",").first }
  desk.dota("local", "remove", "--yes")

  expect("every file and link dota installed is gone", installed.none? { File.exist?(desk.path(it)) || File.symlink?(desk.path(it)) })
  expect "the profile is gone", !File.exist?(desk.path(Integration::Home::PROFILE))

  desk.run("git", "clone", "--quiet", remote, "profile-again")
  %w[src/skills/enigma/SKILL.md src/plugins/hut-eight/commands/decode.md context/about-me.md].each do |file|
    desk.moved(desk.profile(file), "profile-again/#{file}")
  end
end
