# frozen_string_literal: true

Integration::Journey.step "configure writes the configuration and asks nothing" do
  untouched = desk.snapshot
  desk.dota("install", status: 78)
  expect "install without a configuration changes nothing", desk.changes_since(untouched).empty?

  upstream.publish("skills/bombe/SKILL.md" => skill("bombe", "First edition."),
                   "skills/bombe/notes.md" => "Kept beside the skill.\n",
                   "skills/colossus/SKILL.md" => skill("colossus", "First edition."))
  desk.keep(desk.profile("src/skills/enigma/SKILL.md"), skill("enigma", "Kept in the profile."))
  desk.keep(desk.profile("src/plugins/hut-eight/commands/decode.md"), "Decode it.\n")
  desk.keep(desk.profile("context/about-me.md"), "# About me\n\nI like long runs.\n")

  desk.dota("configure", "--flow", "minimal")
  minimal = desk.read(desk.profile("config/configuration.yml"))
  expect "the minimal configuration names no source", minimal.include?("sources: []")

  # The agent and the executable are scripts these installers write: nothing real is installed.
  desk.write("answers.yml", <<~YAML)
    agents:
      - name: fake-agent
        exists: test -x "$HOME/bin/fake-agent"
        installer: mkdir -p "$HOME/bin" && echo run >> "$HOME/fake-agent.runs" && touch "$HOME/bin/fake-agent" && chmod +x "$HOME/bin/fake-agent"
    executables:
      - name: fake-tool
        exists: test -x "$HOME/bin/fake-tool"
        installer: mkdir -p "$HOME/bin" && echo run >> "$HOME/fake-tool.runs" && touch "$HOME/bin/fake-tool" && chmod +x "$HOME/bin/fake-tool"
    sources:
      - name: bundled
        type: skills
        bundled: true
        include_skills: /\\Apr-review-cycle\\z/
      - name: upstream
        type: skills
        repo: #{upstream.address}
        path: skills
      - name: private-skills
        type: skills
        local: src/skills
      - name: private-plugins
        type: plugins
        local: src/plugins
  YAML
  desk.dota("configure", "--answers", desk.path("answers.yml"))

  configuration = desk.read(desk.profile("config/configuration.yml"))
  expect("the configuration names the four sources", %w[bundled upstream private-skills private-plugins].all? { configuration.include?("name: #{it}") })
  backups = Dir.glob("configuration.yml.backup.on.*", base: desk.path(desk.profile("config")))
  expect "the one it replaced is saved beside it", backups.map { desk.read(desk.profile("config/#{it}")) } == [minimal]
  desk.dota("config", "validate")
end
