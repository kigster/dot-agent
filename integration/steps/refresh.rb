# frozen_string_literal: true

Integration::Journey.step "refresh follows a source that changed" do
  second = skill("bombe", "Second edition.")
  upstream.publish("skills/bombe/SKILL.md" => second, "skills/bombe/notes.md" => nil,
                   "skills/colossus/SKILL.md" => nil, "skills/lorenz/SKILL.md" => skill("lorenz", "New."))

  desk.dota("refresh")

  expect "the changed skill is updated, and the file dropped from it is gone",
         desk.snapshot(".agents/skills/bombe").keys == ["SKILL.md"] && desk.read(".agents/skills/bombe/SKILL.md") == second
  expect "the new skill is there, for Claude too", desk.read(".claude/skills/lorenz/SKILL.md") == skill("lorenz", "New.")
  expect("the withdrawn skill is gone, and so is its link",
         %w[.agents .claude].none? { File.exist?(desk.path("#{it}/skills/colossus")) || File.symlink?(desk.path("#{it}/skills/colossus")) })
  expect("no installer ran", %w[fake-agent fake-tool].all? { desk.read("#{it}.runs") == "run\n" })
end
