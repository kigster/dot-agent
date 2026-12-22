# frozen_string_literal: true

Integration::Journey.step "an installed skill the user edited survives" do
  installed = ".agents/skills/bombe/SKILL.md"
  desk.keep(installed, skill("bombe", "Second edition, with my own notes."))
  third = skill("bombe", "Third edition.")
  upstream.publish("skills/bombe/SKILL.md" => third)

  desk.dota("refresh")
  expect "refresh leaves it alone", desk.lost.empty?
  desk.dota("install")
  expect "install leaves it alone", desk.lost.empty?

  desk.dota("install", "--overwrite")
  saved = Dir.glob(".agents/.backups/skills/bombe*/SKILL.md", base: desk.root)
  expect "--overwrite saves the edit under ~/.agents/.backups, once", saved.size == 1
  desk.moved(installed, saved.first)
  expect "and installs the third edition", desk.read(installed) == third
end
