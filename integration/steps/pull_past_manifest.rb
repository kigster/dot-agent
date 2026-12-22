# frozen_string_literal: true

# Each `refresh` changes the file manifest in the profile, on both machines,
# and nobody has to know that before a pull.
Integration::Journey.step "local pull goes past the file manifest" do
  manifest = laptop.profile("config/file-manifest.csv")
  publish = ->(edition) { upstream.publish("skills/typex/SKILL.md" => skill("typex", "#{edition} edition.")) }
  share = lambda do |machine|
    machine.dota("local", "commit")
    machine.dota("local", "push")
  end

  publish.call("First")
  laptop.dota("refresh")
  publish.call("Second")
  desk.dota("refresh")
  share.call(desk)

  laptop.dota("local", "pull")
  expect "the second machine has the commit, though its own manifest was not committed", laptop.git("rev-parse", "HEAD") == remote_head
  expect "the manifest has the rows of both", laptop.read(manifest).scan("skills/typex/SKILL.md").size == 2
  laptop.dota("refresh")
  expect "a refresh settles them, and leaves nothing to commit", laptop.git("status", "--porcelain").empty?

  publish.call("Third")
  laptop.dota("refresh")
  laptop.dota("local", "commit")
  mine = laptop.git("rev-parse", "HEAD")
  publish.call("Fourth")
  desk.dota("refresh")
  share.call(desk)

  laptop.dota("local", "pull")
  expect "commits on both sides are merged, and both are kept", laptop.git("rev-parse", "HEAD^1", "HEAD^2").split == [mine, remote_head]

  laptop.dota("refresh")
  share.call(laptop)
  desk.dota("local", "pull")
  expect "both machines have the same profile again", [desk, laptop].map { it.git("rev-parse", "HEAD") }.uniq == [remote_head]
end
