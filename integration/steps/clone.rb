# frozen_string_literal: true

Integration::Journey.step "a second machine clones the profile and installs the same" do
  mine = laptop.read(".claude/CLAUDE.md")

  laptop.dota("local", "clone", remote)
  expect "it is the commit that was pushed", laptop.git("rev-parse", "HEAD") == remote_head

  laptop.dota("install")

  expect "the file manifest already lists all of it, and the profile stays clean", laptop.git("status", "--porcelain").empty?

  saved = Dir.children(laptop.path(".claude")).grep(/\ACLAUDE\.md\.backup\.on\./)
  expect "the instructions that were there are saved beside the link, once", saved.map { laptop.read(".claude/#{it}") } == [mine]
  laptop.moved(".claude/CLAUDE.md", ".claude/#{saved.first}")
  expect "skills, plugins, context and AGENTS.md are the same on both machines",
         %w[skills plugins context].all? { laptop.snapshot(".agents/#{it}") == desk.snapshot(".agents/#{it}") } &&
         laptop.read(".agents/AGENTS.md") == desk.read(".agents/AGENTS.md")
end
