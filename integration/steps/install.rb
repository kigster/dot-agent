# frozen_string_literal: true

Integration::Journey.step "install puts everything the configuration names in place" do
  mine = desk.read(".claude/CLAUDE.md")

  desk.dota("install")

  saved = Dir.children(desk.path(".claude")).grep(/\ACLAUDE\.md\.backup\.on\./)
  expect "the instructions that were there are saved beside the link, once", saved.map { desk.read(".claude/#{it}") } == [mine]
  desk.moved(".claude/CLAUDE.md", ".claude/#{saved.first}")

  skills = Dir.children(desk.path(".agents/skills")).sort
  expect "~/.agents/skills holds the four skills, those about dota and the older one", skills == %w[bombe colossus dot-agent dota-concept dota-generate dota-install dota-list dota-refresh dota-sdlc enigma older-than-dota pr-review-cycle pr-review-labels]
  expect "the upstream skill came whole",
         desk.snapshot(".agents/skills/bombe").transform_values(&:last) ==
         { "SKILL.md" => Digest::SHA256.hexdigest(skill("bombe", "First edition.")), "notes.md" => Digest::SHA256.hexdigest("Kept beside the skill.\n") }
  expect "the gem's skill is the one it ships",
         desk.read(".agents/skills/pr-review-cycle/SKILL.md") == File.binread(File.join(room.installed, "resources/skills/pr-review-cycle/SKILL.md"))
  expect("the profile's skill, plugin and context are copies of the profile's",
         { "skills/enigma/SKILL.md" => "src/skills/enigma/SKILL.md", "context/about-me.md" => "context/about-me.md",
           "plugins/hut-eight/commands/decode.md" => "src/plugins/hut-eight/commands/decode.md" }
           .all? { |installed, original| desk.read(".agents/#{installed}") == desk.read(desk.profile(original)) })
  expect("~/.agents holds real files, no links", desk.snapshot(".agents").values.none? { |(type, *)| type == "link" })

  expect("Claude finds every skill", skills.all? { desk.read(".claude/skills/#{it}/SKILL.md") == desk.read(".agents/skills/#{it}/SKILL.md") })
  %w[.codex .config/opencode .gemini/config].each do |agent|
    expect("~/#{agent} has the dot-agent skill", File.symlink?(desk.path("#{agent}/skills/dot-agent")) &&
                                                 desk.read("#{agent}/skills/dot-agent/SKILL.md") == desk.read(".agents/skills/dot-agent/SKILL.md"))
  end
  scripts = %w[create-branch-name create-worktree pr-review-labels setup-worktree]
  expect("~/.agents/bin holds the four scripts, ready to run",
         Dir.children(desk.path(".agents/bin")).sort == scripts && scripts.all? { File.executable?(desk.path(".agents/bin/#{it}")) })
  %w[AGENTS.md .claude/CLAUDE.md .codex/AGENTS.md .config/AGENTS.md .config/opencode/AGENTS.md .gemini/AGENTS.md .config/agents/AGENTS.md].each do |link|
    expect("~/#{link} is the one AGENTS.md", File.symlink?(desk.path(link)) && File.identical?(desk.path(link), desk.path(".agents/AGENTS.md")))
  end
  expect("the agent and the executable are installed", %w[fake-agent fake-tool].all? { File.executable?(desk.path("bin/#{it}")) })
end
