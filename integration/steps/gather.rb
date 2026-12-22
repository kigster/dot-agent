# frozen_string_literal: true

# The skills from before dota are still in the agents' folders. The check that
# ends every step proves that gathering them left each where it was.
Integration::Journey.step "local gather takes in the skills from before dota" do
  turingery = { "SKILL.md" => skill("turingery", "Mine, in Codex's folder."), "tables/wheel.md" => "Chi, psi, mu.\n" }
  turingery.each { |file, text| desk.keep(".codex/skills/turingery/#{file}", text) }
  before = desk.snapshot
  configuration = desk.read(desk.profile("config/configuration.yml"))

  listed = desk.dota("local", "gather", "--dry-run")
  expect("-n lists the three skills", %w[by-hand older-than-dota turingery].all? { listed.include?(it) })
  expect "-n changes nothing", desk.changes_since(before).empty?

  desk.dota("local", "gather")

  gathered = Dir.glob("*/*", base: desk.path(desk.profile("src/vendor/skills"))).sort
  expect "it took the three, and none that dota installed", gathered.map { File.basename(it) }.sort == %w[by-hand older-than-dota turingery],
         because: gathered.join(", ")
  copy = gathered.find { it.end_with?("/turingery") }
  expect("a skill came whole", turingery.all? { |file, text| desk.read(desk.profile("src/vendor/skills/#{copy}/#{file}")) == text })
  now = desk.read(desk.profile("config/configuration.yml"))
  expect "the configuration has their source, and every line it had",
         now.include?("local: src/vendor/skills") && (configuration.lines - now.lines).empty?
  expect "nothing is committed without a yes", !desk.git("status", "--porcelain").empty?

  desk.dota("install")
  expect "install gives a gathered skill to the other agents", desk.read(".claude/skills/turingery/SKILL.md") == turingery["SKILL.md"]

  listed = desk.read(desk.profile("config/file-manifest.csv")).lines(chomp: true).grep(%r{/skills/(by-hand|older-than-dota|turingery)/})
  expect "the file manifest lists every gathered file under the new source",
         listed.map { it.split(",").values_at(0, 2) } ==
         %w[by-hand/SKILL.md older-than-dota/SKILL.md turingery/SKILL.md turingery/tables/wheel.md].map { [".agents/skills/#{it}", "vendor-skills"] },
         because: listed.join(" | ")

  desk.dota("local", "commit", "-m", "Take in the skills I had")
  desk.dota("local", "push")
  laptop.dota("local", "pull")
  laptop.dota("install")
  expect "the second machine has it too", laptop.read(".agents/skills/turingery/SKILL.md") == turingery["SKILL.md"]
  desk.dota("install")
  expect("another install leaves both profiles clean", [desk, laptop].all? { it.git("status", "--porcelain").empty? })
end
