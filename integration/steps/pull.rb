# frozen_string_literal: true

Integration::Journey.step "local pull brings a change to the second machine" do
  edited = skill("enigma", "Improved on the desk.")
  desk.keep(desk.profile("src/skills/enigma/SKILL.md"), edited)
  desk.dota("install")
  expect "the changed skill is installed where it was changed", desk.read(".agents/skills/enigma/SKILL.md") == edited
  desk.dota("local", "commit")
  desk.dota("local", "push")

  # An edit here that is not committed stops the pull, and stays.
  notes = laptop.profile("context/how-i-like-to-work.md")
  committed = laptop.read(notes)
  laptop.keep(notes, "Quietly.\n")
  before = laptop.git("rev-parse", "HEAD")
  laptop.dota("local", "pull", status: 78)
  expect "the profile did not move", laptop.git("rev-parse", "HEAD") == before
  expect "the edit is as it was", laptop.lost.empty?
  laptop.keep(notes, committed)

  laptop.dota("local", "pull")
  expect "the second machine has the commit", laptop.git("rev-parse", "HEAD") == remote_head

  laptop.dota("install")
  expect "the changed skill is installed on the second machine", laptop.read(".agents/skills/enigma/SKILL.md") == edited
  expect "the profile stays clean", laptop.git("status", "--porcelain").empty?
end
