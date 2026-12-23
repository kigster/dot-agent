# frozen_string_literal: true

# Both machines were in use before dota: their agents' folders hold instructions,
# settings and skills somebody wrote.
Integration::Journey.step "local generate creates a profile and publishes it" do
  [desk, laptop].each do |home|
    home.keep(".claude/CLAUDE.md", "# Instructions I wrote on my #{home.name}\n")
    home.keep(".claude/settings.json", <<~JSON)
      {"model": "opus", "hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "my-own-guard"}]}]}}
    JSON
    home.keep(".claude/skills/by-hand/SKILL.md", skill("by-hand", "Mine, in Claude's folder."))
    home.keep(".agents/skills/older-than-dota/SKILL.md", skill("older-than-dota", "Mine, in the shared folder."))
  end
  room.run("git", "init", "--quiet", "--bare", remote)

  desk.dota("local", "generate", remote, "-y")

  expect "the profile says it is one", desk.read(desk.profile(".dot-agent.yml")).include?("type: personal-profile")
  expect "it has no configuration yet", desk.read(desk.profile("config/configuration.yml")).nil?
  expect "everything in it is committed", desk.git("status", "--porcelain").empty?
  expect "the remote holds that commit", remote_head == desk.git("rev-parse", "HEAD")
end
