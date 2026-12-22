# frozen_string_literal: true

require "json"
require "yaml"

Integration::Journey.step "hooks puts a hook into every agent, and takes it out again" do
  settings = ".claude/settings.json"
  plugins = %w[.config/amp/plugins .config/opencode/plugins .pi/agent/extensions].map { "#{it}/dota-hooks.ts" }
  file = desk.profile("config/configuration.yml")
  without = desk.read(file)
  script = desk.path(desk.profile("src/hooks/guard.sh"))
  desk.write(desk.profile("src/hooks/guard.sh"), "#!/bin/sh\ntouch \"$HOME/guard.ran\"\n")
  File.chmod(0o755, script)
  configuration = YAML.safe_load(without)
  configuration["agents"] += %w[claude codex grok amp opencode pi].map { { "name" => it } }
  handler = { "type" => "command", "timeout" => 5 }
  hooks = ->(handler) { { "PreToolUse" => [{ "matcher" => "Bash", "hooks" => [handler] }] } }
  with = YAML.dump(configuration.merge("hooks" => hooks[handler.merge("script" => "src/hooks/guard.sh")]))
  desk.write(file, with)
  theirs = JSON.parse(desk.read(settings))
  before = desk.read(settings)

  desk.dota("hooks", "--typescript")

  installed = hooks[handler.merge("command" => script)]
  beside = theirs.merge("hooks" => { "PreToolUse" => theirs["hooks"]["PreToolUse"] + installed["PreToolUse"] })
  expect "Claude Code runs the profile's script, beside the user's own hook and settings", JSON.parse(desk.read(settings)) == beside
  saved = Dir.children(desk.path(".claude")).grep(/\Asettings\.json\.backup\.on\./)
  expect "the settings that were there are saved beside them, once", saved.map { desk.read(".claude/#{it}") } == [before]
  desk.moved(settings, ".claude/#{saved.first}")
  expect "Codex runs it", JSON.parse(desk.read(".codex/hooks.json") || "{}") == { "hooks" => installed }
  expect "Grok gets no copy, since it reads Claude Code's settings", !File.exist?(desk.path(".grok/hooks/dota.json"))
  expect("Amp, opencode and Pi each get a plugin that runs it", plugins.all? { desk.read(it).to_s.include?(JSON.generate(script)) })
  expect "dota did not run it", !File.exist?(desk.path("guard.ran"))

  before = desk.snapshot
  desk.dota("hooks", "--typescript")
  changes = desk.changes_since(before)
  expect "a second run changes nothing", changes.empty?, because: changes.join(", ")

  desk.write(file, without)
  desk.dota("hooks", "--typescript")
  expect("dropped from the configuration, it is gone from every agent, and the user's own hook is not",
         JSON.parse(desk.read(settings)) == theirs && [".codex/hooks.json", *plugins].none? { File.exist?(desk.path(it)) })

  # Back again, and on the remote, for `local remove` to take out.
  desk.write(file, with)
  desk.dota("hooks", "--typescript")
  desk.dota("local", "commit", "-m", "Guard the shell")
  desk.dota("local", "push")
end
