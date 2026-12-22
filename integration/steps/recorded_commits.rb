# frozen_string_literal: true

Integration::Journey.step "machines install the commit the profile records" do
  upstream.publish("skills/turing/SKILL.md" => skill("turing", "First."))
  desk.dota("install")
  expect "install brings nothing that was published since", !File.exist?(desk.path(".agents/skills/turing"))

  desk.dota("refresh")
  expect "refresh does", desk.read(".agents/skills/turing/SKILL.md") == skill("turing", "First.")
  desk.dota("local", "commit")
  desk.dota("local", "push")
  upstream.publish("skills/turing/SKILL.md" => skill("turing", "Second."))

  laptop.dota("local", "pull")
  laptop.dota("install")
  expect "the second machine installs what the first one has, not the newest", laptop.read(".agents/skills/turing/SKILL.md") == skill("turing", "First.")
  expect "and its profile stays clean, the recorded commit included", laptop.git("status", "--porcelain").empty?
end
