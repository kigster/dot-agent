# frozen_string_literal: true

Integration::Journey.step "local commit commits every change in the profile" do
  before = remote_head

  desk.dota("local", "commit", "-m", "Configure my machines")

  expect "it has the message", desk.git("log", "-1", "--format=%s") == "Configure my machines"
  expect "nothing is left to commit", desk.git("status", "--porcelain").empty?
  committed = desk.git("ls-files").lines(chomp: true)
  expect("the configuration, the skill and the plugin are in it",
         %w[config/configuration.yml src/skills/enigma/SKILL.md src/plugins/hut-eight/commands/decode.md].all? { committed.include?(it) })
  expect "the saved configuration is not", committed.grep(/backup/).empty?
  expect "the remote does not have it yet", remote_head == before
end
