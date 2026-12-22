# frozen_string_literal: true

Integration::Journey.step "the second machine catches up with sources that changed" do
  desk.dota("local", "commit")
  desk.dota("local", "push")
  first = laptop.read(".agents/skills/bombe/SKILL.md")

  laptop.dota("local", "pull")
  output = laptop.dota("install")
  expect "install leaves a skill of another repository as it is", laptop.read(".agents/skills/bombe/SKILL.md") == first
  expect "and says that an update is waiting", output.include?("1 installed skill or plugin has an update waiting: run `dota refresh`")

  laptop.dota("refresh")
  expect "refresh gives both machines the same skills", laptop.snapshot(".agents/skills") == desk.snapshot(".agents/skills")
  expect "the file manifest already says so, and the profile stays clean", laptop.git("status", "--porcelain").empty?
end
