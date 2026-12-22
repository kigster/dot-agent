# frozen_string_literal: true

# After it, the check that ends every step proves that the skills somebody said
# No to are where they were, and the others in the backup.
Integration::Journey.step "local purge removes only what got a yes" do
  # The two agents are scripts that have no marketplace plugins, so no real one can be reached.
  { "claude" => "[]", "codex" => '{"installed": []}' }.each do |agent, plugins|
    room.script(agent, "[ \"$*\" = 'plugin list --json' ] || exit 64\necho '#{plugins}'")
  end
  configuration = desk.profile("config/configuration.yml")
  named = %w[claude codex].map { "- name: #{it}\n  exists: command -v #{it}\n  installer: \"false\"\n" }.join
  without = desk.read(configuration)
  desk.write(configuration, without.sub(/^agents:\n/) { "#{it}#{named}" })
  desk.keep(".agents/skills/bigram/SKILL.md", skill("bigram", "Mine, in the shared folder."))
  turingery = %w[SKILL.md tables/wheel.md].to_h { [it, desk.read(".codex/skills/turingery/#{it}")] }
  before = desk.snapshot

  listed = desk.dota("local", "purge", "--dry-run")
  expect("-n lists the skills dota did not write", %w[.claude/skills/by-hand .codex/skills/turingery .agents/skills/bigram .agents/skills/older-than-dota].all? { listed.include?("~/#{it}") })
  expect("-n lists nothing that dota wrote", %w[bombe enigma hut-eight pr-review-cycle].none? { listed.include?(it) })
  desk.dota("local", "purge", "--reset-my-environment", "--backup", status: 64)
  expect "with nobody at a terminal it changes nothing, and neither does -n", desk.changes_since(before).empty?

  desk.dota_at_terminal("local", "purge", "--reset-my-environment", "--backup",
                        answers: [["Move to a backup what is listed (1) from claude? (y/N)", "n\r"], ["from codex? (y/N)", "y\r"], ["all agents share? (y/N)", "\r"]])

  expect "the skill that got a yes is gone", !File.exist?(desk.path(".codex/skills/turingery"))
  backup = Dir.glob(".local/share/dot-agent/purge-backup/*", base: desk.root).first.to_s
  saved = Dir.glob("#{backup}/**/turingery", File::FNM_DOTMATCH, base: desk.root).first.to_s
  expect("it is in the backup, whole", turingery.all? { |file, text| desk.read("#{saved}/#{file}") == text })
  expect("the ones that did not are as they were", desk.changes_since(before).grep(%r{\.claude/|\.agents/}).empty?)

  desk.run("sh", desk.path("#{backup}/RESTORE.txt"))
  expect("RESTORE.txt puts it back", turingery.all? { |file, text| desk.read(".codex/skills/turingery/#{file}") == text })

  desk.write(configuration, without)
end
